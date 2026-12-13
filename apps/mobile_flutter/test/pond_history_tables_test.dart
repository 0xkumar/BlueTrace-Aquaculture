import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_tables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PondHistory history({
    List<PondFeedHistoryEntry> feed = const [],
    List<PondFeedDayHistoryEntry> feedDays = const [],
    List<PondFeedTransferHistoryEntry> transfers = const [],
    List<PondApplicationHistoryEntry> applications = const [],
    List<PondTrayHistoryEntry> trays = const [],
    List<PondCountHistoryEntry> counts = const [],
    List<PondWaterHistoryEntry> water = const [],
    List<PondCropHistoryEntry> cycles = const [],
    PondFinancialHistory? financials,
  }) => PondHistory(
    feedEntries: feed,
    feedDays: feedDays,
    feedTransfers: transfers,
    applications: applications,
    trayChecks: trays,
    counts: counts,
    waterReports: water,
    cropCycles: cycles,
    financials: financials,
  );

  Future<void> show(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(padding: const EdgeInsets.all(12), child: child),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('weeks start on stocking day and restart for the next crop', () {
    final data = history(
      cycles: [
        PondCropHistoryEntry(
          stockingDate: DateTime(2026, 1, 1),
          closedAt: DateTime(2026, 1, 9),
          stockings: const [],
        ),
        PondCropHistoryEntry(
          stockingDate: DateTime(2026, 2, 1),
          closedAt: null,
          stockings: const [],
        ),
      ],
    );
    final weeks = buildPondHistoryWeeks(data, [
      DateTime(2026, 1, 8),
      DateTime(2026, 2, 3),
    ], today: DateTime(2026, 2, 9));
    expect(weeks, hasLength(4));
    expect(weeks.map((week) => week.weekNumber), [2, 1, 2, 1]);
    expect(weeks.first.start, DateTime.utc(2026, 2, 8));
    expect(weeks.last.start, DateTime.utc(2026, 1, 1));
    expect(weeks.map((week) => week.dates.length), [2, 7, 6, 3]);
    expect(weeks.last.end, DateTime.utc(2026, 1, 3));
  });

  test('Wednesday start ends Saturday, then Sunday weeks through today', () {
    final data = history(
      cycles: [
        PondCropHistoryEntry(
          stockingDate: DateTime(2026, 10, 7),
          closedAt: null,
          stockings: const [],
        ),
      ],
    );
    final weeks = buildPondHistoryWeeks(
      data,
      [],
      today: DateTime(2026, 10, 20),
    );
    expect(weeks.map((week) => week.weekNumber), [3, 2, 1]);
    expect(weeks.map((week) => week.dates.length), [3, 7, 4]);
    expect(weeks.first.start, DateTime.utc(2026, 10, 18));
    expect(weeks.first.end, DateTime.utc(2026, 10, 20));
    expect(weeks[1].start, DateTime.utc(2026, 10, 11));
    expect(weeks[1].end, DateTime.utc(2026, 10, 17));
    expect(weeks.last.end, DateTime.utc(2026, 10, 10));
    final days = weeks.expand((week) => week.dates).toList()..sort();
    expect(days.toSet(), hasLength(14));
    expect(days, List.generate(14, (i) => DateTime.utc(2026, 10, 7 + i)));
  });

  test('Saturday starts with one day, and a closed crop stops midweek', () {
    final data = history(
      cycles: [
        PondCropHistoryEntry(
          stockingDate: DateTime(2026, 1, 3),
          closedAt: DateTime(2026, 1, 6),
          stockings: const [],
        ),
      ],
    );
    final weeks = buildPondHistoryWeeks(data, [], today: DateTime(2026, 1, 20));
    expect(weeks.map((week) => week.dates.length), [3, 1]);
    expect(weeks.last.start, DateTime.utc(2026, 1, 3));
    expect(weeks.last.end, DateTime.utc(2026, 1, 3));
    expect(weeks.first.end, DateTime.utc(2026, 1, 6));
  });

  test('future stocking dates do not create rows ahead of today', () {
    final data = history(
      cycles: [
        PondCropHistoryEntry(
          stockingDate: DateTime(2026, 10, 21),
          closedAt: null,
          stockings: const [],
        ),
      ],
    );
    expect(
      buildPondHistoryWeeks(data, [], today: DateTime(2026, 10, 20)),
      isEmpty,
    );
  });

  testWidgets('feed weeks show blanks and include daily balance in totals', (
    tester,
  ) async {
    final data = history(
      feed: [
        PondFeedHistoryEntry(
          date: DateTime(2026, 1, 1),
          session: 1,
          quantityKg: 2,
        ),
        PondFeedHistoryEntry(
          date: DateTime(2026, 1, 1),
          session: 5,
          quantityKg: 1,
        ),
      ],
      feedDays: [
        PondFeedDayHistoryEntry(
          date: DateTime(2026, 1, 2),
          feedingTime: null,
          fasting: true,
          notes: '',
        ),
      ],
      cycles: [
        PondCropHistoryEntry(
          stockingDate: DateTime(2026, 1, 1),
          closedAt: DateTime(2026, 1, 7),
          stockings: const [],
        ),
      ],
    );
    await show(tester, PondFeedWeeklyTables(history: data));
    expect(pondHistoryTotalFeedKg(data), 3);
    expect(find.text('Week 1'), findsOneWidget);
    expect(find.text('3 kg'), findsOneWidget);
    expect(find.text('Fasting'), findsOneWidget);
    expect(find.text('General View'), findsOneWidget);
    final table = tester.widget<Table>(
      find.byKey(const ValueKey('feed-history-general-table-2026-01-04')),
    );
    expect(table.children.first.children, hasLength(3));
    expect(table.children, hasLength(5));
    final firstWeek = tester.widget<Table>(
      find.byKey(const ValueKey('feed-history-general-table-2026-01-01')),
    );
    expect(firstWeek.children, hasLength(4));
    expect(find.text('DOC 0'), findsOneWidget);
    expect(find.text('DOC 6'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('carried feed changes allocated total without fake feed rows', (
    tester,
  ) async {
    final data = history(
      feed: [
        PondFeedHistoryEntry(
          date: DateTime(2026, 10, 2),
          session: 1,
          quantityKg: 10,
        ),
      ],
      transfers: [
        PondFeedTransferHistoryEntry(
          date: DateTime(2026, 10, 1),
          otherPondName: 'Pond A',
          incoming: true,
          feedKg: 20,
        ),
      ],
      cycles: [
        PondCropHistoryEntry(
          stockingDate: DateTime(2026, 10, 1),
          closedAt: DateTime(2026, 10, 7),
          stockings: const [],
        ),
      ],
    );
    expect(pondHistoryActualFeedKg(data), 10);
    expect(pondHistoryCarriedFeedKg(data), 20);
    expect(pondHistoryTotalFeedKg(data), 30);
    await show(tester, PondFeedWeeklyTables(history: data));
    expect(find.text('10 kg'), findsOneWidget);
    expect(find.text('20'), findsNothing);
  });

  testWidgets('medicine table preserves applications on the same date', (
    tester,
  ) async {
    final data = history(
      applications: [
        PondApplicationHistoryEntry(
          date: DateTime(2026, 1, 2),
          name: 'Probiotic',
          quantity: 1,
          unit: 'kg',
          amount: 100,
        ),
        PondApplicationHistoryEntry(
          date: DateTime(2026, 1, 2),
          name: 'Mineral mix',
          quantity: 2,
          unit: 'L',
          amount: 200,
        ),
      ],
      cycles: [
        PondCropHistoryEntry(
          stockingDate: DateTime(2026, 1, 1),
          closedAt: DateTime(2026, 1, 7),
          stockings: const [],
        ),
      ],
    );
    await show(tester, PondTreatmentWeeklyTables(history: data));
    expect(find.text('Probiotic'), findsOneWidget);
    expect(find.text('Mineral mix'), findsOneWidget);
    final table = tester.widget<Table>(find.byType(Table));
    expect(table.children, hasLength(3));
    expect(table.children.first.children, hasLength(3));
    expect(find.text('Date / DOC'), findsOneWidget);
    expect(find.text('Application Name'), findsOneWidget);
    expect(find.text('DOC 1'), findsNWidgets(2));
    expect(find.text('1 kg'), findsOneWidget);
    expect(find.text('2 L'), findsOneWidget);
    expect(find.text('Price'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('treatment keeps three columns with financial access', (
    tester,
  ) async {
    final data = history(
      applications: [
        PondApplicationHistoryEntry(
          date: DateTime(2026, 1, 2),
          name: 'Mineral mix',
          quantity: 2,
          unit: 'kg',
          amount: 1250.5,
        ),
        PondApplicationHistoryEntry(
          date: DateTime(2026, 1, 3),
          name: 'Price not entered',
          quantity: 1,
          unit: 'kg',
          amount: null,
        ),
      ],
      cycles: [
        PondCropHistoryEntry(
          stockingDate: DateTime(2026, 1, 1),
          closedAt: DateTime(2026, 1, 7),
          stockings: const [],
        ),
      ],
      financials: const PondFinancialHistory(
        seedAndTransportRupees: 0,
        otherManualExpensesRupees: 0,
        totalFeedKg: 0,
        totalFeedCostRupees: 0,
        applicationExpensesRupees: 1250.5,
        realizedHarvestRevenueRupees: 0,
        expenses: [],
        countPrices: {},
      ),
    );
    await show(tester, PondTreatmentWeeklyTables(history: data));
    final table = tester.widget<Table>(find.byType(Table));
    expect(table.children.first.children, hasLength(3));
    final dates = find.descendant(
      of: find.byType(Table),
      matching: find.byType(Text),
    );
    expect(
      tester
          .widgetList<Text>(dates)
          .map((text) => text.data)
          .where((text) => text == '03 Jan' || text == '02 Jan'),
      ['03 Jan', '02 Jan'],
    );
    expect(find.text('Price'), findsNothing);
    expect(find.text('₹1,250.50'), findsNothing);
    expect(data.financials!.applicationExpensesRupees, 1250.5);
    expect(tester.takeException(), isNull);
  });

  testWidgets('check tray count controls columns and repeated checks remain', (
    tester,
  ) async {
    final data = history(
      trays: [
        PondTrayHistoryEntry(
          feedingAt: DateTime(2026, 1, 2, 7),
          checkingAt: DateTime(2026, 1, 2, 8),
          readings: const ['EMPTY', 'FEW'],
        ),
        PondTrayHistoryEntry(
          feedingAt: DateTime(2026, 1, 2, 8),
          checkingAt: DateTime(2026, 1, 2, 9),
          readings: const ['LOT', 'EMPTY'],
        ),
      ],
      cycles: [
        PondCropHistoryEntry(
          stockingDate: DateTime(2026, 1, 1),
          closedAt: DateTime(2026, 1, 7),
          stockings: const [],
        ),
      ],
    );
    await show(tester, PondTrayWeeklyTables(history: data, trayCount: 2));
    expect(find.text('All'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tray-history-week-filter')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('tray-history-week-option-2026-01-01')),
    );
    await tester.pumpAndSettle();
    final table = tester.widget<Table>(find.byType(Table));
    expect(table.children.first.children, hasLength(3));
    expect(table.children, hasLength(3));
    expect(find.text('Tray 1'), findsOneWidget);
    expect(find.text('Tray 2'), findsOneWidget);
    expect(find.text('Checked at 09:00'), findsOneWidget);
    expect(find.text('Checked at 08:00'), findsOneWidget);
    expect(find.text('A lot'), findsOneWidget);
    expect(find.text('Empty'), findsNWidgets(2));
    expect(find.text('Few'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'sampling omits sample weight and water keeps date and DOC headings',
    (tester) async {
      final data = history(
        counts: [
          PondCountHistoryEntry(
            date: DateTime(2026, 1, 8),
            count: 100,
            sampleWeight: 50,
          ),
        ],
        water: [
          PondWaterHistoryEntry(
            date: DateTime(2026, 1, 8),
            measurements: const {'ph': 7.8},
            notes: '',
          ),
          PondWaterHistoryEntry(
            date: DateTime(2026, 1, 8),
            measurements: const {'ph': 8.1},
            notes: '',
          ),
        ],
        cycles: [
          PondCropHistoryEntry(
            stockingDate: DateTime(2026, 1, 1),
            closedAt: DateTime(2026, 1, 9),
            stockings: const [],
          ),
        ],
      );
      await show(
        tester,
        Column(
          children: [
            PondSamplingTable(history: data),
            PondWaterMatrix(history: data),
          ],
        ),
      );
      expect(find.text('Date / DOC'), findsOneWidget);
      expect(find.text('DOC 7'), findsOneWidget);
      expect(find.text('50'), findsNothing);
      expect(find.text('Sample wt'), findsNothing);
      expect(find.text('pH'), findsOneWidget);
      expect(find.textContaining('08 Jan 26 (2)'), findsOneWidget);
      expect(find.text('7.8'), findsOneWidget);
      expect(find.text('8.1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
