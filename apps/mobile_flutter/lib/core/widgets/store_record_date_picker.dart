import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/store_record_dates_provider.dart';
import 'saved_record_date_picker.dart';

Future<DateTime?> showStoreRecordDatePicker({
  required BuildContext context,
  required String farmId,
  required String category,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  DateTime? currentDate,
}) {
  final container = ProviderScope.containerOf(context);
  // Read fresh history on each opening, including purchases corrected elsewhere.
  container.invalidate(
    storeRecordDatesProvider((farmId: farmId, category: category)),
  );
  return showDialog<DateTime>(
    context: context,
    builder: (context) => UncontrolledProviderScope(
      container: container,
      child: StoreRecordDatePickerDialog(
        farmId: farmId,
        category: category,
        initialDate: initialDate,
        firstDate: firstDate,
        lastDate: lastDate,
        currentDate: currentDate,
      ),
    ),
  );
}

class StoreRecordDatePickerDialog extends ConsumerWidget {
  const StoreRecordDatePickerDialog({
    super.key,
    required this.farmId,
    required this.category,
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    this.currentDate,
  });

  final String farmId, category;
  final DateTime initialDate, firstDate, lastDate;
  final DateTime? currentDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final datesKey = (farmId: farmId, category: category);
    final label = category == 'PL' || category == 'PL Purchase'
        ? 'PL purchases'
        : '${category.toLowerCase()} purchases';
    return SavedRecordDatePickerDialog(
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      currentDate: currentDate,
      dates: ref.watch(storeRecordDatesProvider(datesKey)),
      recordLabel: label,
      onRetry: () => ref.invalidate(storeRecordDatesProvider(datesKey)),
      markerAboveDate: true,
      keyPrefix: 'store-record',
    );
  }
}
