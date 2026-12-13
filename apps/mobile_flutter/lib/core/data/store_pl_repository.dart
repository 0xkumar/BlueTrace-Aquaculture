import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import '../domain/store_pl_purchase.dart';
import '../domain/store_edit_entry.dart';
import '../domain/store_stock_history.dart';
import '../domain/store_activity.dart';
import 'inventory_repository.dart';
import 'seed_repository.dart';
import 'session_provider.dart';
import 'quick_input_repository.dart';

part 'store_pl_edit_repository.dart';
part 'store_pl_available_purchases.dart';
part 'store_pl_activity_demo.dart';

final storePlRepositoryProvider = Provider((ref) {
  final account = ref.watch(authUserIdProvider) ?? 'demo';
  return StorePlRepository(
    accountId: account,
    inventory: ref.watch(inventoryRepositoryProvider),
  );
});

final storePlBalanceProvider = FutureProvider.autoDispose
    .family<StorePlBalance, String>(
      (ref, farm) => ref.watch(storePlRepositoryProvider).balance(farm),
    );

/// A separate PL ledger. Saving here never creates seed agreements or stockings.
class StorePlRepository {
  StorePlRepository({
    bool? demo,
    this.client,
    this.accountId = 'demo',
    this.inventory,
    DateTime Function()? today,
  }) : demo = demo ?? AppConfig.demoMode,
       _today = today ?? storePlToday;

  static const demoKey = 'aqualedger.store-pl.v1';
  static Future<void>? _writes;
  final bool demo;
  final SupabaseClient? client;
  final String accountId;
  final InventoryRepository? inventory;
  final DateTime Function() _today;
  SupabaseClient get _db => client ?? Supabase.instance.client;
  String get _key => '$demoKey:$accountId';

  Future<T> _serialized<T>(Future<T> Function() action) async {
    while (_writes != null) {
      await _writes;
    }
    final gate = Completer<void>();
    _writes = gate.future;
    try {
      return await action();
    } finally {
      _writes = null;
      gate.complete();
    }
  }

  Future<StorePlBalance> balance(String farm) async {
    if (farm.trim().isEmpty) {
      throw const FormatException('Choose a farm.');
    }
    if (!demo) {
      try {
        final result = await _db.rpc(
          'get_store_pl_balance',
          params: {'p_farm': farm},
        );
        return StorePlBalance.fromJson(
          Map<String, dynamic>.from(result as Map),
        );
      } on PostgrestException catch (error) {
        _rethrowDatabaseError(error);
      }
    }
    return _serialized(() async {
      await _checkAccess(farm, removing: false, reading: true);
      return _balanceFrom(await _records(), farm);
    });
  }

  Future<String> save(StorePlRecord record, String request) async {
    record.validate(today: _today());
    if (request.trim().isEmpty) {
      throw const FormatException('A save request is required.');
    }
    final payload = record.rpcParams(request);
    if (!demo) {
      try {
        return await _db.rpc('save_store_pl_record', params: payload) as String;
      } on PostgrestException catch (error) {
        _rethrowDatabaseError(error);
      }
    }
    return _serialized(() async {
      await _checkAccess(record.farmId, removing: record.removing);
      final rows = await _records();
      final deletions =
          jsonDecode(
                (await SharedPreferences.getInstance()).getString(
                      '$_key:purchase-deletions',
                    ) ??
                    '[]',
              )
              as List;
      if (deletions.any((entry) => entry['creation_request'] == request)) {
        throw const FormatException(
          'This purchase was deleted. Start a new purchase to add it again.',
        );
      }
      final previous = rows.where((r) => r['request'] == request).firstOrNull;
      if (previous != null) {
        final priorPayload = Map<String, dynamic>.from(
          (previous['request_payload'] ?? previous['payload']) as Map,
        );
        if (jsonEncode(priorPayload) != jsonEncode(payload)) {
          throw const FormatException('This PL request was already used.');
        }
        return previous['id'] as String;
      }
      final available = _balanceFrom(rows, record.farmId);
      if (record.removing &&
          (record.purchasedPl > available.purchasedPl ||
              record.bonusPl > available.bonusPl)) {
        throw FormatException(
          'Only ${available.purchasedPl} purchased PL and '
          '${available.bonusPl} bonus PL are available in Store.',
        );
      }
      final id = const Uuid().v4();
      final actor = await _plDemoActor();
      rows.add({
        'id': id,
        'request': request,
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'entered_by': await _plDemoIdentity(),
        'actor_name_snapshot': actor.name,
        'actor_role_snapshot': actor.role,
        'payload': payload,
        if (record.removing)
          'carrying_cost': allocatedPlCost(
            available.totalPl,
            record.totalPl,
            available.remainingCost,
          ),
      });
      rows.last['initial_activity_value'] = demoActivitySnapshot(rows.last);
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(_key, jsonEncode(rows))) {
        throw StateError('Could not save PL Store details. Please try again.');
      }
      return id;
    });
  }

  /// Removes one total quantity; purchased/bonus counts are split by stock.
  /// The entered removal price does not revalue the PL that remain in Store.
  Future<String> remove(StorePlRemoval removal, String request) async {
    removal.validate(today: _today());
    if (request.trim().isEmpty) {
      throw const FormatException('A save request is required.');
    }
    final requestPayload = removal.rpcParams(request);
    if (!demo) {
      try {
        return await _db.rpc('remove_store_pl_record', params: requestPayload)
            as String;
      } on PostgrestException catch (error) {
        _rethrowDatabaseError(error);
      }
    }
    return _serialized(() async {
      await _checkAccess(removal.farmId, removing: true);
      final rows = await _records();
      final previous = rows.where((r) => r['request'] == request).firstOrNull;
      if (previous != null) {
        if (jsonEncode(previous['request_payload'] ?? previous['payload']) !=
            jsonEncode(requestPayload)) {
          throw const FormatException('This PL request was already used.');
        }
        return previous['id'] as String;
      }
      final available = _balanceFrom(rows, removal.farmId);
      if (removal.quantity > available.totalPl) {
        throw FormatException(
          'Only ${available.totalPl} PL are available in Store.',
        );
      }
      final split = splitSeed(
        removal.quantity,
        available.purchasedPl,
        available.bonusPl,
      );
      final record = StorePlRecord(
        farmId: removal.farmId,
        date: removal.date,
        removing: true,
        purchasedPl: split.purchased,
        bonusPl: split.bonus,
        eachPrice: removal.eachPrice,
        totalPrice: removal.totalPrice,
        transportationCharges: '0',
      );
      final id = const Uuid().v4();
      final actor = await _plDemoActor();
      rows.add({
        'id': id,
        'request': request,
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'entered_by': await _plDemoIdentity(),
        'actor_name_snapshot': actor.name,
        'actor_role_snapshot': actor.role,
        'request_payload': requestPayload,
        'payload': record.rpcParams(request),
        'carrying_cost': allocatedPlCost(
          available.totalPl,
          removal.quantity,
          available.remainingCost,
        ),
      });
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(_key, jsonEncode(rows))) {
        throw StateError('Could not save PL Store details. Please try again.');
      }
      return id;
    });
  }

  /// Starts a local crop under the same lock as ordinary PL Store writes.
  /// A failed crop save restores both its local records and the PL ledger.
  Future<T> demoStocking<T>({
    required String farm,
    required String request,
    required int total,
    required DateTime date,
    required bool fromStore,
    required Iterable<String> cycleKeys,
    required Future<T> Function(
      ({int purchased, int bonus, String landedCost}) allocation,
    )
    create,
  }) async {
    if (!demo) throw StateError('Local stocking requires demo mode.');
    return _serialized(() async {
      await _checkAccess(farm, removing: true);
      final prefs = await SharedPreferences.getInstance();
      final snapshots = {
        for (final key in cycleKeys) key: prefs.getStringList(key),
      };
      final ledgerSnapshot = fromStore ? prefs.getString(_key) : null;
      var changedLedger = false;
      try {
        var allocation = (purchased: total, bonus: 0, landedCost: '0.00');
        if (fromStore) {
          final rows = await _records();
          final previous = rows
              .where((r) => r['request'] == request)
              .firstOrNull;
          if (previous != null) {
            final payload = previous['payload'] as Map;
            if (previous['cycle_id'] != request ||
                payload['p_farm'] != farm ||
                payload['p_date'] != seedDate(date) ||
                payload['p_removing'] != true ||
                (payload['p_purchased'] as int) + (payload['p_bonus'] as int) !=
                    total) {
              throw const FormatException('This PL request was already used.');
            }
            allocation = (
              purchased: payload['p_purchased'] as int,
              bonus: payload['p_bonus'] as int,
              landedCost: previous['carrying_cost'] as String? ?? '0.00',
            );
          } else {
            final available = _balanceFrom(rows, farm);
            if (total > available.totalPl) {
              throw FormatException(
                'Only ${available.totalPl} PL are available in Store.',
              );
            }
            final split = splitSeed(
              total,
              available.purchasedPl,
              available.bonusPl,
            );
            allocation = (
              purchased: split.purchased,
              bonus: split.bonus,
              landedCost: allocatedPlCost(
                available.totalPl,
                total,
                available.remainingCost,
              ),
            );
            final record = StorePlRecord(
              farmId: farm,
              date: date,
              removing: true,
              purchasedPl: allocation.purchased,
              bonusPl: allocation.bonus,
              eachPrice: '0',
              totalPrice: '0',
              transportationCharges: '0',
            );
            record.validate(today: _today());
            rows.add({
              'id': const Uuid().v4(),
              'request': request,
              'cycle_id': request,
              'carrying_cost': allocation.landedCost,
              'payload': record.rpcParams(request),
            });
            changedLedger = true;
            if (!await prefs.setString(_key, jsonEncode(rows))) {
              throw StateError(
                'Could not save PL Store details. Please try again.',
              );
            }
          }
        }
        return await create(allocation);
      } catch (error, stack) {
        var restored = true;
        for (final entry in snapshots.entries) {
          try {
            final value = entry.value;
            final success = value == null
                ? await prefs.remove(entry.key)
                : await prefs.setStringList(entry.key, value);
            if (!success) restored = false;
          } catch (_) {
            restored = false;
          }
        }
        if (changedLedger) {
          try {
            final success = ledgerSnapshot == null
                ? await prefs.remove(_key)
                : await prefs.setString(_key, ledgerSnapshot);
            if (!success) restored = false;
          } catch (_) {
            restored = false;
          }
        }
        if (!restored) {
          throw StateError(
            'Could not restore local cycle details after a failed save. '
            'Check the pond and Store balance before trying again.',
          );
        }
        Error.throwWithStackTrace(error, stack);
      }
    });
  }

  Future<List<Map<String, dynamic>>> _records() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
  }

  /// Adjusts a local crop allocation under the Store lock. Stock returned by a
  /// crop retains its carrying value, and failed crop writes restore the ledger.
  Future<T> demoEditStocking<T>({
    required String farm,
    required String crop,
    required String request,
    required int purchased,
    required int bonus,
    required int total,
    required bool fromStore,
    required String landedCost,
    required Iterable<String> cycleKeys,
    required Future<T> Function(
      ({int purchased, int bonus, String landedCost}) allocation,
    )
    save,
  }) async {
    if (!demo) throw StateError('Local stocking requires demo mode.');
    return _serialized(() async {
      await _checkAccess(farm, removing: true);
      final prefs = await SharedPreferences.getInstance();
      final snapshots = {
        for (final key in cycleKeys) key: prefs.getStringList(key),
      };
      final ledgerSnapshot = prefs.getString(_key);
      var changedLedger = false;
      try {
        final externalReduction = total < purchased + bonus
            ? splitSeed(purchased + bonus - total, purchased, bonus)
            : (purchased: 0, bonus: 0);
        var allocation = (
          purchased:
              purchased -
              externalReduction.purchased +
              (total > purchased + bonus ? total - purchased - bonus : 0),
          bonus: bonus - externalReduction.bonus,
          landedCost: landedCost,
        );
        if (fromStore) {
          final rows = await _records();
          final prior = rows.where((r) => r['request'] == request).firstOrNull;
          if (prior != null) {
            final saved = prior['edit_allocation'];
            if (prior['edit_crop_id'] != crop ||
                prior['edit_total_pl'] != total ||
                (prior['payload'] as Map)['p_farm'] != farm ||
                saved is! Map) {
              throw const FormatException(
                'This cycle edit request was already used.',
              );
            }
            allocation = (
              purchased: saved['purchased'] as int,
              bonus: saved['bonus'] as int,
              landedCost: saved['landed_cost'] as String,
            );
          } else {
            final delta = total - purchased - bonus;
            var moved = (purchased: 0, bonus: 0);
            var movedCost = '0.00';
            if (delta > 0) {
              final available = _balanceFrom(rows, farm);
              if (delta > available.totalPl) {
                throw FormatException(
                  'Only ${available.totalPl} PL are available in Store.',
                );
              }
              moved = splitSeed(
                delta,
                available.purchasedPl,
                available.bonusPl,
              );
              movedCost = allocatedPlCost(
                available.totalPl,
                delta,
                available.remainingCost,
              );
              allocation = (
                purchased: purchased + moved.purchased,
                bonus: bonus + moved.bonus,
                landedCost: plCostFromMinorUnits(
                  plCostInMinorUnits(landedCost) +
                      plCostInMinorUnits(movedCost),
                ),
              );
            } else if (delta < 0) {
              moved = splitSeed(-delta, purchased, bonus);
              movedCost = allocatedPlCost(
                purchased + bonus,
                -delta,
                landedCost,
              );
              allocation = (
                purchased: purchased - moved.purchased,
                bonus: bonus - moved.bonus,
                landedCost: plCostFromMinorUnits(
                  plCostInMinorUnits(landedCost) -
                      plCostInMinorUnits(movedCost),
                ),
              );
            } else {
              allocation = (
                purchased: purchased,
                bonus: bonus,
                landedCost: landedCost,
              );
            }
            // A zero-quantity receipt also remembers metadata-only retries.
            final record = StorePlRecord(
              farmId: farm,
              date: _today(),
              removing: delta > 0,
              purchasedPl: moved.purchased,
              bonusPl: moved.bonus,
              eachPrice: '0',
              totalPrice: delta < 0 ? movedCost : '0',
              transportationCharges: '0',
            );
            rows.add({
              'id': const Uuid().v4(),
              'request': request,
              'edit_crop_id': crop,
              'edit_total_pl': total,
              'edit_allocation': {
                'purchased': allocation.purchased,
                'bonus': allocation.bonus,
                'landed_cost': allocation.landedCost,
              },
              if (delta > 0) 'carrying_cost': movedCost,
              'payload': record.rpcParams(request),
            });
            changedLedger = true;
            if (!await prefs.setString(_key, jsonEncode(rows))) {
              throw StateError(
                'Could not save PL Store details. Please try again.',
              );
            }
          }
        }
        return await save(allocation);
      } catch (error, stack) {
        var restored = true;
        for (final entry in snapshots.entries) {
          try {
            final value = entry.value;
            if (!(value == null
                ? await prefs.remove(entry.key)
                : await prefs.setStringList(entry.key, value))) {
              restored = false;
            }
          } catch (_) {
            restored = false;
          }
        }
        if (changedLedger) {
          try {
            if (!(ledgerSnapshot == null
                ? await prefs.remove(_key)
                : await prefs.setString(_key, ledgerSnapshot))) {
              restored = false;
            }
          } catch (_) {
            restored = false;
          }
        }
        if (!restored) {
          throw StateError(
            'Could not restore local cycle details. Check the pond and Store balance before retrying.',
          );
        }
        Error.throwWithStackTrace(error, stack);
      }
    });
  }

  StorePlBalance _balanceFrom(List<Map<String, dynamic>> rows, String farm) {
    var purchased = 0;
    var bonus = 0;
    var cost = BigInt.zero;
    for (final row in rows) {
      final payload = row['payload'] as Map;
      if (payload['p_farm'] != farm) continue;
      final direction = payload['p_removing'] == true ? -1 : 1;
      final rowPurchased = payload['p_purchased'] as int;
      final rowBonus = payload['p_bonus'] as int;
      if (direction > 0) {
        cost += plCostInMinorUnits(
          calculatedPlLandedCost(
            payload['p_total_price'].toString(),
            payload['p_transport'].toString(),
          ),
        );
      } else {
        // Replaying older quantity-only ledgers values removals in their
        // original order. New rows persist their allocation for stable retries.
        final consumed = plCostInMinorUnits(
          row['carrying_cost'] as String? ??
              allocatedPlCost(
                purchased + bonus,
                rowPurchased + rowBonus,
                plCostFromMinorUnits(cost),
              ),
        );
        if (consumed > cost) {
          throw const FormatException('Invalid PL Store carrying value.');
        }
        cost -= consumed;
      }
      purchased += direction * rowPurchased;
      bonus += direction * rowBonus;
      if (purchased < 0 || bonus < 0) {
        throw const FormatException('Invalid PL Store quantity balance.');
      }
    }
    return StorePlBalance(
      purchasedPl: purchased,
      bonusPl: bonus,
      remainingCost: plCostFromMinorUnits(cost),
    );
  }

  Future<void> _checkAccess(
    String farm, {
    required bool removing,
    bool reading = false,
  }) async {
    await (inventory ?? InventoryRepository(demo: true)).assertDemoFarmActive(
      farm,
    );
    final access = await (inventory ?? InventoryRepository(demo: true))
        .storeAccess(farm);
    if (reading) return;
    if (removing ? !access.canRemove : !access.canAdd) {
      throw FormatException(
        removing
            ? 'Only the farm owner can remove PL from Store.'
            : 'You do not have permission to add PL to Store.',
      );
    }
  }

  Never _rethrowDatabaseError(PostgrestException error) {
    if (error.code == 'PGRST202' || error.code == '42883') {
      throw const FormatException(
        'Update the database to the latest BlueTrace SQL before using PL Purchase.',
      );
    }
    throw error;
  }
}
