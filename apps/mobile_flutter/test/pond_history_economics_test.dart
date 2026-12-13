import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/running_pond_cycle_provider.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show pondsProvider, pondHistoryProvider;
import 'package:aqualedger_mobile/features/farmer/pond_history_economics.dart';
import 'package:aqualedger_mobile/features/farmer/pond_economics_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/running_cycle.dart';

PondHistory economicsHistory({
  bool complete = true,
  bool access = true,
  int todayOffset = 0,
  bool fastingToday = false,
}) {
  final today = DateUtils.dateOnly(
    DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)),
  );
  return PondHistory(
    currentCropStartDate: today.subtract(const Duration(days: 87)),
    feedEntries: [
      for (var day = todayOffset; day < todayOffset + 3; day++)
        PondFeedHistoryEntry(
          date: today.subtract(Duration(days: day)),
          session: 1,
          quantityKg: 48,
          productName: 'Store feed',
          costRupees: complete ? 2000 / 3 : null,
        ),
    ],
    feedDays: [
      if (fastingToday)
        PondFeedDayHistoryEntry(
          date: today,
          fasting: true,
          feedingTime: null,
          notes: '',
        ),
    ],
    applications: const [],
    counts: [PondCountHistoryEntry(date: today, count: 60)],
    harvestRecords: [
      PondHarvestHistoryEntry(
        date: today,
        isPartial: true,
        weightKg: 100,
        countPerKg: 60,
        totalPriceRupees: 10000,
        notes: '',
      ),
    ],
    financials: access
        ? PondFinancialHistory(
            seedAndTransportRupees: 1000,
            totalFeedKg: 144,
            totalFeedCostRupees: complete ? 2000 : 0,
            applicationExpensesRupees: 300,
            otherManualExpensesRupees: 100,
            realizedHarvestRevenueRupees: 10000,
            countPrices: const {},
            costsComplete: complete,
            revenueComplete: true,
            expenses: const [],
          )
        : null,
  );
}

Future<void> showEconomics(
  WidgetTester tester, {
  PondHistory? history,
  bool noCycle = false,
  double width = 390,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pondsProvider.overrideWith((ref) async => const []),
        pondHistoryProvider.overrideWith(
          (ref, id) async =>
              throw StateError('All-cycle data must never be read'),
        ),
        runningPondCycleProvider.overrideWith(
          (ref, id) async =>
              noCycle ? null : runningArchive(history ?? economicsHistory()),
        ),
        runningPondValuationProvider.overrideWith(
          (ref, id) async =>
              (feedPercent: 2.58, prices: <double, double>{60: 300}),
        ),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const PondEconomicsScreen(pondId: 'pond-a'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'only the two requested sections show the current-cycle totals without 15 percent',
    (tester) async {
      await showEconomics(tester);
      for (final title in [
        'Harvest Revenue',
        'Standing pond value',
        'Total Cycle Expenses',
        'Estimated profit/Loss',
        'Expense Breakdown',
        'Seed & Transport',
        'Total Feed used',
        'Fed in this pond',
        'Feed Carried in',
        'Feed shifted out',
        'Total feed cost',
        'Application Expenses',
        'Other recorded Expenses',
        'Total pond Expenses',
      ]) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
      expect(find.text('₹3,400.00'), findsNWidgets(2));
      expect(find.text('₹5,64,739.53'), findsOneWidget);
      for (final removed in [
        'Miscellaneous (15%)',
        'Current pond value',
        'Recorded harvest receipts',
        'Nursery transfer cost allocation',
        'Some saved costs are unavailable. Totals include known costs only.',
      ]) {
        expect(find.text(removed), findsNothing);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'daily feed does not show a missing-days notice before today is fed',
    (tester) async {
      await showEconomics(tester, history: economicsHistory(todayOffset: 1));
      expect(find.textContaining('past 3 days'), findsNothing);
      expect(find.text('₹5,64,739.53'), findsOneWidget);
    },
  );

  testWidgets(
    'an explicit fasting day uses today instead of yesterday fallback',
    (tester) async {
      await showEconomics(
        tester,
        history: economicsHistory(todayOffset: 1, fastingToday: true),
      );
      expect(find.text('₹3,78,693.02'), findsOneWidget);
      expect(find.text('₹5,64,739.53'), findsNothing);
      expect(find.textContaining('past 3 days'), findsNothing);
    },
  );

  testWidgets(
    'current unpriced usage stays excluded and cannot claim full profit',
    (tester) async {
      await showEconomics(tester, history: economicsHistory(complete: false));
      expect(find.text('Known Store costs only'), findsOneWidget);
      expect(find.text('₹1,400.00'), findsNWidgets(2));
      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.text('₹5,66,739.53'), findsNothing);
    },
  );

  testWidgets('financial permission still protects the compact report', (
    tester,
  ) async {
    await showEconomics(tester, history: economicsHistory(access: false));
    expect(
      find.text('Financial details are unavailable for this account.'),
      findsOneWidget,
    );
    expect(find.text('Expense Breakdown'), findsNothing);
  });

  testWidgets('no running crop never falls back to an old crop', (
    tester,
  ) async {
    await showEconomics(tester, noCycle: true);
    expect(
      find.text('No running cycle. Start a cycle to see its economics.'),
      findsOneWidget,
    );
    expect(find.byType(PondHistoryEconomics), findsNothing);
  });

  testWidgets('two sections fit narrow large-text screens without overflow', (
    tester,
  ) async {
    await showEconomics(tester, width: 320, scale: 1.6);
    await tester.scrollUntilVisible(
      find.text('Total pond Expenses'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(tester.takeException(), isNull);
  });
}
