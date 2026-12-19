import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/farm_activity.dart';
import '../domain/pond_activity.dart';
import '../domain/store_activity.dart';
import 'pond_activity_repository.dart';
import 'session_provider.dart';
import 'store_activity_repository.dart';

final farmActivityRepositoryProvider = Provider((ref) {
  ref.watch(authUserIdProvider);
  return FarmActivityRepository(
    ponds: ref.watch(pondActivityRepositoryProvider),
    store: ref.watch(storeActivityRepositoryProvider),
  );
});

class FarmActivityCursor {
  FarmActivityCursor({
    required this.farmId,
    required this.filterKey,
    this.pondBefore,
    this.storeBefore,
    this.pondHasMore = true,
    this.storeHasMore = true,
    List<PondActivity> pondPending = const [],
    List<StoreActivity> storePending = const [],
  }) : pondPending = List.unmodifiable(pondPending),
       storePending = List.unmodifiable(storePending);

  final String farmId, filterKey;
  final PondActivity? pondBefore;
  final StoreActivity? storeBefore;
  final bool pondHasMore, storeHasMore;
  final List<PondActivity> pondPending;
  final List<StoreActivity> storePending;
}

class FarmActivityPage {
  FarmActivityPage(List<FarmActivity> items, {required this.next})
    : items = List.unmodifiable(items);

  final List<FarmActivity> items;
  final FarmActivityCursor? next;
  bool get hasMore => next != null;
}

// A keyset merge of the two existing authorized feeds. Unconsumed rows remain
// in the cursor, so an uneven source cannot push newer rows onto a later page.
class FarmActivityRepository {
  FarmActivityRepository({
    required this.ponds,
    required this.store,
    this.batchSize = 60,
    this.maxScanPerLoad = 600,
  });

  final PondActivityRepository ponds;
  final StoreActivityRepository store;
  final int batchSize, maxScanPerLoad;

  Future<FarmActivityPage> load(
    String farm, {
    FarmActivityFilter filter = const FarmActivityFilter(),
    FarmActivityCursor? before,
    int pageSize = 40,
  }) async {
    if (before != null &&
        (before.farmId != farm || before.filterKey != filter.key)) {
      throw ArgumentError('Activity cursor belongs to another farm or filter.');
    }
    final size = pageSize.clamp(1, 100);
    final batch = batchSize.clamp(1, 100);
    final scanLimit = maxScanPerLoad.clamp(1, 10000);
    var pondBefore = before?.pondBefore;
    var storeBefore = before?.storeBefore;
    var pondMore =
        filter.source != FarmActivitySource.store &&
        (before?.pondHasMore ?? true);
    var storeMore =
        filter.source != FarmActivitySource.ponds &&
        (before?.storeHasMore ?? true);
    final pondRows = [...?before?.pondPending];
    final storeRows = [...?before?.storePending];
    final result = <FarmActivity>[];
    var scanned = 0;

    Future<void> fillPonds() async {
      if (pondRows.isNotEmpty || !pondMore) return;
      final page = await ponds.load(farm, before: pondBefore, pageSize: batch);
      if (page.items.isEmpty && page.hasMore) {
        throw const FormatException('Pond activity could not advance. Retry.');
      }
      pondRows.addAll(page.items);
      pondMore = page.hasMore;
    }

    Future<void> fillStore() async {
      if (storeRows.isNotEmpty || !storeMore) return;
      final page = await store.load(farm, before: storeBefore, pageSize: batch);
      if (page.items.isEmpty && page.hasMore) {
        throw const FormatException('Store activity could not advance. Retry.');
      }
      storeRows.addAll(page.items);
      storeMore = page.hasMore;
    }

    while (result.length < size && scanned < scanLimit) {
      await Future.wait([fillPonds(), fillStore()]);
      if (pondRows.isEmpty && storeRows.isEmpty) break;
      final takePond =
          storeRows.isEmpty ||
          (pondRows.isNotEmpty &&
              compareFarmActivity(
                    FarmActivity.pond(pondRows.first),
                    FarmActivity.store(storeRows.first),
                  ) <=
                  0);
      final FarmActivity activity;
      if (takePond) {
        pondBefore = pondRows.removeAt(0);
        activity = FarmActivity.pond(pondBefore);
      } else {
        storeBefore = storeRows.removeAt(0);
        activity = FarmActivity.store(storeBefore);
      }
      scanned++;
      if (filter.accepts(activity)) result.add(activity);
    }
    final more =
        pondRows.isNotEmpty || storeRows.isNotEmpty || pondMore || storeMore;
    return FarmActivityPage(
      result,
      next: more
          ? FarmActivityCursor(
              farmId: farm,
              filterKey: filter.key,
              pondBefore: pondBefore,
              storeBefore: storeBefore,
              pondHasMore: pondMore,
              storeHasMore: storeMore,
              pondPending: pondRows,
              storePending: storeRows,
            )
          : null,
    );
  }
}
