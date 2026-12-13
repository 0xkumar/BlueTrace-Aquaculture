import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../domain/store_activity.dart';
import 'inventory_repository.dart';
import 'store_pl_repository.dart';

final storeActivityRepositoryProvider = Provider(
  (ref) => StoreActivityRepository(
    inventory: ref.watch(inventoryRepositoryProvider),
    pl: ref.watch(storePlRepositoryProvider),
  ),
);

class StoreActivityRepository {
  StoreActivityRepository({
    bool? demo,
    this.client,
    required this.inventory,
    required this.pl,
  }) : demo = demo ?? AppConfig.demoMode;

  final bool demo;
  final SupabaseClient? client;
  final InventoryRepository inventory;
  final StorePlRepository pl;

  Future<StoreActivityPage> load(
    String farm, {
    StoreActivity? before,
    int pageSize = 60,
  }) async {
    final size = pageSize.clamp(1, 100);
    List<StoreActivity> rows;
    if (demo) {
      // Release each ledger's lock before reading the other ledger.
      final inventoryRows = await inventory.demoStoreActivityRows(farm);
      final plRows = await pl.demoStoreActivityRows(farm);
      final canSeePrices = (await inventory.storeAccess(farm)).canRemove;
      if (!canSeePrices) {
        for (final row in [...inventoryRows, ...plRows]) {
          for (final key in ['before_value', 'after_value']) {
            final value = row[key];
            if (value is Map) {
              value.remove('total_cost');
              value.remove('each_price');
              value.remove('transport_cost');
            }
          }
        }
      }
      rows =
          {
                for (final row in [...inventoryRows, ...plRows])
                  row['event_key'] as String: StoreActivity.fromJson(row),
              }.values
              .where(
                (row) =>
                    before == null ||
                    row.occurredAt.isBefore(before.occurredAt) ||
                    (row.occurredAt == before.occurredAt &&
                        row.key.compareTo(before.key) < 0),
              )
              .toList();
      rows.sort((a, b) {
        final time = b.occurredAt.compareTo(a.occurredAt);
        return time == 0 ? b.key.compareTo(a.key) : time;
      });
    } else {
      final result = await (client ?? Supabase.instance.client).rpc(
        'get_store_activity',
        params: {
          'p_farm': farm,
          'p_before_at': before?.occurredAt.toIso8601String(),
          'p_before_key': before?.key,
          'p_limit': size + 1,
        },
      );
      rows = (result as List)
          .map(
            (r) => StoreActivity.fromJson(Map<String, dynamic>.from(r as Map)),
          )
          .toList();
    }
    return StoreActivityPage(
      rows.take(size).toList(),
      hasMore: rows.length > size,
    );
  }
}
