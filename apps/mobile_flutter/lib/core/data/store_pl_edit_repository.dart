part of 'store_pl_repository.dart';

extension StorePlEditRepository on StorePlRepository {
  Future<({String name, String role})> _plDemoActor() async {
    final prefs = await SharedPreferences.getInstance();
    final phone = prefs.getString('aqualedger.demo.account-phone.v1');
    final role = phone == null
        ? null
        : prefs.getString(
            'aqualedger.demo.role.${phone.replaceAll('+', '')}.v1',
          );
    return (
      name: prefs.getString('aqualedger.demo.farmer-name.v1') ?? 'Farmer',
      role: switch (role?.toUpperCase()) {
        'MANAGER' => 'MANAGER',
        'WORKER' => 'WORKER',
        _ => 'OWNER',
      },
    );
  }

  Future<String> _plDemoIdentity() async =>
      (await SharedPreferences.getInstance()).getString(
        'aqualedger.demo.account-phone.v1',
      ) ??
      accountId;

  /// Store receipts only: pond allocations and cycle returns are movements of
  /// existing PL, rather than additional purchases.
  Future<List<StoreStockAddition>> purchaseHistory(String farm) async {
    final entries = await editHistory(farm);
    return [
      for (final entry in entries)
        if (entry.kind == 'pl_purchase' && entry.data['crop_linked'] != true)
          StoreStockAddition({
            ...entry.data,
            'category': 'PL Purchase',
            'name': 'PL',
            'unit': 'PL',
            'received_at': entry.data['created_at'],
            if (entry.recordDate case final date?)
              'purchase_date': seedDate(date),
          }),
    ];
  }

  Future<List<StoreEditEntry>> editHistory(String farm) async {
    if (!demo) {
      return (await (inventory ??
                  InventoryRepository(demo: false, client: client))
              .editHistory(farm))
          .where((row) => row.isPl)
          .toList();
    }
    return _serialized(() async {
      final access = await (inventory ?? InventoryRepository(demo: true))
          .storeAccess(farm);
      final identity = await _plDemoIdentity();
      final rows = await _records();
      final result = <StoreEditEntry>[];
      var before = 0;
      for (var index = 0; index < rows.length; index++) {
        final row = rows[index];
        final payload = row['payload'] as Map;
        if (payload['p_farm'] != farm) continue;
        final removing = payload['p_removing'] == true;
        final quantity =
            (payload['p_purchased'] as int) + (payload['p_bonus'] as int);
        final after = before + (removing ? -quantity : quantity);
        final protected = await _plPurchaseProtected(rows, index);
        result.add(
          StoreEditEntry({
            'id': row['id'],
            'kind': removing ? 'pl_removal' : 'pl_purchase',
            'category': 'PL Purchase',
            'name': 'PL',
            'unit': 'PL',
            'quantity': quantity,
            'purchase_quantity': quantity,
            'purchase_unit': 'PL',
            'record_date': payload['p_date'],
            'created_at': row['created_at'],
            'actor_name': row['actor_name_snapshot'],
            'actor_role': row['actor_role_snapshot'],
            'revision': row['revision'] ?? 0,
            'purchased_pl': payload['p_purchased'],
            'bonus_pl': payload['p_bonus'],
            'crop_linked':
                row['cycle_id'] != null ||
                row['edit_crop_id'] != null ||
                row['crop_id'] != null,
            'protected': protected,
            'can_manage': !removing && access.canRemove,
            'can_edit':
                row['cycle_id'] == null &&
                row['edit_crop_id'] == null &&
                row['crop_id'] == null &&
                !protected &&
                quantity > 0 &&
                (access.canRemove ||
                    (!removing &&
                        access.canAdd &&
                        row['entered_by'] == identity)),
            'can_delete':
                !removing &&
                row['cycle_id'] == null &&
                row['edit_crop_id'] == null &&
                row['crop_id'] == null &&
                !_plPurchaseWasUsed(rows, index) &&
                access.canRemove,
            'unit_price_locked': false,
            'can_edit_price': access.canRemove && !protected,
            'can_edit_product': false,
            'previous_quantity': before,
            'quantity_after': after,
            'total_cost': access.canRemove
                ? double.parse(
                    calculatedPlLandedCost(
                      payload['p_total_price'].toString(),
                      removing ? '0' : payload['p_transport'].toString(),
                    ),
                  )
                : null,
            if (access.canRemove) ...{
              'each_price': payload['p_each_price'],
              'total_price': payload['p_total_price'],
              'transportation_charges': payload['p_transport'],
              'landed_unit_cost': quantity == 0
                  ? null
                  : row['frozen_landed_unit_cost'] == null
                  ? double.parse(
                          calculatedPlLandedCost(
                            payload['p_total_price'].toString(),
                            payload['p_transport'].toString(),
                          ),
                        ) /
                        quantity
                  : double.parse(row['frozen_landed_unit_cost'].toString()),
            },
          }),
        );
        before = after;
      }
      return result.reversed.toList();
    });
  }

  Future<bool> _plPurchaseProtected(
    List<Map<String, dynamic>> rows,
    int index,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final cycles = (prefs.getStringList(QuickInputRepository.cyclesKey) ?? [])
        .map((raw) => jsonDecode(raw) as Map)
        .toList();
    final ponds = (prefs.getStringList(QuickInputRepository.pondsKey) ?? [])
        .map((raw) => jsonDecode(raw) as Map)
        .toList();
    final transfers =
        (prefs.getStringList('aqualedger.demo.nursery_transfers.v1') ?? [])
            .map((raw) => jsonDecode(raw) as Map)
            .toList();
    final farm = (rows[index]['payload'] as Map)['p_farm'];
    for (final row in rows.skip(index)) {
      if ((row['payload'] as Map)['p_farm'] != farm ||
          (row['payload'] as Map)['p_removing'] != true) {
        continue;
      }
      final crop = row['cycle_id'] ?? row['edit_crop_id'] ?? row['crop_id'];
      if (crop == null) continue;
      final cycle = cycles
          .where(
            (c) =>
                c['id'] == crop ||
                '${c['pond_id']}:${c['stocking_date']}' == crop,
          )
          .firstOrNull;
      final pond = ponds
          .where(
            (p) =>
                p['current_crop_id'] == crop ||
                '${p['id']}:${p['stocking_date']}' == crop,
          )
          .firstOrNull;
      if (cycle?['closed_at'] != null ||
          pond?['status'] == 'CLOSED' ||
          transfers.any(
            (t) =>
                t['source_crop_id'] == crop || t['destination_crop_id'] == crop,
          )) {
        return true;
      }
    }
    return false;
  }

  bool _plPurchaseWasUsed(List<Map<String, dynamic>> rows, int index) {
    final row = rows[index];
    final farm = (row['payload'] as Map)['p_farm'];
    return row['ever_used'] == true ||
        rows.skip(index + 1).any((other) {
          final payload = other['payload'] as Map;
          return payload['p_farm'] == farm && payload['p_removing'] == true;
        });
  }

  Future<void> deletePurchase({
    required String farmId,
    required String recordId,
    required int expectedRevision,
    required String request,
  }) async {
    if (farmId.trim().isEmpty ||
        recordId.trim().isEmpty ||
        request.trim().isEmpty ||
        expectedRevision < 0) {
      throw const FormatException('Choose a saved purchase to delete.');
    }
    if (!demo) {
      try {
        await _db.rpc(
          'delete_store_purchase',
          params: {
            'p_request': request,
            'p_farm': farmId,
            'p_entry': recordId,
            'p_kind': 'pl_purchase',
            'p_expected_revision': expectedRevision,
          },
        );
      } on PostgrestException catch (error) {
        if (error.code == 'PGRST202') {
          throw const FormatException(
            'Purchase deletion needs the latest database update. Please contact support.',
          );
        }
        rethrow;
      }
      return;
    }
    await _serialized(() async {
      await _checkAccess(farmId, removing: false);
      final prefs = await SharedPreferences.getInstance();
      final auditKey = '$_key:purchase-deletions';
      final previousAudit = prefs.getString(auditKey);
      final previousRecords = prefs.getString(_key);
      final deletions = jsonDecode(previousAudit ?? '[]') as List;
      final signature = jsonEncode([farmId, recordId, expectedRevision]);
      final identity = await _plDemoIdentity();
      final prior = deletions
          .where((entry) => entry['request'] == request)
          .firstOrNull;
      if (prior != null) {
        if (prior['payload'] != signature || prior['entered_by'] != identity) {
          throw const FormatException(
            'This deletion request was already used with different details.',
          );
        }
        return;
      }
      final rows = await _records();
      final index = rows.indexWhere(
        (row) =>
            row['id'] == recordId &&
            (row['payload'] as Map)['p_farm'] == farmId,
      );
      if (index < 0) {
        throw const FormatException(
          'This purchase is no longer in your farm’s Store.',
        );
      }
      final row = rows[index];
      final payload = row['payload'] as Map;
      final access = await (inventory ?? InventoryRepository(demo: true))
          .storeAccess(farmId);
      if (!access.canRemove) {
        throw const FormatException(
          'You can delete only your own unused purchases.',
        );
      }
      if ((row['revision'] as num? ?? 0) != expectedRevision) {
        throw const FormatException(
          'This purchase changed. Reopen it and try again.',
        );
      }
      if (payload['p_removing'] == true ||
          row['cycle_id'] != null ||
          row['edit_crop_id'] != null ||
          row['crop_id'] != null ||
          _plPurchaseWasUsed(rows, index)) {
        throw const FormatException(
          'This PL purchase has already supplied stock and cannot be deleted.',
        );
      }
      deletions.add({
        'request': request,
        'entry_id': recordId,
        'payload': signature,
        'entered_by': identity,
        'creation_request': row['request'],
        'previous_value': row,
        'activity_event': demoStoreActivity(
          key: 'store_purchase_deletions:pl_purchase:$recordId',
          farm: farmId,
          type: 'purchase_deleted',
          before: demoActivitySnapshot(row),
          actor: (await _plDemoActor()).name,
        ),
      });
      rows.removeAt(index);
      try {
        if (!await prefs.setString(auditKey, jsonEncode(deletions)) ||
            !await prefs.setString(_key, jsonEncode(rows))) {
          throw const FormatException(
            'Could not delete this purchase. Try again.',
          );
        }
      } catch (_) {
        if (previousAudit == null) {
          await prefs.remove(auditKey);
        } else {
          await prefs.setString(auditKey, previousAudit);
        }
        if (previousRecords == null) {
          await prefs.remove(_key);
        } else {
          await prefs.setString(_key, previousRecords);
        }
        rethrow;
      }
    });
  }

  Future<void> editRecord({
    required String farmId,
    required String recordId,
    required DateTime date,
    required int purchasedPl,
    required int bonusPl,
    String? eachPrice,
    String? totalPrice,
    String? transportationCharges,
    required int expectedRevision,
    required String request,
  }) async {
    if (farmId.trim().isEmpty ||
        recordId.trim().isEmpty ||
        request.trim().isEmpty ||
        expectedRevision < 0 ||
        purchasedPl < 0 ||
        purchasedPl > 999999999 ||
        bonusPl < 0 ||
        bonusPl > 999999999 ||
        purchasedPl + bonusPl <= 0 ||
        date.isBefore(DateTime(2000)) ||
        seedDate(date).compareTo(seedDate(_today())) > 0) {
      throw const FormatException('Check the PL quantity and Store date.');
    }
    final params = <String, dynamic>{
      'p_request': request,
      'p_farm': farmId,
      'p_record': recordId,
      'p_date': seedDate(date),
      'p_purchased': purchasedPl,
      'p_bonus': bonusPl,
      'p_each_price': eachPrice == null
          ? null
          : plPriceInRupees(eachPrice, false),
      'p_total_price': totalPrice == null ? null : normalizePlMoney(totalPrice),
      'p_transport': transportationCharges == null
          ? null
          : normalizePlMoney(transportationCharges),
      'p_expected_revision': expectedRevision,
    };
    if (!demo) {
      try {
        await _db.rpc('edit_store_pl_record', params: params);
      } on PostgrestException catch (error) {
        _rethrowDatabaseError(error);
      }
      return;
    }
    await _serialized(() async {
      await (inventory ?? InventoryRepository(demo: true)).assertDemoFarmActive(
        farmId,
      );
      final rows = await _records();
      final index = rows.indexWhere(
        (row) =>
            row['id'] == recordId &&
            (row['payload'] as Map)['p_farm'] == farmId,
      );
      if (index < 0) {
        throw const FormatException(
          'This PL record is not in your farm’s Store.',
        );
      }
      final row = rows[index];
      final original = Map<String, dynamic>.from(row['payload'] as Map);
      final removing = original['p_removing'] == true;
      if (await _plPurchaseProtected(rows, index)) {
        throw const FormatException(
          'This PL purchase has supplied stocking or stock removals. Correct stocking through its pond cycle; use Reset farm data for testing.',
        );
      }
      final access = await (inventory ?? InventoryRepository(demo: true))
          .storeAccess(farmId);
      final identity = await _plDemoIdentity();
      if (row['cycle_id'] != null ||
          row['edit_crop_id'] != null ||
          row['crop_id'] != null) {
        throw const FormatException(
          'Edit pond stocking from the pond’s Edit Cycle option.',
        );
      }
      if (!access.canRemove &&
          (removing || !access.canAdd || row['entered_by'] != identity)) {
        throw const FormatException('Store edit access not granted.');
      }
      if (!access.canRemove &&
          (eachPrice != null ||
              totalPrice != null ||
              transportationCharges != null)) {
        throw const FormatException('Only the farm owner can edit prices.');
      }
      final prefs = await SharedPreferences.getInstance();
      final journalKey = '$_key:edits';
      final edits = (jsonDecode(prefs.getString(journalKey) ?? '[]') as List);
      final signature = jsonEncode(params);
      final prior = edits.where((e) => e['request'] == request).firstOrNull;
      if (prior != null) {
        if (prior['payload'] != signature || prior['actor'] != identity) {
          throw const FormatException('This edit request was already used.');
        }
        return;
      }
      if ((row['revision'] as num? ?? 0) != expectedRevision) {
        throw const FormatException(
          'This record changed. Reopen it and try again.',
        );
      }
      if (!removing && purchasedPl == 0) {
        throw const FormatException('An addition must include Purchased PL.');
      }
      final originalTotal =
          (original['p_purchased'] as int) + (original['p_bonus'] as int);
      final targetTotal = purchasedPl + bonusPl;
      String scaled(String value) {
        final numerator = plCostInMinorUnits(value) * BigInt.from(targetTotal);
        final divisor = BigInt.from(originalTotal);
        return plCostFromMinorUnits(
          (numerator * BigInt.two + divisor) ~/ (divisor * BigInt.two),
        );
      }

      final nextTransport =
          params['p_transport'] as String? ??
          scaled(original['p_transport'].toString());
      final originalLanded = calculatedPlLandedCost(
        original['p_total_price'].toString(),
        original['p_transport'].toString(),
      );
      final frozenRate = row['frozen_landed_unit_cost']?.toString();
      final preservedLanded = frozenRate == null
          ? scaled(originalLanded)
          : plCostFromMinorUnits(
              _plEditRoundRatio(
                _plEditRateUnits(frozenRate) * BigInt.from(targetTotal),
                BigInt.from(10).pow(10),
              ),
            );
      final nextTotal =
          params['p_total_price'] as String? ??
          plCostFromMinorUnits(
            plCostInMinorUnits(preservedLanded) -
                plCostInMinorUnits(nextTransport),
          );
      final activityBefore = demoActivitySnapshot(row);
      row['initial_activity_value'] ??= (row['revision'] as num? ?? 0) == 0
          ? activityBefore
          : null;
      final updated = <String, dynamic>{
        ...original,
        'p_date': seedDate(date),
        'p_purchased': purchasedPl,
        'p_bonus': bonusPl,
        'p_each_price': params['p_each_price'] ?? original['p_each_price'],
        'p_total_price': nextTotal,
        'p_transport': nextTransport,
      };
      row['request_payload'] ??= Map<String, dynamic>.from(original);
      row['payload'] = updated;
      row['revision'] = expectedRevision + 1;
      row['frozen_landed_unit_cost'] =
          !removing && (totalPrice == null && transportationCharges == null)
          ? frozenRate ??
                _plEditRateString(
                  _plEditRoundRatio(
                    plCostInMinorUnits(originalLanded) *
                        BigInt.from(10).pow(10),
                    BigInt.from(originalTotal),
                  ),
                )
          : null;
      final cacheUpdates = await _replayDemoPlCosts(rows, farmId);
      // Every historical prefix must remain valid, including later pond stocking.
      // Saved carrying values of subsequent allocations remain fixed.
      for (var end = 1; end <= rows.length; end++) {
        final balance = _balanceFrom(rows.take(end).toList(), farmId);
        if (balance.totalPl == 0 &&
            plCostInMinorUnits(balance.remainingCost) != BigInt.zero) {
          throw const FormatException(
            'This edit would leave PL value without stock. Check the quantity and price.',
          );
        }
      }
      edits.add({'request': request, 'payload': signature, 'actor': identity});
      (row.putIfAbsent('activity_events', () => <dynamic>[]) as List).add(
        demoStoreActivity(
          key: 'store_entry_edit_requests:$request',
          farm: farmId,
          type: removing ? 'stock_removal_edited' : 'purchase_edited',
          before: activityBefore,
          after: demoActivitySnapshot(row),
          actor: (await _plDemoActor()).name,
        ),
      );
      final snapshot = prefs.getString(_key);
      final journalSnapshot = prefs.getString(journalKey);
      final cacheSnapshots = {
        for (final key in cacheUpdates.keys) key: prefs.getStringList(key),
      };
      try {
        if (!await prefs.setString(_key, jsonEncode(rows)) ||
            !await prefs.setString(journalKey, jsonEncode(edits))) {
          throw StateError(
            'Could not save PL Store changes. Please try again.',
          );
        }
        for (final entry in cacheUpdates.entries) {
          if (!await prefs.setStringList(
            entry.key,
            entry.value.map(jsonEncode).toList(),
          )) {
            throw const FormatException(
              'Could not update pond PL costs. Try again.',
            );
          }
        }
      } catch (_) {
        if (snapshot == null) {
          await prefs.remove(_key);
        } else {
          await prefs.setString(_key, snapshot);
        }
        if (journalSnapshot == null) {
          await prefs.remove(journalKey);
        } else {
          await prefs.setString(journalKey, journalSnapshot);
        }
        for (final entry in cacheSnapshots.entries) {
          if (entry.value == null) {
            await prefs.remove(entry.key);
          } else {
            await prefs.setStringList(entry.key, entry.value!);
          }
        }
        rethrow;
      }
    });
  }

  Future<Map<String, List<Map<String, dynamic>>>> _replayDemoPlCosts(
    List<Map<String, dynamic>> rows,
    String farm,
  ) async {
    var purchased = 0, bonus = 0;
    var poolCost = BigInt.zero;
    final crops = <String, ({int quantity, BigInt cost})>{};
    for (final row in rows) {
      final payload = row['payload'] as Map;
      if (payload['p_farm'] != farm) continue;
      final removing = payload['p_removing'] == true;
      final rowPurchased = payload['p_purchased'] as int;
      final rowBonus = payload['p_bonus'] as int;
      final total = rowPurchased + rowBonus;
      final crop =
          (row['cycle_id'] ?? row['edit_crop_id'] ?? row['crop_id']) as String?;
      if (removing) {
        if (rowPurchased > purchased || rowBonus > bonus) {
          throw const FormatException(
            'This edit would exceed PL already stocked or removed. Correct dependent entries first.',
          );
        }
        final carrying = allocatedPlCost(
          purchased + bonus,
          total,
          plCostFromMinorUnits(poolCost),
        );
        final minor = plCostInMinorUnits(carrying);
        row['carrying_cost'] = carrying;
        poolCost -= minor;
        purchased -= rowPurchased;
        bonus -= rowBonus;
        if (crop != null) {
          final current = crops[crop] ?? (quantity: 0, cost: BigInt.zero);
          crops[crop] = (
            quantity: current.quantity + total,
            cost: current.cost + minor,
          );
        }
      } else {
        BigInt added;
        if (row['edit_crop_id'] != null && total > 0) {
          final current = crops[crop];
          if (current == null || total > current.quantity) {
            throw const FormatException(
              'This PL return has no matching pond allocation.',
            );
          }
          final returned = allocatedPlCost(
            current.quantity,
            total,
            plCostFromMinorUnits(current.cost),
          );
          added = plCostInMinorUnits(returned);
          payload['p_total_price'] = returned;
          payload['p_transport'] = '0.00';
          crops[crop!] = (
            quantity: current.quantity - total,
            cost: current.cost - added,
          );
        } else {
          added = plCostInMinorUnits(
            calculatedPlLandedCost(
              payload['p_total_price'].toString(),
              payload['p_transport'].toString(),
            ),
          );
        }
        poolCost += added;
        purchased += rowPurchased;
        bonus += rowBonus;
      }
      if (crop != null &&
          row['edit_allocation'] is Map &&
          crops[crop] != null) {
        (row['edit_allocation'] as Map)['landed_cost'] = plCostFromMinorUnits(
          crops[crop]!.cost,
        );
      }
    }
    if (crops.isEmpty) return {};
    final prefs = await SharedPreferences.getInstance();
    List<Map<String, dynamic>> cached(String key) =>
        (prefs.getStringList(key) ?? [])
            .map((r) => Map<String, dynamic>.from(jsonDecode(r) as Map))
            .toList();
    final ponds = cached(QuickInputRepository.pondsKey);
    final cycles = cached(QuickInputRepository.cyclesKey);
    for (final cycle in cycles) {
      final crop = crops[cycle['id']];
      if (crop == null) continue;
      cycle['total_pl_price_rupees'] = double.parse(
        plCostFromMinorUnits(crop.cost),
      );
      cycle['store_pl_repriced'] = true;
    }
    for (final pond in ponds) {
      final crop = crops[pond['current_crop_id']];
      if (crop == null) continue;
      pond['total_pl_price_rupees'] = double.parse(
        plCostFromMinorUnits(crop.cost),
      );
      pond['store_pl_repriced'] = true;
    }
    return {
      QuickInputRepository.pondsKey: ponds,
      QuickInputRepository.cyclesKey: cycles,
    };
  }
}

BigInt _plEditRoundRatio(BigInt numerator, BigInt denominator) =>
    (numerator * BigInt.two + denominator) ~/ (denominator * BigInt.two);

BigInt _plEditRateUnits(String value) {
  final parts = value.split('.');
  final fraction = parts.length > 1 ? parts[1] : '';
  return BigInt.parse(parts[0]) * BigInt.from(10).pow(12) +
      BigInt.parse(fraction.padRight(12, '0'));
}

String _plEditRateString(BigInt value) {
  final digits = value.toString().padLeft(13, '0');
  return '${digits.substring(0, digits.length - 12)}.${digits.substring(digits.length - 12)}';
}
