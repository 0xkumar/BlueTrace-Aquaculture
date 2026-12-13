import 'package:aqualedger_mobile/core/data/running_pond_cycle_provider.dart';
import 'fixtures/running_cycle.dart';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/nursery_shifting_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    as farmer;
import 'package:aqualedger_mobile/features/farmer/pond_history_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_economics_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _pond = PondSummary(
  id: 'pond-1',
  name: 'Pond Number 6',
  species: Species.vannamei,
  doc: 30,
  todayFeedKg: 0,
  latestCount: 100,
  countAgeDays: 1,
  estimatedBiomassKg: null,
  status: DataStatus.good,
  checkTrayCount: 4,
);

Widget _app(
  Widget home,
  PondHistory history, {
  List<NurseryTransfer> nursery = const [],
}) => ProviderScope(
  overrides: [
    farmer.pondsProvider.overrideWith((ref) async => [_pond]),
    farmer.pondHistoryProvider.overrideWith((ref, pondId) async => history),
    runningPondCycleProvider.overrideWith(
      (ref, pondId) async => runningArchive(history),
    ),
    runningPondValuationProvider.overrideWith(
      (ref, pondId) async => (
        feedPercent: history.financials?.approvedFeedPercent,
        prices: history.financials?.countPrices ?? <double, double>{},
      ),
    ),
    nurseryTransferHistoryProvider(
      'pond-1',
    ).overrideWith((ref) async => nursery),
  ],
  child: MaterialApp(theme: AquaTheme.light, home: home),
);

void main() {
  testWidgets('Pond History opens directly on feed details with saved totals', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final today = DateUtils.dateOnly(DateTime.now());
    final history = PondHistory(
      feedEntries: [
        PondFeedHistoryEntry(date: today, session: 1, quantityKg: 7),
        PondFeedHistoryEntry(date: today, session: 2, quantityKg: 5),
      ],
      applications: [
        PondApplicationHistoryEntry(
          date: today,
          name: 'Probiotic',
          quantity: 1,
          unit: 'kg',
          amount: 100,
        ),
      ],
      counts: const [],
    );
    await tester.pumpWidget(
      _app(const PondHistoryScreen(pondId: 'pond-1'), history),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PondHistoryScreen), findsOneWidget);
    expect(find.byType(TabBarView), findsOneWidget);
    expect(find.text('Total Feed Used'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('cycle-feed-total-summary')),
        matching: find.text('12 kg'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('pond-history-option-Feed Record')),
      findsNothing,
    );
    final controller = DefaultTabController.of(
      tester.element(find.byType(TabBarView)),
    );
    expect(controller.index, 0);
    expect(find.text('Pond Economics'), findsNothing);
    expect(find.byType(Tab).evaluate().length, 9);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all eight detail tabs are reachable by swipe on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const history = PondHistory(feedEntries: [], applications: [], counts: []);
    await tester.pumpWidget(
      _app(const PondHistoryScreen(pondId: 'pond-1'), history),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final controller = DefaultTabController.of(
      tester.element(find.byType(TabBarView)),
    );
    expect(controller.index, 0);
    expect(find.byType(Tab).evaluate().length, 9);
    for (var index = 1; index < 9; index++) {
      await tester.drag(find.byType(TabBarView), const Offset(-280, 0));
      await tester.pumpAndSettle();
      expect(controller.index, index);
    }
    expect(find.text('Nursery Shifting'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'running history excludes nursery transfers from older closed crops',
    (tester) async {
      final oldDate = DateTime(2026, 1, 10);
      final history = PondHistory(
        feedEntries: const [],
        applications: const [],
        counts: const [],
        cropCycles: [
          PondCropHistoryEntry(
            stockingDate: DateTime(2026, 1, 1),
            closedAt: DateTime(2026, 2, 1),
            stockings: const [],
          ),
        ],
      );
      await tester.pumpWidget(
        _app(
          const PondHistoryDetailScreen(pondId: 'pond-1', initialIndex: 7),
          history,
          nursery: [
            NurseryTransfer(
              id: 'transfer-1',
              sourcePondId: 'pond-1',
              destinationPondId: 'pond-2',
              shiftDate: oldDate,
              cropStartDate: DateTime(2026, 1, 1),
              docOnShiftDate: 9,
              sourcePondName: 'Pond A',
              destinationPondName: 'Pond B',
              plShifted: 25000,
              inheritedFeedKg: 8.5,
              createdAt: oldDate,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('No nursery transfers recorded for this cycle.'),
        findsOneWidget,
      );
      expect(find.text('25,000'), findsNothing);
      expect(find.text('Pond B'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'compact economics keeps only the requested totals with older count input',
    (tester) async {
      final today = DateUtils.dateOnly(DateTime.now());
      final history = PondHistory(
        feedEntries: [
          for (var daysAgo = 0; daysAgo < 3; daysAgo++)
            PondFeedHistoryEntry(
              date: today.subtract(Duration(days: daysAgo)),
              session: 1,
              quantityKg: 30,
              costRupees: 2000 / 3,
            ),
        ],
        applications: const [],
        counts: [
          PondCountHistoryEntry(
            date: today.subtract(const Duration(days: 8)),
            count: 100,
          ),
        ],
        harvestRecords: [
          PondHarvestHistoryEntry(
            date: today,
            isPartial: true,
            weightKg: 10,
            countPerKg: 100,
            pricePerKg: 100,
            totalPriceRupees: 1000,
            notes: '',
          ),
        ],
        currentCropStartDate: today.subtract(const Duration(days: 20)),
        financials: PondFinancialHistory(
          seedAndTransportRupees: 1000,
          otherManualExpensesRupees: 0,
          totalFeedKg: 90,
          totalFeedCostRupees: 2000,
          applicationExpensesRupees: 100,
          realizedHarvestRevenueRupees: 1000,
          expenses: const [],
          countPrices: {100: 275, 200: 150},
          approvedFeedPercent: 2,
        ),
      );
      await tester.pumpWidget(
        _app(const PondEconomicsScreen(pondId: 'pond-1'), history),
      );
      await tester.pumpAndSettle();

      expect(find.text('Estimated profit/Loss'), findsOneWidget);
      expect(find.text('₹4,10,400.00'), findsOneWidget);
      expect(find.text('₹1,000.00'), findsWidgets);
      expect(find.text('₹3,100.00'), findsNWidgets(2));
      expect(
        find.text('Update the Current Shrimp Count For Accurate Economics'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('new crop never uses the previous crop shrimp count', (
    tester,
  ) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final newCropStart = today.subtract(const Duration(days: 2));
    final history = PondHistory(
      feedEntries: const [],
      applications: const [],
      counts: const [],
      currentCropStartDate: newCropStart,
      financials: PondFinancialHistory(
        seedAndTransportRupees: 1000,
        otherManualExpensesRupees: 0,
        totalFeedKg: 0,
        totalFeedCostRupees: 0,
        applicationExpensesRupees: 0,
        realizedHarvestRevenueRupees: 0,
        expenses: [],
        countPrices: {100: 275, 200: 150},
        approvedFeedPercent: 2,
      ),
    );
    await tester.pumpWidget(
      _app(const PondEconomicsScreen(pondId: 'pond-1'), history),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unavailable'), findsWidgets);
    expect(find.text('₹1,000.00'), findsNWidgets(3));
    expect(find.text('50 kg'), findsNothing);
    expect(find.text('100 shrimp/kg'), findsNothing);
    expect(find.text('Currently in profit'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
