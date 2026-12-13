import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/daily_record_repository.dart';
import '../data/quick_input_repository.dart';
import 'saved_record_date_picker.dart';

/// Opens the Daily Records calendar with saved days for this pond, record type
/// and cycle. An unmarked day remains available for a new entry.
Future<DateTime?> showDailyRecordDatePicker({
  required BuildContext context,
  required QuickPond pond,
  required DailyRecordKind kind,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  DateTime? currentDate,
}) {
  final container = ProviderScope.containerOf(context);
  return showDialog<DateTime>(
    context: context,
    builder: (context) => UncontrolledProviderScope(
      container: container,
      child: DailyRecordDatePickerDialog(
        pond: pond,
        kind: kind,
        initialDate: initialDate,
        firstDate: firstDate,
        lastDate: lastDate,
        currentDate: currentDate,
      ),
    ),
  );
}

class DailyRecordDatePickerDialog extends ConsumerWidget {
  const DailyRecordDatePickerDialog({
    super.key,
    required this.pond,
    required this.kind,
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    this.currentDate,
  });

  final QuickPond pond;
  final DailyRecordKind kind;
  final DateTime initialDate, firstDate, lastDate;
  final DateTime? currentDate;

  String get recordLabel => switch (kind) {
    DailyRecordKind.feed => 'Feed records',
    DailyRecordKind.treatment => 'Treatment records',
    DailyRecordKind.tray => 'Check tray records',
    DailyRecordKind.sampling => 'Sampling records',
    DailyRecordKind.harvest => 'Harvest records',
    DailyRecordKind.water => 'Water records',
    DailyRecordKind.microbiology => 'Microbiology records',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final datesKey = (pond: pond, kind: kind);
    return SavedRecordDatePickerDialog(
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      currentDate: currentDate,
      dates: ref.watch(dailyRecordDatesProvider(datesKey)),
      recordLabel: recordLabel,
      onRetry: () => ref.invalidate(dailyRecordDatesProvider(datesKey)),
    );
  }
}
