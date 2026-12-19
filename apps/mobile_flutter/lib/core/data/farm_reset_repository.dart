part of 'inventory_repository.dart';

final farmResetRepositoryProvider = Provider(
  (ref) => FarmResetRepository(
    ref.watch(inventoryRepositoryProvider),
    accountId: ref.watch(authUserIdProvider),
  ),
);

class FarmResetPreview {
  const FarmResetPreview(this.data);
  final Map<String, dynamic> data;
  String get name => data['name'] as String;
  int count(String key) => (data[key] as num? ?? 0).toInt();
}

class FarmResetRepository {
  FarmResetRepository(this.inventory, {this.accountId});
  final InventoryRepository inventory;
  final String? accountId;
  static const activeDemoFarmKey = 'aqualedger.demo.active-farm-id.v1';
  static const resetDemoFarmsKey = 'aqualedger.demo.reset-farms.v1';

  Future<FarmResetPreview> preview(FarmChoice farm) async {
    if (!inventory.demo) {
      final data = await inventory.db
          .rpc('preview_farm_reset', params: {'p_farm': farm.id})
          .timeout(const Duration(seconds: 30));
      final preview = Map<String, dynamic>.from(data as Map);
      if (preview['reset_mode'] != 'delete_all') {
        throw const FormatException(
          'Complete farm reset needs the latest database update. Please contact support.',
        );
      }
      return FarmResetPreview(preview);
    }
    if (!(await inventory.storeAccess(farm.id)).canRemove) {
      throw const FormatException('Only the farm owner can reset farm data.');
    }
    final prefs = await SharedPreferences.getInstance();
    await inventory.assertDemoFarmActive(farm.id);
    final ponds = _rows(
      prefs,
      QuickInputRepository.pondsKey,
    ).where((p) => (p['farm_id'] ?? 'demo-farm') == farm.id).toList();
    final ids = ponds.map((p) => p['id']).toSet();
    final state = await inventory._state();
    final products = (state['products'] as List)
        .where((p) => p['farm_id'] == farm.id)
        .toList();
    final productIds = products.map((p) => p['id']).toSet();
    return FarmResetPreview({
      'name': farm.name,
      'reset_mode': 'delete_all',
      'ponds': ponds.length,
      'cycles': _rows(
        prefs,
        QuickInputRepository.cyclesKey,
      ).where((c) => ids.contains(c['pond_id'])).length,
      'products': products.length,
      'purchases': (state['receipts'] as List)
          .where((r) => productIds.contains(r['product_id']))
          .length,
      'pl_purchases': prefs
          .getKeys()
          .where(
            (key) =>
                key.startsWith('aqualedger.store-pl.v1:') &&
                !key.substring('aqualedger.store-pl.v1:'.length).contains(':'),
          )
          .expand((key) => jsonDecode(prefs.getString(key) ?? '[]') as List)
          .where(
            (row) =>
                row['payload']?['p_farm'] == farm.id &&
                row['payload']?['p_removing'] != true,
          )
          .length,
    });
  }

  List<Map<String, dynamic>> _rows(SharedPreferences prefs, String key) =>
      (prefs.getStringList(key) ?? [])
          .map((s) => Map<String, dynamic>.from(jsonDecode(s) as Map))
          .toList();

  Future<String> reset({
    required FarmChoice farm,
    required String confirmation,
    required String request,
  }) async {
    if (confirmation != farm.name || request.isEmpty) {
      throw const FormatException(
        'Type the farm name exactly to confirm the reset.',
      );
    }
    if (!inventory.demo) {
      final account = accountId ?? inventory.db.auth.currentUser?.id ?? 'demo';
      await FarmLocalData.beginReset(
        account: account,
        request: request,
        farm: farm.id,
        confirmation: confirmation,
      );
      dynamic result;
      try {
        result = await inventory.db
            .rpc(
              'reset_farm_data_cleanly',
              params: {
                'p_request': request,
                'p_farm': farm.id,
                'p_confirmation': confirmation,
              },
            )
            .timeout(const Duration(seconds: 45));
      } on PostgrestException catch (error) {
        if ({
          '42501',
          '22023',
          '23503',
          '23505',
          '23514',
          '42883',
          'PGRST202',
          'PGRST301',
        }.contains(error.code)) {
          await FarmLocalData.forgetPending(
            '${FarmLocalData.pendingResetPrefix}$account:$request',
          );
        }
        rethrow;
      }
      return FarmLocalData.finishReset(
        result: result as Map,
        accounts: {account},
        pendingKey: '${FarmLocalData.pendingResetPrefix}$account:$request',
      );
    }
    var localFarmIds = <String>{farm.id};
    var localPondIds = <String>{};
    final replacement = await FarmLocalData.serialized(
      () => inventory._serialized(() async {
        if (!(await inventory.storeAccess(farm.id)).canRemove) {
          throw const FormatException(
            'Only the farm owner can reset farm data.',
          );
        }
        if (confirmation != farm.name || request.isEmpty) {
          throw const FormatException(
            'Type the farm name exactly to confirm the reset.',
          );
        }
        final prefs = await SharedPreferences.getInstance();
        final requestKey = 'aqualedger.demo.farm-reset.$request';
        final previous = prefs.getString(requestKey);
        if (previous != null) {
          final data = jsonDecode(previous) as Map;
          if (data['farm'] != farm.id || data['confirmation'] != confirmation) {
            throw const FormatException(
              'This reset request was already used with different details.',
            );
          }
          var current = data['new_farm'] as String;
          localFarmIds = Set<String>.from(
            data['cleanup_farms'] as List? ?? [farm.id],
          );
          localPondIds = Set<String>.from(data['cleanup_ponds'] as List? ?? []);
          final seen = <String>{};
          while (seen.add(current)) {
            final next = prefs
                .getKeys()
                .where((key) => key.startsWith('aqualedger.demo.farm-reset.'))
                .map((key) => jsonDecode(prefs.getString(key)!) as Map)
                .where((row) => row['farm'] == current)
                .firstOrNull;
            if (next == null) break;
            current = next['new_farm'] as String;
          }
          return current;
        }
        if ((prefs.getStringList(resetDemoFarmsKey) ?? []).contains(farm.id)) {
          throw const FormatException(
            'This farm was reset. Refresh your farm list.',
          );
        }
        final before = {for (final key in prefs.getKeys()) key: prefs.get(key)};
        final newFarm = const Uuid().v4();
        // Include archived predecessors created by older demo versions. Keep only
        // small request tombstones; never retain copies of deleted farm records.
        final requests = <String, Map>{
          for (final key in before.keys.where(
            (key) => key.startsWith('aqualedger.demo.farm-reset.'),
          ))
            key: jsonDecode(before[key] as String) as Map,
        };
        final farmIds = <String>{farm.id};
        var expanded = true;
        while (expanded) {
          expanded = false;
          for (final row in requests.values) {
            if (farmIds.contains(row['new_farm']) &&
                farmIds.add(row['farm'] as String)) {
              expanded = true;
            }
          }
        }
        final ponds = [
          ..._rows(prefs, QuickInputRepository.pondsKey),
          for (final row in requests.values)
            if (farmIds.contains(row['farm']))
              ...((row['ponds'] as List?) ?? []).cast<Map>().map(
                Map<String, dynamic>.from,
              ),
        ];
        final oldIds = ponds
            .where((p) => farmIds.contains(p['farm_id'] ?? 'demo-farm'))
            .map((p) => p['id'])
            .toSet();
        localFarmIds = farmIds;
        localPondIds = oldIds.cast<String>();
        final state = await inventory._state();
        final productIds = (state['products'] as List)
            .where((p) => farmIds.contains(p['farm_id']))
            .map((p) => p['id'])
            .toSet();
        final cycleIds = _rows(prefs, QuickInputRepository.cyclesKey)
            .where((c) => oldIds.contains(c['pond_id']))
            .expand((c) => [c['id'], '${c['pond_id']}:${c['stocking_date']}'])
            .toSet();
        final removedIds = <dynamic>{
          ...farmIds,
          ...oldIds,
          ...cycleIds,
          ...productIds,
        };
        const referenceKeys = {
          'id',
          'farm',
          'p_farm_id',
          'farm_id',
          'p_farm',
          'pond_id',
          'source_pond_id',
          'destination_pond_id',
          'previous_destination_pond_id',
          'crop_id',
          'source_crop_id',
          'destination_crop_id',
          'product_id',
          'inventory_product_id',
          'receipt_id',
          'removal_id',
          'store_pl_record_id',
          'cycle_edit_request_id',
        };
        bool belongs(Map row) {
          if (row.entries.any(
            (e) =>
                referenceKeys.contains(e.key) && removedIds.contains(e.value),
          )) {
            return true;
          }
          for (final key in ['payload', 'previous_value', 'previous']) {
            dynamic value = row[key];
            if (value is String) {
              try {
                value = jsonDecode(value);
              } on FormatException {
                continue;
              }
            }
            if (value is Map && belongs(value)) return true;
            if (value is List && value.any(removedIds.contains)) return true;
          }
          return false;
        }

        // Collect dependent record IDs before pruning requests/snapshots that refer
        // to them. Repeat until nested references no longer expand the scope.
        void collect(dynamic value) {
          if (value is List) {
            for (final row in value) {
              collect(row);
            }
          } else if (value is Map) {
            if (belongs(value) && value['id'] != null) {
              removedIds.add(value['id']);
            }
            for (final row in value.values) {
              collect(row);
            }
          }
        }

        final decoded = <String, dynamic>{};
        for (final item in before.entries) {
          final key = item.key;
          if ((!key.startsWith('aqualedger.demo.') &&
                  !key.startsWith('aqualedger.store-pl.v1:') &&
                  !key.startsWith('aqualedger.pond-organization.')) ||
              key.contains('farm-reset.') ||
              key == activeDemoFarmKey ||
              key == resetDemoFarmsKey ||
              key == FarmWorkspaceRepository.demoFarmsKey) {
            continue;
          }
          final value = item.value;
          try {
            if (value is String) decoded[key] = jsonDecode(value);
            if (value is List<String>) {
              decoded[key] = value.map((row) {
                try {
                  return jsonDecode(row);
                } on FormatException {
                  return row;
                }
              }).toList();
            }
          } on FormatException {
            // Login and display preferences are plain strings.
          }
        }
        var size = -1;
        while (size != removedIds.length) {
          size = removedIds.length;
          for (final value in decoded.values) {
            collect(value);
          }
        }
        final removed = Object();
        dynamic prune(dynamic value) {
          if (value is String && removedIds.contains(value)) return removed;
          if (value is List) {
            return value
                .map(prune)
                .where((v) => !identical(v, removed))
                .toList();
          }
          if (value is Map) {
            if (belongs(value)) return removed;
            final result = <String, dynamic>{};
            for (final e in value.entries) {
              if (removedIds.contains(e.key)) continue;
              final clean = prune(e.value);
              if (!identical(clean, removed)) result[e.key as String] = clean;
            }
            if (value['pond_ids'] is List &&
                (value['pond_ids'] as List).any(removedIds.contains) &&
                (result['pond_ids'] as List).isEmpty) {
              return removed;
            }
            return result;
          }
          return value;
        }

        Future<void> saveList(String key, List<String> value) async {
          if (!await prefs.setStringList(key, value)) {
            throw const FormatException(
              'Could not save the farm reset. Try again.',
            );
          }
        }

        Future<void> saveString(String key, String value) async {
          if (!await prefs.setString(key, value)) {
            throw const FormatException(
              'Could not save the farm reset. Try again.',
            );
          }
        }

        try {
          for (final key in before.keys.where(
            (key) =>
                (key.startsWith('aqualedger.demo.pond-insights.') &&
                    oldIds.any((id) => key.endsWith('.$id'))) ||
                key.startsWith('bluetrace.reports.v1:') &&
                    farmIds.any(
                      (id) =>
                          key.endsWith(':$id') || key.endsWith(':$id:editor'),
                    ),
          )) {
            if (!await prefs.remove(key)) {
              throw const FormatException(
                'Could not save the farm reset. Try again.',
              );
            }
          }
          for (final item in decoded.entries) {
            final clean = prune(item.value);
            if (identical(clean, removed)) {
              if (!await prefs.remove(item.key)) {
                throw const FormatException(
                  'Could not save the farm reset. Try again.',
                );
              }
            } else if (before[item.key] is List<String>) {
              await saveList(
                item.key,
                (clean as List)
                    .map((row) => row is String ? row : jsonEncode(row))
                    .toList(),
              );
            } else {
              await saveString(item.key, jsonEncode(clean));
            }
          }
          for (final item in requests.entries) {
            if (!farmIds.contains(item.value['farm'])) continue;
            await saveString(
              item.key,
              jsonEncode({
                for (final key in ['farm', 'confirmation', 'new_farm'])
                  key: item.value[key],
              }),
            );
          }
          await saveString(
            requestKey,
            jsonEncode({
              'farm': farm.id,
              'confirmation': confirmation,
              'new_farm': newFarm,
              'cleanup_farms': farmIds.toList(),
              'cleanup_ponds': oldIds.toList(),
            }),
          );
          final farmList = await FarmWorkspaceRepository.demoFarms(prefs);
          await saveList(
            FarmWorkspaceRepository.demoFarmsKey,
            farmList
                .map(
                  (row) => jsonEncode(
                    farmIds.contains(row['id']) ? {...row, 'id': newFarm} : row,
                  ),
                )
                .toList(),
          );
          await saveString(activeDemoFarmKey, newFarm);
          await saveList(
            resetDemoFarmsKey,
            {
              ...prefs.getStringList(resetDemoFarmsKey) ?? [],
              ...farmIds,
            }.toList(),
          );
          return newFarm;
        } catch (_) {
          for (final key in prefs.getKeys().difference(before.keys.toSet())) {
            await prefs.remove(key);
          }
          for (final item in before.entries) {
            final value = item.value;
            if (value is String) {
              await prefs.setString(item.key, value);
            } else if (value is List<String>) {
              await prefs.setStringList(item.key, value);
            } else if (value is bool) {
              await prefs.setBool(item.key, value);
            } else if (value is int) {
              await prefs.setInt(item.key, value);
            } else if (value is double) {
              await prefs.setDouble(item.key, value);
            }
          }
          rethrow;
        }
      }),
    );
    final prefs = await SharedPreferences.getInstance();
    await FarmLocalData.clear(
      farms: localFarmIds,
      replacement: replacement,
      ponds: localPondIds,
      accounts: {
        accountId ?? 'demo',
        if (prefs.getString('aqualedger.demo.account-phone.v1')
            case final String phone)
          phone,
      },
    );
    return replacement;
  }
}
