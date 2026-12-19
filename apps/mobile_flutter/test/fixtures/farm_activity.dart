import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_activity_repository.dart';
import 'package:aqualedger_mobile/core/data/store_activity_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_activity.dart';
import 'package:aqualedger_mobile/core/domain/store_activity.dart';

PondActivity farmPond(
  String key,
  int minute, {
  String category = 'Feed',
  String type = 'Add',
  String pond = 'Pond 1',
  num quantity = 15,
}) {
  final at = DateTime.utc(2026, 12, 18, 0, minute);
  final local = at.add(const Duration(hours: 5, minutes: 30));
  final value = {
    'category': category,
    'product': category == 'Feed' ? 'CP Grower Feed' : category,
    'quantity': quantity,
    'unit': 'kg',
    'record_date': '2026-12-17',
    if (category == 'Feed') 'session_label': 'Feed 4',
  };
  return PondActivity.fromJson({
    'event_key': key,
    'activity_type': type,
    'category': category,
    'pond_name': pond,
    'actor_name': 'Ravi Kumar',
    'occurred_at': at.toIso8601String(),
    'activity_date': '2026-12-18',
    'activity_time':
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}',
    'before_value': type == 'Add'
        ? null
        : {...value, if (type == 'Edit') 'quantity': 12},
    'after_value': type == 'Delete' ? null : value,
  });
}

StoreActivity farmStore(
  String key,
  int minute, {
  String category = 'Feed',
  String type = 'purchase_added',
}) {
  final value = {
    'name': category == 'Feed' ? 'CP Grower Feed' : '$category product',
    'category': category,
    'quantity': 500,
    'unit': 'kg',
    'record_date': '2026-12-17',
    'total_cost': 42500,
  };
  return StoreActivity.fromJson(
    demoStoreActivity(
      key: key,
      farm: 'farm',
      type: type,
      actor: 'Suresh',
      at: DateTime.utc(2026, 12, 18, 0, minute),
      before: type == 'purchase_added' ? null : value,
      after: type == 'purchase_deleted' ? null : value,
    ),
  );
}

bool _older(DateTime at, String key, DateTime before, String beforeKey) =>
    at.isBefore(before) || (at == before && key.compareTo(beforeKey) < 0);

class FarmPonds extends PondActivityRepository {
  FarmPonds(this.rows, {this.fail = false}) : super(demo: true);
  final List<PondActivity> rows;
  bool fail;
  final farms = <String>[];
  final cursors = <PondActivity?>[];

  @override
  Future<PondActivityPage> load(
    String farm, {
    PondActivity? before,
    int pageSize = 60,
  }) async {
    farms.add(farm);
    cursors.add(before);
    if (fail) throw StateError('Pond access denied');
    final sorted =
        rows
            .where(
              (r) =>
                  before == null ||
                  _older(r.occurredAt, r.key, before.occurredAt, before.key),
            )
            .toList()
          ..sort((a, b) {
            final time = b.occurredAt.compareTo(a.occurredAt);
            return time != 0 ? time : b.key.compareTo(a.key);
          });
    return PondActivityPage(
      sorted.take(pageSize).toList(),
      hasMore: sorted.length > pageSize,
    );
  }
}

class FarmStore extends StoreActivityRepository {
  FarmStore(this.rows, {this.fail = false})
    : super(
        demo: true,
        inventory: InventoryRepository(demo: true),
        pl: StorePlRepository(demo: true),
      );
  final List<StoreActivity> rows;
  bool fail;
  final farms = <String>[];
  final cursors = <StoreActivity?>[];

  @override
  Future<StoreActivityPage> load(
    String farm, {
    StoreActivity? before,
    int pageSize = 60,
  }) async {
    farms.add(farm);
    cursors.add(before);
    if (fail) throw StateError('Store access denied');
    final sorted =
        rows
            .where(
              (r) =>
                  before == null ||
                  _older(r.occurredAt, r.key, before.occurredAt, before.key),
            )
            .toList()
          ..sort((a, b) {
            final time = b.occurredAt.compareTo(a.occurredAt);
            return time != 0 ? time : b.key.compareTo(a.key);
          });
    return StoreActivityPage(
      sorted.take(pageSize).toList(),
      hasMore: sorted.length > pageSize,
    );
  }
}
