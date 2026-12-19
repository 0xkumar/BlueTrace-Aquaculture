import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import 'farm_local_data.dart';
import 'seed_repository.dart';
import 'session_drafts.dart';
import 'session_provider.dart';

final farmWorkspaceRepositoryProvider = Provider((ref) {
  final account = ref.watch(authUserIdProvider);
  return FarmWorkspaceRepository(accountId: account);
});

final activeFarmProvider = AsyncNotifierProvider<ActiveFarm, FarmChoice?>(
  ActiveFarm.new,
);

// Forms receive only this farm; the complete list belongs in Farm Settings.
final currentFarmChoicesProvider = FutureProvider<List<FarmChoice>>((
  ref,
) async {
  final farm = await ref.watch(activeFarmProvider.future);
  return farm == null ? [] : [farm];
});

class ActiveFarm extends AsyncNotifier<FarmChoice?> {
  int _selectionVersion = 0;
  int _buildVersion = 0;
  String? _lastFarmId;
  int get selectionVersion => _selectionVersion;
  @override
  Future<FarmChoice?> build() async {
    final version = ++_buildVersion;
    final repository = ref.watch(farmWorkspaceRepositoryProvider);
    final farms = await ref.watch(seedFarmsProvider.future);
    bool isCurrent() => ref.mounted && version == _buildVersion;
    if (!isCurrent()) return null;
    final selected = await repository.restoreSelection(
      farms,
      isCurrent: isCurrent,
    );
    if (!isCurrent()) return null;
    if (_lastFarmId != null && _lastFarmId != selected?.id) {
      ref.read(sessionDraftStoreProvider).expire();
      ref.invalidate(sessionDraftStoreProvider);
    }
    _lastFarmId = selected?.id;
    return selected;
  }

  Future<void> select(String id) async {
    final version = ++_selectionVersion;
    if (state.isLoading) await ref.read(activeFarmProvider.future);
    if (!ref.mounted || version != _selectionVersion) return;
    // Refresh authorization before switching, including removed memberships.
    final repository = ref.read(farmWorkspaceRepositoryProvider);
    final account = ref.read(authUserIdProvider);
    final farms = await ref.read(seedRepositoryProvider).farms();
    final farm = farms.where((farm) => farm.id == id).firstOrNull;
    if (farm == null) {
      throw const FormatException('You no longer have access to this farm.');
    }
    if (!ref.mounted || ref.read(authUserIdProvider) != account) {
      throw const FormatException('Your session changed. Please try again.');
    }
    if (state.isLoading) await ref.read(activeFarmProvider.future);
    bool isCurrent() =>
        ref.mounted &&
        version == _selectionVersion &&
        ref.read(authUserIdProvider) == account;
    if (!isCurrent()) return;
    if (!await repository.saveSelection(id, isCurrent: isCurrent)) return;
    if (!isCurrent()) return;
    ref.read(sessionDraftStoreProvider).expire();
    ref.invalidate(sessionDraftStoreProvider);
    _lastFarmId = farm.id;
    state = AsyncData(farm);
  }
}

class FarmWorkspaceRepository {
  FarmWorkspaceRepository({bool? demo, this.accountId, this.client})
    : demo = demo ?? AppConfig.demoMode;

  final bool demo;
  final String? accountId;
  final SupabaseClient? client;
  SupabaseClient get db => client ?? Supabase.instance.client;
  static const demoFarmsKey = 'aqualedger.demo.farms.v1';

  Future<String> _selectionKey() async {
    final prefs = await SharedPreferences.getInstance();
    final account =
        accountId ??
        (demo
            ? prefs.getString('aqualedger.demo.account-phone.v1')
            : db.auth.currentUser?.id) ??
        'demo';
    return 'bluetrace.active-farm.v1:$account';
  }

  Future<String?> selectedId() async =>
      (await SharedPreferences.getInstance()).getString(await _selectionKey());

  Future<bool> saveSelection(String id, {bool Function()? isCurrent}) =>
      FarmLocalData.serialized(() async {
        final prefs = await SharedPreferences.getInstance();
        final key = await _selectionKey();
        if (isCurrent != null && !isCurrent()) return false;
        if (!await prefs.setString(key, id)) {
          await prefs.reload();
          throw const FormatException(
            'Could not save the selected farm. Try again.',
          );
        }
        return true;
      });

  Future<FarmChoice?> restoreSelection(
    List<FarmChoice> farms, {
    bool Function()? isCurrent,
  }) => FarmLocalData.serialized(() async {
    final prefs = await SharedPreferences.getInstance();
    final key = await _selectionKey();
    if (isCurrent != null && !isCurrent()) return null;
    final saved = prefs.getString(key);
    final selected =
        farms.where((farm) => farm.id == saved).firstOrNull ??
        farms.firstOrNull;
    if (selected != null &&
        selected.id != saved &&
        !await prefs.setString(key, selected.id)) {
      await prefs.reload();
      throw const FormatException(
        'Could not save the selected farm. Try again.',
      );
    }
    return selected;
  });

  Future<String> create({
    required String name,
    required String location,
    required String request,
  }) async {
    final cleanName = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    final cleanLocation = location.trim();
    if (cleanName.isEmpty ||
        cleanName.runes.length > 120 ||
        cleanLocation.isEmpty ||
        cleanLocation.runes.length > 240 ||
        !Uuid.isValidUUID(fromString: request)) {
      throw const FormatException(
        'Enter a farm name (up to 120 characters) and location (up to 240 characters).',
      );
    }
    if (!demo) {
      return await db.rpc(
            'create_farm_workspace',
            params: {
              'p_name': cleanName,
              'p_location': cleanLocation,
              'p_request': request,
            },
          )
          as String;
    }
    return FarmLocalData.serialized(() async {
      final prefs = await SharedPreferences.getInstance();
      final farms = await demoFarms(prefs);
      final previous = farms
          .where((farm) => farm['request'] == request)
          .firstOrNull;
      if (previous != null) {
        if (previous['name'] != cleanName ||
            previous['location'] != cleanLocation) {
          throw const FormatException(
            'This request already created a different farm.',
          );
        }
        return previous['id'] as String;
      }
      if (farms.any(
        (farm) =>
            (farm['name'] as String).toLowerCase() == cleanName.toLowerCase(),
      )) {
        throw const FormatException('You already have a farm with this name.');
      }
      final id = const Uuid().v4();
      farms.add({
        'id': id,
        'name': cleanName,
        'location': cleanLocation,
        'request': request,
      });
      if (!await prefs.setStringList(
        demoFarmsKey,
        farms.map(jsonEncode).toList(),
      )) {
        await prefs.reload();
        throw const FormatException(
          'Could not create the farm on this device. Try again.',
        );
      }
      return id;
    });
  }

  static Future<List<Map<String, dynamic>>> demoFarms(
    SharedPreferences prefs,
  ) async {
    final saved = prefs.getStringList(demoFarmsKey);
    if (saved != null) {
      return saved
          .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
          .toList();
    }
    final pondFarmIds = (prefs.getStringList(SeedRepository.pondsKey) ?? [])
        .map((raw) => jsonDecode(raw) as Map)
        .where((pond) => pond['deleted'] != true)
        .map((pond) => pond['farm_id'] as String? ?? 'demo-farm')
        .toSet();
    final primary =
        prefs.getString('aqualedger.demo.active-farm-id.v1') ??
        pondFarmIds.firstOrNull ??
        'demo-farm';
    return [
      {
        'id': primary,
        'name': prefs.getString(SeedRepository.farmKey) ?? 'My demo farm',
        'location': prefs.getString('aqualedger.demo.farm-location.v1') ?? '',
      },
      for (final id in pondFarmIds.where((id) => id != primary))
        {
          'id': id,
          'name': 'Farm ${pondFarmIds.toList().indexOf(id) + 1}',
          'location': '',
        },
    ];
  }
}
