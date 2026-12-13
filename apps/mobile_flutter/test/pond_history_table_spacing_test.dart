import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_tables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PondHistory _history() => PondHistory(
  feedEntries: [
    for (final day in [2, 5])
      PondFeedHistoryEntry(
        date: DateTime(2026, 1, day),
        session: 1,
        quantityKg: 2,
      ),
  ],
  applications: [
    for (final day in [2, 5])
      PondApplicationHistoryEntry(
        date: DateTime(2026, 1, day),
        name: 'Mineral',
        quantity: 1,
        unit: 'kg',
        amount: 100,
      ),
  ],
  counts: [
    for (final day in [2, 5])
      PondCountHistoryEntry(
        date: DateTime(2026, 1, day),
        count: 100,
        sampleWeight: 50,
      ),
  ],
  trayChecks: [
    for (final day in [2, 3])
      PondTrayHistoryEntry(
        feedingAt: DateTime(2026, 1, day, 7),
        checkingAt: DateTime(2026, 1, day, 8),
        readings: const ['EMPTY'],
      ),
  ],
  cropCycles: [
    PondCropHistoryEntry(
      stockingDate: DateTime(2026, 1, 1),
      closedAt: DateTime(2026, 1, 7),
      stockings: const [],
    ),
  ],
);

Future<void> _show(WidgetTester t, Widget child) async {
  t.view.physicalSize = const Size(390, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: child,
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'Pond History feed tables use smaller dates and a larger outer gap',
    (t) async {
      await _show(t, PondFeedWeeklyTables(history: _history()));
      expect(t.widget<Text>(find.text('04 Jan – 07 Jan')).style!.fontSize, 11);
      final previous = find.byKey(
        const ValueKey('feed-history-week-2026-01-04'),
      );
      final next = find.byKey(const ValueKey('feed-history-week-2026-01-01'));
      expect(
        t.getTopLeft(next).dy - t.getBottomLeft(previous).dy,
      greaterThanOrEqualTo(36),
      );
      expect(find.text('2 kg'), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Pond History treatment tables keep their rows with more separation',
    (t) async {
      await _show(t, PondTreatmentWeeklyTables(history: _history()));
      expect(t.widget<Text>(find.text('04 Jan – 07 Jan')).style!.fontSize, 11);
      final previous = find.byKey(
        const ValueKey('treatment-history-table-2026-01-04'),
      );
      final nextHeading = find.text('Week 1');
      expect(
        t.getTopLeft(nextHeading).dy - t.getBottomLeft(previous).dy,
        greaterThanOrEqualTo(32),
      );
      expect(find.text('Mineral'), findsNWidgets(2));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Pond History sampling tables have smaller dates and a larger gap',
    (t) async {
      await _show(t, PondSamplingTable(history: _history()));
      expect(t.widget<Text>(find.text('04 Jan – 07 Jan')).style!.fontSize, 11);
      final previous = find.byKey(
        const ValueKey('sampling-history-table-2026-01-04'),
      );
      expect(
        t.getTopLeft(find.text('Week 1')).dy - t.getBottomLeft(previous).dy,
        greaterThanOrEqualTo(36),
      );
      expect(find.text('100'), findsNWidgets(2));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Pond History tray dates and daily table spacing are adjusted', (
    t,
  ) async {
    await _show(t, PondTrayWeeklyTables(history: _history(), trayCount: 1));
    final nextDate = find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          (widget.textSpan?.toPlainText().startsWith('02 Jan') ?? false),
    );
    expect(t.widget<Text>(nextDate).style!.fontSize, 13);
    final previous = find.byKey(
      const ValueKey('tray-history-table-2026-01-03'),
    );
    expect(
      t.getTopLeft(nextDate).dy - t.getBottomLeft(previous).dy,
        greaterThanOrEqualTo(38),
    );
    expect(find.text('Empty'), findsNWidgets(2));
    expect(t.takeException(), isNull);
  });
}
