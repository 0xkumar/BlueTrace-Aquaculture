import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'inventory_repository.dart';
import 'store_pl_repository.dart';

typedef StoreRecordDatesKey = ({String farmId, String category});

/// Saved purchase days for the selected farm and Store category. History keeps
/// fully consumed purchases, and its date getters normalize farm-local days.
final storeRecordDatesProvider = FutureProvider.autoDispose
    .family<List<DateTime>, StoreRecordDatesKey>((ref, key) async {
      final Iterable<DateTime?> dates;
      if (key.category == 'PL' || key.category == 'PL Purchase') {
        final history = await ref
            .watch(storePlRepositoryProvider)
            .editHistory(key.farmId);
        dates = history
            .where(
              (row) =>
                  row.isPl && !row.isRemoval && row.data['crop_linked'] != true,
            )
            .map((row) => row.recordDate);
      } else {
        final history = await ref.watch(
          storeStockHistoryProvider(key.farmId).future,
        );
        dates = history
            .where((row) => row.category == key.category)
            .map((row) => row.purchaseDate);
      }
      return dates.nonNulls
          .map((day) => DateTime(day.year, day.month, day.day))
          .toSet()
          .toList()
        ..sort();
    }, retry: (_, _) => null);
