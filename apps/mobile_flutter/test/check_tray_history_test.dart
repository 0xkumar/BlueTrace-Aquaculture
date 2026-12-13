import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_tables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PondHistory _history({
  int closeDay = 18,
  bool latestEmpty = false,
  DateTime? origin,
  List<PondTrayHistoryEntry>? checks,
}) => PondHistory(
  currentCropStartDate: DateTime(2025, 10, 5),
  currentCultureOriginDate: origin,
  cropCycles: [
    PondCropHistoryEntry(
      stockingDate: DateTime(2025, 10, 5),
      closedAt: DateTime(2025, 10, closeDay),
      stockings: const [],
    ),
  ],
  feedEntries: const [],
  applications: const [],
  counts: const [],
  trayChecks:
      checks ??
      [
        if (!latestEmpty) ...[
          for (final (feed, minutes, readings) in [
            (2, 75, ['FEW', 'FEW', 'FEW', 'EMPTY']),
            (3, 90, ['EMPTY', 'FEW', 'EMPTY', 'LOT']),
            (2, 90, ['EMPTY', 'EMPTY', 'FEW', 'EMPTY']),
          ])
            PondTrayHistoryEntry(
              feedingDate: DateTime(2025, 10, 18),
              feedNumber: feed,
              checkAfterMinutes: minutes,
              readings: readings,
            ),
          PondTrayHistoryEntry(
            feedingDate: DateTime(2025, 10, 17),
            feedNumber: 4,
            checkAfterMinutes: 120,
            readings: const ['EMPTY', 'EMPTY', 'EMPTY', 'FEW'],
          ),
        ],
        PondTrayHistoryEntry(
          feedingDate: DateTime(2025, 10, 11),
          feedNumber: 1,
          checkAfterMinutes: 60,
          readings: const ['FEW', 'EMPTY', 'EMPTY', 'EMPTY'],
        ),
      ],
);

Widget _host(
  PondHistory history, {
  String? id = 'pond-a:crop',
  PageStorageBucket? bucket,
  int trays = 4,
  bool visible = true,
}) => MaterialApp(
  theme: AquaTheme.light,
  home: Scaffold(
    body: PageStorage(
      bucket: bucket ?? PageStorageBucket(),
      child: SingleChildScrollView(
        key: const PageStorageKey('tray-test-scroll'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: visible
              ? PondTrayWeeklyTables(
                  history: history,
                  trayCount: trays,
                  viewStorageId: id,
                )
              : const SizedBox(),
        ),
      ),
    ),
  ),
);

Future<void> _show(
  WidgetTester tester,
  PondHistory history, {
  double width = 390,
  double scale = 1,
  int trays = 4,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(_host(history, trays: trays));
  await tester.pumpAndSettle();
}

Future<void> _week(WidgetTester tester, String start) async {
  await tester.tap(find.byKey(const ValueKey('tray-history-week-filter')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('tray-history-week-option-$start')));
  await tester.pumpAndSettle();
}

Finder _table(String date) => find.byKey(ValueKey('tray-history-table-$date'));
List<String> _row(WidgetTester tester, TableRow row) => [
  for (final cell in row.children)
    ...tester
        .widgetList<Text>(
          find.descendant(of: find.byWidget(cell), matching: find.byType(Text)),
        )
        .map((text) => text.data ?? text.textSpan!.toPlainText()),
];

void main() {
  testWidgets('All is the default and selecting a week filters records', (
    tester,
  ) async {
    await _show(tester, _history());
    expect(_table('2025-10-11'), findsOneWidget);
    expect(find.text('All'), findsOneWidget);
    final table = tester.widget<Table>(_table('2025-10-18'));
    expect(table.children, hasLength(4));
    expect(_row(tester, table.children[1]), [
      'Feed 3',
      'After 1 hr 30 min',
      'Empty',
      'Few',
      'Empty',
      'A lot',
    ]);
    expect(_row(tester, table.children[2]).take(2), [
      'Feed 2',
      'After 1 hr 30 min',
    ]);
    expect(_row(tester, table.children[3]).take(2), [
      'Feed 2',
      'After 1 hr 15 min',
    ]);
    expect(find.textContaining('DOC 13'), findsOneWidget);
    expect(find.text('3 checks'), findsOneWidget);
    expect(
      (table.children.first.decoration as BoxDecoration).color,
      AquaColors.brandSoft,
    );
    expect(
      table.children.skip(1).every((row) => row.decoration == null),
      isTrue,
    );
    await _week(tester, '2025-10-05');
    expect(_table('2025-10-11'), findsOneWidget);
    expect(_table('2025-10-18'), findsNothing);
    expect(find.text('After 1 hr'), findsOneWidget);
    await _week(tester, '2025-10-12');
    expect(_table('2025-10-18'), findsOneWidget);
    expect(_table('2025-10-11'), findsNothing);
    await _week(tester, 'all');
    expect(_table('2025-10-11'), findsOneWidget);
    expect(_table('2025-10-18'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty weeks remain selectable instead of showing another week', (
    tester,
  ) async {
    await _show(tester, _history(latestEmpty: true));
    expect(_table('2025-10-11'), findsOneWidget);
    await _week(tester, '2025-10-12');
    expect(
      find.text('No check tray observations for this week.'),
      findsOneWidget,
    );
    expect(find.byType(Table), findsNothing);
    await _week(tester, '2025-10-05');
    expect(_table('2025-10-11'), findsOneWidget);
  });

  testWidgets(
    'week selection survives refresh and remount and stays separate by pond/cycle',
    (tester) async {
      final bucket = PageStorageBucket();
      await tester.pumpWidget(_host(_history(), bucket: bucket));
      await tester.pumpAndSettle();
      await _week(tester, '2025-10-05');
      await tester.pumpWidget(_host(_history(closeDay: 25), bucket: bucket));
      await tester.pumpAndSettle();
      expect(_table('2025-10-11'), findsOneWidget);
      await tester.pumpWidget(
        _host(_history(), bucket: bucket, visible: false),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        _host(_history(), bucket: bucket, id: 'pond-b:crop'),
      );
      await tester.pumpAndSettle();
      expect(_table('2025-10-18'), findsOneWidget);
      expect(_table('2025-10-11'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      await tester.pumpWidget(_host(_history(), bucket: bucket));
      await tester.pumpAndSettle();
      expect(_table('2025-10-11'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('nursery origin determines tray DOC', (tester) async {
    await _show(tester, _history(origin: DateTime(2025, 9, 21)));
    expect(find.textContaining('DOC 27'), findsOneWidget);
    expect(find.textContaining('DOC 13'), findsNothing);
  });

  testWidgets('missing tray results and unknown timing are explicit', (
    tester,
  ) async {
    await _show(
      tester,
      _history(
        checks: [
          PondTrayHistoryEntry(
            feedingDate: DateTime(2025, 10, 18),
            readings: const ['EMPTY'],
          ),
        ],
      ),
    );
    final table = tester.widget<Table>(_table('2025-10-18'));
    expect(_row(tester, table.children.last), [
      'Feed —',
      'Time not recorded',
      'Empty',
      '—',
      '—',
      '—',
    ]);
  });

  testWidgets(
    'recorded trays beyond configured count remain accessible by swipe',
    (tester) async {
      await _show(
        tester,
        _history(
          checks: [
            PondTrayHistoryEntry(
              feedingDate: DateTime(2025, 10, 18),
              feedNumber: 2,
              checkAfterMinutes: 135,
              readings: const ['EMPTY', 'FEW', 'LOT', 'FEW', 'EMPTY', 'LOT'],
            ),
          ],
        ),
        trays: 2,
        width: 360,
      );
      final table = tester.widget<Table>(_table('2025-10-18'));
      expect(table.children.first.children, hasLength(7));
      expect(find.text('Swipe to see all trays'), findsOneWidget);
      await tester.drag(
        find.byKey(const PageStorageKey('tray-history-scroll-2025-10-18')),
        const Offset(-400, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Tray 6')).right, lessThanOrEqualTo(346));
      expect(tester.takeException(), isNull);
    },
  );

  for (final (width, scale) in [(390.0, 1.0), (360.0, 1.0), (320.0, 1.5)]) {
    testWidgets(
      'tray week selector and tables fit ${width}px at ${scale}x text',
      (tester) async {
        await _show(tester, _history(), width: width, scale: scale);
        await _week(tester, '2025-10-05');
        expect(_table('2025-10-11'), findsOneWidget);
        expect(
          tester
              .getRect(find.byKey(const ValueKey('tray-history-week-filter')))
              .right,
          lessThanOrEqualTo(width - 14),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
