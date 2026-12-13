part of 'inventory_repository.dart';

extension StoreActivityDemo on InventoryRepository {
  Future<void> _finishDemoActivity(Map<String, dynamic> state) async {
    final restores = state.remove('_store_restores') as List? ?? [];
    if (restores.isEmpty) return;
    final actor = await _demoActor();
    final events =
        state.putIfAbsent('activity_events', () => <dynamic>[]) as List;
    for (final restore in restores) {
      events.add(
        demoStoreActivity(
          key: restore['key'] as String,
          farm: restore['farm'] as String,
          type: 'product_restored',
          actor: actor.name,
          at: DateTime.parse(restore['at'] as String),
          before: activityValue(restore['before']),
          after: activityValue(restore['after']),
        ),
      );
    }
  }

  Future<void> _activity(
    Map<String, dynamic> state,
    String farm,
    String type, {
    String? key,
    Map<String, dynamic>? before,
    Map<String, dynamic>? after,
  }) async {
    final events =
        state.putIfAbsent('activity_events', () => <dynamic>[]) as List;
    final eventKey = key ?? 'product:${const Uuid().v4()}';
    if (events.any((e) => e['event_key'] == eventKey)) return;
    events.add(
      demoStoreActivity(
        key: eventKey,
        farm: farm,
        type: type,
        actor: (await _demoActor()).name,
        before: before,
        after: after,
      ),
    );
  }

  Future<List<Map<String, dynamic>>> demoStoreActivityRows(
    String farm,
  ) => _serialized(() async {
    await assertDemoFarmActive(farm);
    await storeAccess(farm);
    final state = await _state();
    final events = <String, Map<String, dynamic>>{};
    final products = {for (final p in state['products'] as List) p['id']: p};
    void recover(Map row, String source, String type, String timeKey) {
      final at = DateTime.tryParse(row[timeKey]?.toString() ?? '');
      if (at == null || products[row['product_id']]?['farm_id'] != farm) return;
      final event = demoStoreActivity(
        key: '$source:${row['id']}',
        farm: farm,
        type: type,
        at: at,
        actor: row['actor_name_snapshot']?.toString() ?? 'Name not recorded',
        after: (row['revision'] as num? ?? 0) == 0
            ? demoActivitySnapshot(row, product: products[row['product_id']])
            : null,
      );
      events[event['event_key'] as String] = event;
    }

    for (final r in state['receipts'] as List) {
      recover(r as Map, 'inventory_receipts', 'purchase_added', 'received_at');
    }
    for (final r in state['removals'] as List? ?? []) {
      recover(r as Map, 'inventory_removals', 'stock_removed', 'created_at');
    }
    for (final r in state['purchase_deletions'] as List? ?? []) {
      recover(
        r['previous_value'] as Map,
        'inventory_receipts',
        'purchase_added',
        'received_at',
      );
    }
    for (final r in state['lifecycle_requests'] as List? ?? []) {
      if (r['previous'] is Map) {
        final previous = r['previous'] as Map;
        if (previous['created_at'] != null) {
          recover(
            previous,
            'inventory_removals',
            'stock_removed',
            'created_at',
          );
        }
      }
    }
    for (final r in state['activity_events'] as List? ?? []) {
      if (r['farm_id'] == farm) {
        events[r['event_key'] as String] = {
          ...?events[r['event_key']],
          ...Map<String, dynamic>.from(r as Map),
        };
      }
    }
    return events.values.toList();
  });
}
