import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_tables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PondHistory _history({
  List<PondCountHistoryEntry> samples = const [],
  List<PondWaterHistoryEntry> reports = const [],
  DateTime? origin,
  bool legacy = false,
}) => PondHistory(
  feedEntries: const [],
  applications: const [],
  counts: samples,
  waterReports: reports,
  currentCropStartDate: legacy ? null : DateTime(2025, 7, 5),
  currentCultureOriginDate: origin,
  cropCycles: legacy
      ? []
      : [
          PondCropHistoryEntry(
            stockingDate: DateTime(2025, 7, 5),
            closedAt: DateTime(2025, 10, 18),
            stockings: const [],
          ),
        ],
);
List<PondCountHistoryEntry> _samples() => [
  PondCountHistoryEntry(
    date: DateTime(2025, 10, 6),
    count: 50,
    sampleWeight: 100,
    sampleQuantity: 5,
  ),
  PondCountHistoryEntry(
    date: DateTime(2025, 10, 18),
    count: 30,
    sampleWeight: 100,
    sampleQuantity: 3,
    notes: 'Before harvest',
  ),
  PondCountHistoryEntry(
    date: DateTime(2025, 10, 14),
    count: 35,
    sampleWeight: 200,
    sampleQuantity: 7,
  ),
];
List<PondWaterHistoryEntry> _reports() => [
  PondWaterHistoryEntry(
    date: DateTime(2025, 10, 18),
    daysOfCulture: 105,
    measurements: const {
      'ph_morning': 7.8,
      'dissolved_oxygen': 5.2,
      'total_alkalinity': 140,
      'un_ionised_ammonia': 0,
      'potassium': 0,
    },
    ammoniaBasis: 'nitrogen',
    shrimpDistress: false,
    notes: 'Morning sample',
  ),
  PondWaterHistoryEntry(
    date: DateTime(2025, 10, 18),
    daysOfCulture: 105,
    measurements: const {'ph_morning': 8.1, 'total_alkalinity': 135},
    nitriteBasis: 'compound',
    notes: 'Second report',
  ),
  PondWaterHistoryEntry(
    date: DateTime(2025, 10, 14),
    measurements: const {
      'ph_morning': 7.7,
      'dissolved_oxygen': 5,
      'total_alkalinity': 130,
    },
    notes: '',
  ),
];
Future<void> _show(
  WidgetTester tester,
  Widget child, {
  double width = 390,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 1000);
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
          child: Padding(padding: const EdgeInsets.all(14), child: child),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

List<String> _row(WidgetTester tester, TableRow row) => [
  for (final cell in row.children)
    ...tester
        .widgetList<Text>(
          find.descendant(
            of: find.byWidget(cell).first,
            matching: find.byType(Text),
          ),
        )
        .map((text) => text.data ?? text.textSpan!.toPlainText()),
];
Finder _key(String value) => find.byKey(ValueKey(value));

void main() {
  testWidgets(
    'sampling has only date/DOC, count and average weight in weekly tables',
    (tester) async {
      final history = _history(samples: _samples());
      await _show(tester, PondSamplingTable(history: history));
      final table = tester.widget<Table>(
        _key('sampling-history-table-2025-10-12'),
      );
      expect(_row(tester, table.children.first), [
        'Date / DOC',
        'Count\n(shrimp/kg)',
        'Avg. weight\n(g)',
      ]);
      expect(_row(tester, table.children[1]), [
        '18 Oct',
        'DOC 105',
        '30',
        '33.33',
      ]);
      expect(_row(tester, table.children[2]), [
        '14 Oct',
        'DOC 101',
        '35',
        '28.57',
      ]);
      expect(find.textContaining('Sample weight'), findsNothing);
      expect(find.text('100'), findsNothing);
      expect(history.counts.first.sampleWeight, 100);
      await tester.ensureVisible(find.text('Sample notes'));
      await tester.tap(find.text('Sample notes'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Before harvest'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'sampling DOC uses nursery origin, and legacy DOC remains unknown',
    (tester) async {
      await _show(
        tester,
        PondSamplingTable(
          history: _history(samples: _samples(), origin: DateTime(2025, 6, 21)),
        ),
      );
      expect(find.text('DOC 119'), findsOneWidget);
      await _show(
        tester,
        PondSamplingTable(
          history: _history(samples: [_samples().first], legacy: true),
        ),
      );
      expect(find.text('DOC —'), findsOneWidget);
      expect(find.text('DOC 0'), findsNothing);
    },
  );
  testWidgets(
    'water puts date and DOC above readings and retains duplicate dates',
    (tester) async {
      await _show(
        tester,
        PondWaterMatrix(history: _history(reports: _reports())),
      );
      expect(find.text('18 Oct 25\nDOC 105'), findsOneWidget);
      expect(find.text('18 Oct 25 (2)\nDOC 105'), findsOneWidget);
      expect(find.text('14 Oct 25\nDOC 101'), findsOneWidget);
      expect(find.text('Morning pH'), findsOneWidget);
      expect(find.text('7.8'), findsOneWidget);
      expect(find.text('8.1'), findsOneWidget);
      expect(
        tester.getRect(_key('water-history-reading-0-ph_morning')).top,
        greaterThan(tester.getRect(_key('water-history-report-0')).top),
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'water preserves units, zero versus missing and notes without basis or condition rows',
    (tester) async {
      await _show(
        tester,
        PondWaterMatrix(history: _history(reports: _reports())),
      );
      expect(find.textContaining('mg/L as CaCO₃'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('water-history-reading-0-un_ionised_ammonia'),
          matching: find.text('0'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('water-history-reading-1-un_ionised_ammonia'),
          matching: find.text('-'),
        ),
        findsOneWidget,
      );
      expect(find.text('Normal'), findsNothing);
      expect(find.text('nitrogen'), findsNothing);
      expect(find.text('compound'), findsNothing);
      for (final key in [
        'shrimp_condition',
        'ammonia_basis',
        'nitrite_basis',
      ]) {
        expect(_key('water-history-parameter-$key'), findsNothing);
      }
      expect(_key('water-history-parameter-sodium'), findsNothing);
      expect(
        find.descendant(
          of: _key('water-history-reading-0-potassium'),
          matching: find.text('0'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('water-history-reading-1-potassium'),
          matching: find.text('-'),
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Report notes'));
      await tester.tap(find.text('Report notes'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Morning sample'), findsOneWidget);
      expect(find.textContaining('Second report'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('water retains saved DOC and uses culture age only when absent', (
    tester,
  ) async {
    await _show(
      tester,
      PondWaterMatrix(
        history: _history(reports: _reports(), origin: DateTime(2025, 6, 21)),
      ),
    );
    expect(find.text('18 Oct 25\nDOC 105'), findsOneWidget);
    expect(find.text('14 Oct 25\nDOC 115'), findsOneWidget);
  });
  for (final (width, scale) in [(390.0, 1.0), (360.0, 1.0), (320.0, 1.5)]) {
    testWidgets(
      'sampling and water remain readable at ${width}px and ${scale}x text',
      (tester) async {
        await _show(
          tester,
          Column(
            children: [
              PondSamplingTable(history: _history(samples: _samples())),
              PondWaterMatrix(history: _history(reports: _reports())),
            ],
          ),
          width: width,
          scale: scale,
        );
        final parameter = _key('water-history-parameter-total_alkalinity');
        final labelRect = tester.getRect(parameter);
        for (var report = 0; report < 3; report++) {
          final readingRect = tester.getRect(
            _key('water-history-reading-$report-total_alkalinity'),
          );
          expect(readingRect.top, closeTo(labelRect.top, .01));
          expect(readingRect.bottom, closeTo(labelRect.bottom, .01));
        }
        await tester.ensureVisible(
          find.byKey(const PageStorageKey('water-history-dates')),
        );
        await tester.drag(
          find.byKey(const PageStorageKey('water-history-dates')),
          const Offset(-800, 0),
        );
        await tester.pumpAndSettle();
        expect(tester.getRect(parameter).left, closeTo(labelRect.left, .01));
        expect(
          tester.getRect(_key('water-history-report-2')).right,
          lessThanOrEqualTo(width - 14),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('empty sampling and water keep their no-records states', (
    tester,
  ) async {
    await _show(
      tester,
      Column(
        children: [
          PondSamplingTable(history: _history()),
          PondWaterMatrix(history: _history()),
        ],
      ),
    );
    expect(find.text('No shrimp count records yet.'), findsOneWidget);
    expect(find.text('No pond water reports yet.'), findsOneWidget);
  });
}
