part of 'inventory_repository.dart';

/// The inline forms use an atomic batch rather than the legacy single-product
/// day RPC. Stable record IDs make retries safe after a lost response.
extension PondRecordRepository on InventoryRepository {
  static const _applicationsKey = 'aqualedger.demo.applications.v1';

  Future<List<PondRecordEntry>> recordEntries(
    QuickPond pond, {
    required bool feed,
    DateTime? date,
  }) async {
    List<Map<String, dynamic>> rows;
    if (!demo && !feed && pond.supportsPreparation) {
      final history =
          await PondPreparationRepository(
            demo: false,
            client: client,
          ).currentRecords(
            pond.id,
            pond.active ? pond.data['current_crop_id'] as String? : null,
          );
      rows = (history['applications'] as List? ?? const [])
          .whereType<Map>()
          .map((r) => Map<String, dynamic>.from(r))
          .where((r) => date == null || r['treatment_date'] == seedDate(date))
          .toList();
    } else if (demo) {
      final prefs = await SharedPreferences.getInstance();
      rows =
          (prefs.getStringList(
                    feed ? QuickInputRepository.feedKey : _applicationsKey,
                  ) ??
                  [])
              .map((raw) => Map<String, dynamic>.from(jsonDecode(raw)))
              .toList();
      // Older demo treatments did not have IDs. Assign once so edits are stable.
      var changed = false;
      for (final row in rows) {
        if (row['updated_at'] == null) {
          row['updated_at'] = DateTime.now().toUtc().toIso8601String();
          changed = true;
        }
        if (row['id'] == null) {
          row['id'] = const Uuid().v4();
          changed = true;
        }
      }
      if (changed) {
        await prefs.setStringList(
          feed ? QuickInputRepository.feedKey : _applicationsKey,
          rows.map(jsonEncode).toList(),
        );
      }
      rows = rows.where((row) {
        if (row['pond_id'] != pond.id) return false;
        if (feed) {
          return recordBelongsToCrop(row, pond.data, 'feed_date') &&
              row['feed_date'] == seedDate(date!);
        }
        if (pond.supportsPreparation) {
          final sessions = PondPreparationRepository.readRows(
            prefs,
            PondPreparationRepository.demoKey,
          );
          final period = sessions
              .where(
                (s) =>
                    s['pond_id'] == pond.id &&
                    s['crop_id'] ==
                        (pond.active ? pond.data['current_crop_id'] : null),
              )
              .firstOrNull;
          if (!pond.active) {
            if (period == null || row['preparation_id'] != period['id']) {
              return false;
            }
          } else if (row['crop_id'] != null) {
            if (row['crop_id'] != pond.data['current_crop_id']) {
              return false;
            }
          } else if (row['preparation_id'] != null) {
            return false;
          } else {
            final day =
                row['treatment_date'] ??
                row['application_date']?.toString().substring(0, 10) ??
                '';
            if (day.compareTo(seedDate(pond.stockingDate!)) < 0) return false;
          }
        }
        final treatmentDay =
            row['treatment_date'] ??
            row['application_date']?.toString().substring(0, 10) ??
            '';
        return treatmentDay.compareTo(
                  seedDate(pond.recordFirstDate(preparation: !feed)!),
                ) >=
                0 &&
            (date == null || treatmentDay == seedDate(date));
      }).toList();
    } else if (feed) {
      rows = await db
          .from('pond_feed_entries')
          .select(
            'id,feed_date,session_number,session_label,feed_product_id,inventory_product_id,quantity_kg,created_at,updated_at,feed_products(brand,product_name,stage)',
          )
          .eq('pond_id', pond.id)
          .eq(
            'crop_id',
            await QuickInputRepository(
              demo: false,
              client: client,
            ).currentFeedCropId(pond.id),
          )
          .eq('feed_date', seedDate(date!))
          .order('session_number');
    } else {
      var query = db
          .from('pond_application_entries')
          .select(
            'id,treatment_date,application_date,display_name_snapshot,quantity,unit,inventory_product_id,created_at,updated_at',
          )
          .eq('pond_id', pond.id)
          .gte(
            'treatment_date',
            seedDate(pond.recordFirstDate(preparation: true)!),
          );
      if (date != null) query = query.eq('treatment_date', seedDate(date));
      rows = await query.order('treatment_date').order('created_at');
    }
    rows.sort((a, b) => PondRecordEntry.compareDailyRows(a, b, feed: feed));
    final stock = feed ? await this.stock(pond.farmId) : <InventoryItem>[];
    return rows.map((row) {
      final product = row['feed_products'] as Map?;
      final item = stock
          .where((item) => item.id == row['inventory_product_id'])
          .firstOrNull;
      final name = feed
          ? item?.name ??
                [
                  product?['brand'] ?? '',
                  product?['product_name'] ?? '',
                ].where((part) => part.toString().trim().isNotEmpty).join(' · ')
          : row['display_name_snapshot'] ?? row['display_name'] ?? '';
      return PondRecordEntry(
        id: row['id'],
        date: DateTime.parse(
          (feed
                  ? row['feed_date']
                  : row['treatment_date'] ??
                        row['application_date'].toString().substring(0, 10))
              as String,
        ),
        name: name.isEmpty ? 'Saved feed product' : name,
        quantity: (row[feed ? 'quantity_kg' : 'quantity'] as num?)?.toDouble(),
        session: (row['session_number'] as num?)?.toInt(),
        sessionLabel: row['session_label'] as String?,
        feedProductId: row['feed_product_id'] as String?,
        inventoryProductId: row['inventory_product_id'] as String?,
        unit: feed ? 'kg' : row['unit'] as String? ?? '',
        revision: row['updated_at'] as String?,
      );
    }).toList();
  }

  Future<PondRecordEntry?> lastFeedChoice(QuickPond pond) async {
    DateTime? day;
    if (demo) {
      final prefs = await SharedPreferences.getInstance();
      final rows =
          (prefs.getStringList(QuickInputRepository.feedKey) ?? [])
              .map((raw) => Map<String, dynamic>.from(jsonDecode(raw)))
              .where(
                (row) =>
                    recordBelongsToCrop(row, pond.data, 'feed_date') &&
                    (row['feed_date'] as String).compareTo(
                          seedDate(pond.firstRecordDate!),
                        ) >=
                        0,
              )
              .toList()
            ..sort(
              (
                a,
                b,
              ) => '${b['feed_date']}:${(b['session_number'] as int).toString().padLeft(8, '0')}'
                  .compareTo(
                    '${a['feed_date']}:${(a['session_number'] as int).toString().padLeft(8, '0')}',
                  ),
            );
      if (rows.isNotEmpty) day = DateTime.parse(rows.first['feed_date']);
    } else {
      final row = await db
          .from('pond_feed_entries')
          .select('feed_date')
          .eq('pond_id', pond.id)
          .eq(
            'crop_id',
            await QuickInputRepository(
              demo: false,
              client: client,
            ).currentFeedCropId(pond.id),
          )
          .gte('feed_date', seedDate(pond.firstRecordDate!))
          .order('feed_date', ascending: false)
          .order('session_number', ascending: false)
          .limit(1)
          .maybeSingle();
      if (row != null) day = DateTime.parse(row['feed_date']);
    }
    return day == null
        ? null
        : (await recordEntries(pond, feed: true, date: day)).lastOrNull;
  }

  Future<List<PondRecordEntry>> saveRecordEntries(
    QuickPond pond,
    List<PondRecordEntry> entries, {
    required bool feed,
  }) async {
    if (entries.isEmpty) return [];
    if (!pond.active && (feed || !pond.supportsPreparation)) {
      throw const FormatException('Start an active pond cycle first.');
    }
    final today = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    for (final entry in entries) {
      entry.validate(
        pond.recordFirstDate(preparation: !feed)!,
        DateTime(today.year, today.month, today.day),
        feed: feed,
      );
    }
    if (!demo) {
      try {
        await _validateLivePurchaseDates(pond.farmId, [
          for (final entry in entries)
            if (entry.inventoryProductId != null)
              (
                productId: entry.inventoryProductId!,
                date: entry.date,
                quantity: entry.quantity!,
              ),
        ]);
        final result = await db.rpc(
          'save_pond_record_entries',
          params: {
            'p_pond': pond.id,
            'p_feed': feed,
            'p_entries': entries.map((entry) => entry.toJson()).toList(),
          },
        );
        return (result as List)
            .map(
              (row) => PondRecordEntry.fromJson(
                Map<String, dynamic>.from(row as Map),
              ),
            )
            .toList();
      } on PostgrestException catch (error) {
        if (error.code == 'PGRST202') {
          throw const FormatException(
            'The record service needs an update. Your entries are still here; contact support before retrying.',
          );
        }
        rethrow;
      }
    }
    return _serialized(() => _saveDemoRecords(pond, entries, feed: feed));
  }

  Future<void> deleteRecordEntry(
    QuickPond pond,
    PondRecordEntry entry, {
    required bool feed,
  }) async {
    if ((!pond.active && (feed || !pond.supportsPreparation)) ||
        entry.date.isBefore(pond.recordFirstDate(preparation: !feed)!)) {
      throw const FormatException(
        'This entry is outside the active pond cycle.',
      );
    }
    if (!demo) {
      try {
        await db.rpc(
          'delete_pond_record_entry',
          params: {
            'p_pond': pond.id,
            'p_feed': feed,
            'p_entry': entry.id,
            'p_expected_revision': entry.revision,
          },
        );
      } on PostgrestException catch (error) {
        if (error.code == 'PGRST202') {
          throw const FormatException(
            'Deleting records needs the latest database update. Your saved entry has not been removed.',
          );
        }
        rethrow;
      }
      return;
    }
    await _serialized(
      () => _saveDemoRecords(pond, [], feed: feed, deleting: entry),
    );
  }

  Future<List<PondRecordEntry>> _saveDemoRecords(
    QuickPond pond,
    List<PondRecordEntry> entries, {
    required bool feed,
    PondRecordEntry? deleting,
  }) async {
    await assertDemoFarmActive(pond.farmId);
    final prefs = await SharedPreferences.getInstance();
    if (pond.supportsPreparation) {
      final current = (await QuickInputRepository(
        demo: true,
      ).ponds()).where((p) => p.id == pond.id).firstOrNull;
      if (current == null ||
          current.active != pond.active ||
          current.data['current_crop_id'] != pond.data['current_crop_id']) {
        throw const FormatException(
          'This pond cycle changed. Reload before saving.',
        );
      }
    }
    final state = await _state();
    final key = feed ? QuickInputRepository.feedKey : _applicationsKey;
    final rows = (prefs.getStringList(key) ?? [])
        .map((raw) => Map<String, dynamic>.from(jsonDecode(raw)))
        .toList();
    final usage = state['usage'] as List;
    final now = DateTime.now().toUtc().toIso8601String();
    const deletedKey = 'aqualedger.demo.deleted-pond-records.v1';
    final deletedIds = prefs.getStringList(deletedKey) ?? <String>[];
    final ids = <String>{}, sessions = <String>{};
    Map<String, dynamic> activity(String? day) => {
      'pond_id': pond.id,
      'crop_id': pond.active
          ? pond.data['current_crop_id'] ??
                '${pond.id}:${seedDate(pond.stockingDate!)}'
          : null,
      'activity_date': day,
    };
    if (deleting != null) {
      final old = rows.where((row) => row['id'] == deleting.id).firstOrNull;
      if (old == null) return []; // Safe retry after a lost delete response.
      final oldDate =
          (feed
                  ? old['feed_date']
                  : old['treatment_date'] ??
                        old['application_date']?.toString().substring(0, 10))
              as String;
      if (old['pond_id'] != pond.id ||
          (feed && !recordBelongsToCrop(old, pond.data, 'feed_date')) ||
          oldDate != seedDate(deleting.date) ||
          oldDate.compareTo(
                seedDate(pond.recordFirstDate(preparation: !feed)!),
              ) <
              0) {
        throw const FormatException(
          'This entry belongs to another pond cycle.',
        );
      }
      if (deleting.revision == null || old['updated_at'] != deleting.revision) {
        throw const FormatException(
          'This entry changed elsewhere. Reload before deleting it.',
        );
      }
      await _assertDemoActivityAllowed(activity(oldDate));
      ids.add(deleting.id);
      rows.remove(old);
    }
    for (final entry in entries) {
      if (deletedIds.contains(entry.id)) {
        throw const FormatException(
          'This entry was deleted elsewhere. Reload before adding a new entry.',
        );
      }
      if (!ids.add(entry.id) ||
          feed && !sessions.add('${seedDate(entry.date)}:${entry.session}')) {
        throw const FormatException('Duplicate entry. Reload this date.');
      }
      final old = rows.where((row) => row['id'] == entry.id).firstOrNull;
      if (old != null &&
          (old['pond_id'] != pond.id ||
              feed && !recordBelongsToCrop(old, pond.data, 'feed_date'))) {
        throw const FormatException('This entry belongs to another pond.');
      }
      if (feed &&
          rows.any(
            (row) =>
                recordBelongsToCrop(row, pond.data, 'feed_date') &&
                row['feed_date'] == seedDate(entry.date) &&
                row['session_number'] == entry.session &&
                row['id'] != entry.id,
          )) {
        throw const FormatException(
          'Another feeding was added. Reload this date before saving.',
        );
      }
      final item = InventoryRepository._rows(state['products'])
          .where(
            (item) =>
                item['id'] == entry.inventoryProductId &&
                item['farm_id'] == pond.farmId &&
                (feed
                    ? item['category'] == 'Feed'
                    : item['category'] != 'Feed'),
          )
          .firstOrNull;
      if (item == null) {
        throw const FormatException('Select a product from this farm’s Store.');
      }
      final same =
          old != null &&
          old[feed ? 'quantity_kg' : 'quantity'] == entry.quantity &&
          old['inventory_product_id'] == entry.inventoryProductId &&
          old[feed ? 'feed_date' : 'treatment_date'] == seedDate(entry.date);
      if (old != null && old['updated_at'] != entry.expectedRevision && !same) {
        throw const FormatException(
          'This entry changed elsewhere. Reload before editing it.',
        );
      }
      if (!same) {
        if (old != null) {
          await _assertDemoActivityAllowed(
            activity(
              (old[feed ? 'feed_date' : 'treatment_date'] ??
                      old['application_date']?.toString().substring(0, 10))
                  as String?,
            ),
          );
        }
        await _assertDemoActivityAllowed(activity(seedDate(entry.date)));
      }
      if (old == null) rows.add({'id': entry.id, 'pond_id': pond.id});
      final row = old ?? rows.last;
      final previousInventoryId = row['inventory_product_id'];
      if (!feed &&
          pond.supportsPreparation &&
          (!pond.active || entry.date.isBefore(pond.stockingDate!))) {
        row['preparation_id'] = await PondPreparationRepository.ensureDemo(
          prefs,
          pondId: pond.id,
          cropId: pond.active ? pond.data['current_crop_id'] as String? : null,
        );
        row['crop_id'] = pond.active ? pond.data['current_crop_id'] : null;
      }

      row.addAll({
        'inventory_product_id': entry.inventoryProductId,
        'updated_at': now,
        'created_at': row['created_at'] ?? now,
      });
      if (feed) {
        final feedItem = item;
        row.addAll({
          'crop_id': demoCropId(pond.data),
          'feed_date': seedDate(entry.date),
          'session_number': entry.session,
          'session_label': entry.sessionLabel ?? 'Feed ${entry.session}',
          'feed_product_id': feedItem['feed_product_id'],
          'feed_products': {
            'brand': '',
            'product_name': feedItem['name'],
            'stage': 'INVENTORY',
          },
          'quantity_kg': entry.quantity,
          // The grouped FIFO allocation below supplies the Store price/cost.
          'unit_price_snapshot': null,
          'cost_snapshot': null,
        });
      } else {
        final categorySnapshots =
            jsonDecode(
                  prefs.getString(
                        'aqualedger.demo.cycle.application_categories.v1',
                      ) ??
                      '{}',
                )
                as Map;
        final savedCategory = categorySnapshots[entry.id];
        final sameProduct =
            old != null && previousInventoryId == entry.inventoryProductId;
        final category = sameProduct && row.containsKey('category_snapshot')
            ? row['category_snapshot']
            : sameProduct &&
                  savedCategory is Map &&
                  savedCategory['inventory_product_id'] ==
                      entry.inventoryProductId
            ? savedCategory['category']
            : item['category'];
        row.addAll({
          'treatment_date': seedDate(entry.date),
          'application_date': row['application_date'] ?? now,
          'display_name': item['name'],
          'quantity': entry.quantity,
          'unit': item['unit'],
          'product_type': null,
          'category_snapshot': category,
          'amount': null,
        });
      }
    }
    // Feed usage is grouped by product/date. Adopt legacy daily allocations,
    // retaining FIFO receipt costs instead of returning and repurchasing them.
    final affected = {
      for (final entry in entries) seedDate(entry.date),
      if (deleting != null) seedDate(deleting.date),
    };
    if (feed) {
      for (final u in usage.where(
        (u) =>
            u['pond_id'] == pond.id &&
            u['source'] == 'Feed' &&
            (u['crop_id'] == null || u['crop_id'] == demoCropId(pond.data)) &&
            affected.contains(u['activity_date']),
      )) {
        u['crop_id'] ??= demoCropId(pond.data);
        u['key'] =
            'feed:${pond.id}:${u['crop_id']}:${u['activity_date']}:${u['product_id']}';
      }
    }
    final targets = <String, Map<String, dynamic>>{};
    final activeRows = feed
        ? rows
              .where(
                (row) =>
                    recordBelongsToCrop(row, pond.data, 'feed_date') &&
                    affected.contains(row['feed_date']),
              )
              .toList()
        : rows.where((row) => ids.contains(row['id'])).toList();
    for (final row in activeRows.where(
      (row) => row['inventory_product_id'] != null,
    )) {
      final date = row[feed ? 'feed_date' : 'treatment_date'];
      final sourceKey = feed
          ? 'feed:${pond.id}:${demoCropId(pond.data)}:$date:${row['inventory_product_id']}'
          : 'treatment:${row['id']}';
      final target = targets.putIfAbsent(
        sourceKey,
        () => {
          'key': sourceKey,
          'product_id': row['inventory_product_id'],
          'pond_id': pond.id,
          'crop_id':
              row['crop_id'] ??
              (pond.active
                  ? '${pond.id}:${seedDate(pond.stockingDate!)}'
                  : null),
          'preparation_id': row['preparation_id'],
          'activity_date': date,
          'source': feed ? 'Feed' : 'Treatment',
          'quantity': 0.0,
          'allocations': [],
        },
      );
      target['quantity'] =
          (target['quantity'] as num) +
          (row[feed ? 'quantity_kg' : 'quantity'] as num);
    }
    final scoped = usage
        .where(
          (u) =>
              u['pond_id'] == pond.id &&
              (feed
                  ? u['source'] == 'Feed' &&
                        (u['crop_id'] == null ||
                            u['crop_id'] == demoCropId(pond.data)) &&
                        affected.contains(u['activity_date'])
                  : ids.any((id) => u['key'] == 'treatment:$id')),
        )
        .toList();
    // Release reductions before increases, allowing stock to move between entries.
    for (final raw in scoped) {
      final u = raw as Map<String, dynamic>, target = targets[u['key']];
      final qty = target != null && target['product_id'] == u['product_id']
          ? (target['quantity'] as num).toDouble()
          : 0.0;
      if (qty < (u['quantity'] as num)) await _resize(state, u, qty);
      if (qty == 0) usage.remove(u);
    }
    for (final target in targets.values) {
      var u =
          usage.where((u) => u['key'] == target['key']).firstOrNull
              as Map<String, dynamic>?;
      if (u == null) {
        u = {...target, 'quantity': 0.0, 'allocations': []};
        usage.add(u);
      }
      u['activity_date'] = target['activity_date'];
      await _resize(state, u, (target['quantity'] as num).toDouble());
      final group = activeRows
          .where(
            (row) => feed
                ? row['inventory_product_id'] == u!['product_id'] &&
                      row['feed_date'] == u['activity_date']
                : 'treatment:${row['id']}' == u!['key'],
          )
          .toList();
      double cumulative = 0, allocated = 0;
      for (final row in group) {
        cumulative += (row[feed ? 'quantity_kg' : 'quantity'] as num)
            .toDouble();
        final cost = double.parse(
          ((u['cost'] as num) * cumulative / (u['quantity'] as num))
              .toStringAsFixed(2),
        );
        row[feed ? 'cost_snapshot' : 'amount'] = double.parse(
          (cost - allocated).toStringAsFixed(2),
        );
        allocated = cost;
        if (feed) {
          row['unit_price_snapshot'] = double.parse(
            ((u['cost'] as num) / (u['quantity'] as num)).toStringAsFixed(2),
          );
        }
      }
    }
    await _finishDemoActivity(state);
    final originalState = prefs.getString(InventoryRepository.demoKey),
        originalRows = prefs.getStringList(key),
        originalDeleted = prefs.getStringList(deletedKey);
    try {
      if (!await prefs.setString(
            InventoryRepository.demoKey,
            jsonEncode(state),
          ) ||
          !await prefs.setStringList(key, rows.map(jsonEncode).toList()) ||
          (deleting != null &&
              !await prefs.setStringList(
                deletedKey,
                {...deletedIds, deleting.id}.toList(),
              ))) {
        throw const FormatException(
          'Could not save on this device. Try again.',
        );
      }
    } catch (_) {
      if (originalDeleted == null) {
        await prefs.remove(deletedKey);
      } else {
        await prefs.setStringList(deletedKey, originalDeleted);
      }
      if (originalState == null) {
        await prefs.remove(InventoryRepository.demoKey);
      } else {
        await prefs.setString(InventoryRepository.demoKey, originalState);
      }
      if (originalRows == null) {
        await prefs.remove(key);
      } else {
        await prefs.setStringList(key, originalRows);
      }
      rethrow;
    }
    final result = <PondRecordEntry>[];
    for (final date in affected) {
      result.addAll(
        await recordEntries(
          pond,
          feed: feed,
          date: feed ? DateTime.parse(date) : null,
        ),
      );
      if (!feed) break;
    }
    return result.where((entry) => ids.contains(entry.id)).toList();
  }
}
