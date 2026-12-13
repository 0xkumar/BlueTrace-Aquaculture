part of 'store_pl_repository.dart';

extension StorePlActivityDemo on StorePlRepository {
  Future<List<Map<String, dynamic>>> demoStoreActivityRows(
    String farm,
  ) => _serialized(() async {
    await _checkAccess(farm, removing: false, reading: true);
    final prefs = await SharedPreferences.getInstance();
    final deleted =
        jsonDecode(prefs.getString('$_key:purchase-deletions') ?? '[]') as List;
    final rows = [
      ...await _records(),
      for (final d in deleted)
        Map<String, dynamic>.from(d['previous_value'] as Map),
    ];
    final events = <Map<String, dynamic>>[];
    for (final row in rows) {
      final payload = row['payload'] as Map?;
      if (payload?['p_farm'] != farm ||
          row['cycle_id'] != null ||
          row['edit_crop_id'] != null ||
          row['crop_id'] != null) {
        continue;
      }
      final at = DateTime.tryParse(row['created_at']?.toString() ?? '');
      if (at != null) {
        events.add(
          demoStoreActivity(
            key: 'store_pl_records:${row['id']}',
            farm: farm,
            type: payload?['p_removing'] == true
                ? 'stock_removed'
                : 'purchase_added',
            actor:
                row['actor_name_snapshot']?.toString() ?? 'Name not recorded',
            at: at,
            after:
                activityValue(row['initial_activity_value']) ??
                ((row['revision'] as num? ?? 0) == 0
                    ? demoActivitySnapshot(row)
                    : null),
          ),
        );
      }
      for (final e in row['activity_events'] as List? ?? []) {
        events.add(Map<String, dynamic>.from(e as Map));
      }
    }
    for (final d in deleted) {
      final e = d['activity_event'];
      if (e is Map && e['farm_id'] == farm) {
        events.add(Map<String, dynamic>.from(e));
      }
    }
    return events;
  });
}
