import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_tables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PondApplicationHistoryEntry _application(
  DateTime date, {
  String name = 'Mineral mix',
  double? quantity = 2,
  String unit = 'kg',
}) => PondApplicationHistoryEntry(
  date: date,
  name: name,
  quantity: quantity,
  unit: unit,
  amount: null,
);

PondHistory _history({
  required List<PondApplicationHistoryEntry> applications,
  DateTime? origin,
  bool legacy = false,
}) => PondHistory(
  currentCropStartDate: legacy ? null : DateTime(2025, 10, 5),
  currentCultureOriginDate: origin,
  cropCycles: legacy
      ? []
      : [
          PondCropHistoryEntry(
            stockingDate: DateTime(2025, 10, 5),
            closedAt: DateTime(2025, 10, 11),
            stockings: const [],
          ),
        ],
  feedEntries: const [],
  applications: applications,
  counts: const [],
);

Future<void> _show(
  WidgetTester tester,
  PondHistory history, {
  double width = 390,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: AquaTheme.light,
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: PondTreatmentWeeklyTables(history: history),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

List<String> _rowText(WidgetTester tester, TableRow row) => [
  for (final cell in row.children)
    ...tester
        .widgetList<Text>(
          find.descendant(of: find.byWidget(cell), matching: find.byType(Text)),
        )
        .map((text) => text.data ?? text.textSpan!.toPlainText()),
];

void main() {
  testWidgets('treatment DOC retains nursery culture age', (tester) async {
    await _show(
      tester,
      _history(
        origin: DateTime(2025, 9, 21),
        applications: [_application(DateTime(2025, 10, 11))],
      ),
    );
    final table = tester.widget<Table>(find.byType(Table));
    expect(_rowText(tester, table.children.last), [
      '11 Oct',
      'DOC 20',
      'Mineral mix',
      '2 kg',
    ]);
    expect(find.text('05 Oct – 11 Oct'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('legacy treatment does not invent DOC without crop dates', (
    tester,
  ) async {
    await _show(
      tester,
      _history(
        legacy: true,
        applications: [_application(DateTime(2025, 10, 11))],
      ),
    );
    expect(find.text('DOC —'), findsOneWidget);
    expect(find.text('DOC 0'), findsNothing);
  });

  testWidgets('missing quantities, zero and decimal units remain distinct', (
    tester,
  ) async {
    await _show(
      tester,
      _history(
        applications: [
          _application(DateTime(2025, 10, 11), quantity: null),
          _application(DateTime(2025, 10, 10), quantity: 0, unit: 'L'),
          _application(DateTime(2025, 10, 9), quantity: .125, unit: 'kg'),
        ],
      ),
    );
    final table = tester.widget<Table>(find.byType(Table));
    expect(table.children.skip(1).map((row) => _rowText(tester, row).last), [
      '—',
      '0 L',
      '0.125 kg',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DOC restarts for each crop in older treatment history', (
    tester,
  ) async {
    final history = PondHistory(
      cropCycles: [
        for (final month in [1, 2])
          PondCropHistoryEntry(
            stockingDate: DateTime(2025, month, 1),
            closedAt: DateTime(2025, month, 3),
            stockings: const [],
          ),
      ],
      feedEntries: const [],
      applications: [
        for (final month in [1, 2]) _application(DateTime(2025, month, 2)),
      ],
      counts: const [],
    );
    await _show(tester, history);
    expect(find.text('DOC 1'), findsNWidgets(2));
    expect(find.text('DOC 32'), findsNothing);
  });

  for (final (width, scale) in [
    (390.0, 1.0),
    (320.0, 1.0),
    (360.0, 1.5),
    (320.0, 1.5),
  ]) {
    testWidgets('treatment fits ${width}px at ${scale}x text with long names', (
      tester,
    ) async {
      final name = 'Water and soil probiotic blend with a long product name';
      await _show(
        tester,
        _history(
          applications: [
            _application(
              DateTime(2025, 10, 11),
              name: name,
              quantity: 1250.125,
              unit: 'g',
            ),
          ],
        ),
        width: width,
        scale: scale,
      );
      final table = find.byType(Table);
      expect(tester.widget<Table>(table).children.first.children, hasLength(3));
      expect(tester.getRect(table).left, greaterThanOrEqualTo(14));
      expect(tester.getRect(table).right, lessThanOrEqualTo(width - 14));
      expect(tester.widget<Text>(find.text(name)).maxLines, isNull);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
