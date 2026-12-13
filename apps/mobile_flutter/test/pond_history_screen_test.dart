import 'dart:async';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('farmer home greets the signed-in farmer and names the farm', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 17
        ? 'Good afternoon'
        : 'Good evening';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith((ref) async => const []),
          farmerIdentityProvider.overrideWith(
            (ref) async =>
                const FarmerIdentity(name: 'Kumar', farmName: 'Blue Pond Farm'),
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const FarmerHomeScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('$greeting Kumar'), findsOneWidget);
    expect(find.text('Blue Pond Farm'), findsOneWidget);
    expect(find.text('Your farm'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile shows the signed-in person name and logout option', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          farmerIdentityProvider.overrideWith(
            (ref) async => const FarmerIdentity(
              name: 'Lakshmi Rao',
              farmName: 'Blue Pond Farm',
            ),
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const FarmerProfileScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Lakshmi Rao'), findsOneWidget);
    expect(find.text('Blue Pond Farm'), findsOneWidget);
    expect(find.text('Farm owner'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Log out'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Log out'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pond history times out and offers a retry', (tester) async {
    final repository = _PendingHistoryRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appRepositoryProvider.overrideWithValue(repository),
          pondsProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const PondHistoryScreen(pondId: 'pond-1'),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(repository.calls, 1);

    await tester.pump(const Duration(seconds: 30));
    await tester.pump();
    expect(find.text('Pond history unavailable'), findsOneWidget);
    expect(
      find.text(
        'Pond history took too long to load. Check your connection and tap Retry.',
      ),
      findsOneWidget,
    );
    expect(repository.calls, 1);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(repository.calls, 2);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    repository.request.complete(
      const PondHistory(feedEntries: [], applications: [], counts: []),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pond history unavailable'), findsNothing);
  });

  testWidgets('pond history shows a clear database update error', (
    tester,
  ) async {
    final repository = _FailingHistoryRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appRepositoryProvider.overrideWithValue(repository),
          pondsProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const PondHistoryScreen(pondId: 'pond-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pond history unavailable'), findsOneWidget);
    expect(
      find.text(
        'Pond history is unavailable because the app and database are out of sync. Please contact support.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('FormatException'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    expect(repository.calls, 1);
    await tester.pump(const Duration(seconds: 7));
    expect(repository.calls, 1);
  });

  testWidgets(
    'pond history keeps harvest details when finances need an update',
    (tester) async {
      const pond = PondSummary(
        id: 'pond-limited',
        name: 'Pond Limited',
        species: Species.vannamei,
        doc: 30,
        todayFeedKg: 0,
        latestCount: null,
        countAgeDays: null,
        estimatedBiomassKg: null,
        status: DataStatus.missing,
      );
      final history = PondHistory(
        feedEntries: const [],
        applications: const [],
        counts: const [],
        harvestRecords: [
          PondHarvestHistoryEntry(
            date: DateTime(2026, 10, 1),
            isPartial: false,
            weightKg: 50,
            countPerKg: 80,
            pricePerKg: 310,
            totalPriceRupees: 15500,
            notes: '',
            source: 'DEAL_FINALIZATION',
          ),
        ],
        financialError: 'Financial history needs the latest database update.',
        unavailableSections: const ['Feeding trays', 'Water reports'],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondsProvider.overrideWith((ref) async => [pond]),
            pondHistoryProvider.overrideWith((ref, pondId) async => history),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const PondHistoryScreen(pondId: 'pond-limited'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Feeding trays, Water reports'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Crop start & harvest'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Crop start & harvest'));
      await tester.pumpAndSettle();
      expect(find.text('Full harvest'), findsOneWidget);
      expect(find.text('Price per kg'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Economics'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Economics'));
      await tester.pumpAndSettle();
      expect(
        find.text('Financial history needs the latest database update.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('a new crop cannot inherit the previous crop valuation', (
    tester,
  ) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final yesterday = today.subtract(const Duration(days: 1));
    const pond = PondSummary(
      id: 'pond-reused',
      name: 'Reused pond',
      species: Species.vannamei,
      doc: 1,
      todayFeedKg: 0,
      latestCount: 50,
      countAgeDays: 1,
      estimatedBiomassKg: null,
      status: DataStatus.good,
    );
    final history = PondHistory(
      feedEntries: [
        PondFeedHistoryEntry(date: yesterday, session: 1, quantityKg: 10),
      ],
      applications: const [],
      counts: [PondCountHistoryEntry(date: yesterday, count: 50)],
      cropCycles: [
        PondCropHistoryEntry(
          stockingDate: today.subtract(const Duration(days: 60)),
          closedAt: yesterday,
          stockings: const [],
        ),
        PondCropHistoryEntry(
          stockingDate: today,
          closedAt: null,
          stockings: const [],
        ),
      ],
      currentCropStartDate: today,
      financials: PondFinancialHistory(
        seedAndTransportRupees: 0,
        otherManualExpensesRupees: 0,
        totalFeedKg: 10,
        totalFeedCostRupees: 0,
        applicationExpensesRupees: 0,
        realizedHarvestRevenueRupees: 0,
        expenses: [],
        countPrices: {50: 380},
        approvedFeedPercent: 2,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith((ref) async => [pond]),
          pondHistoryProvider.overrideWith((ref, pondId) async => history),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const PondHistoryScreen(pondId: 'pond-reused'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Daily feed'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Economics'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Economics'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Estimate unavailable'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Estimate unavailable'), findsOneWidget);
    expect(find.text('Currently in profit'), findsNothing);
  });

  testWidgets('pond history shows every record type and stale economics', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final today = DateUtils.dateOnly(DateTime.now());
    final yesterday = today.subtract(const Duration(days: 1));
    final sampleDay = today.subtract(const Duration(days: 8));
    final cropDay = today.subtract(const Duration(days: 60));
    const pond = PondSummary(
      id: 'pond-a',
      name: 'Pond A',
      species: Species.vannamei,
      doc: 60,
      todayFeedKg: 0,
      latestCount: 90,
      countAgeDays: 8,
      estimatedBiomassKg: null,
      status: DataStatus.stale,
    );
    final history = PondHistory(
      feedEntries: [
        PondFeedHistoryEntry(date: yesterday, session: 1, quantityKg: 2),
        PondFeedHistoryEntry(date: yesterday, session: 2, quantityKg: 5),
      ],
      feedDays: [
        PondFeedDayHistoryEntry(
          date: yesterday,
          feedingTime: '08:00',
          fasting: false,
          notes: 'Fed normally',
        ),
      ],
      applications: [
        PondApplicationHistoryEntry(
          date: yesterday,
          name: 'Probiotic',
          quantity: 1,
          unit: 'kg',
          amount: 200,
        ),
      ],
      trayChecks: [
        PondTrayHistoryEntry(
          feedingAt: yesterday.add(const Duration(hours: 8)),
          checkingAt: yesterday.add(const Duration(hours: 10)),
          readings: const ['EMPTY', 'FEW'],
        ),
      ],
      counts: [
        PondCountHistoryEntry(
          date: sampleDay,
          count: 90,
          sampleWeight: 100,
          sampleQuantity: 9,
          notes: 'Healthy sample',
        ),
      ],
      waterReports: [
        PondWaterHistoryEntry(
          date: yesterday,
          measurements: const {'ph': 7.8, 'dissolved_oxygen': 5.2},
          notes: 'Stable water',
        ),
      ],
      vibrioReports: [
        PondVibrioHistoryEntry(
          date: yesterday,
          yellowColonies: 12,
          greenColonies: 8,
          totalVibrioCount: 20,
          totalBacteriaCount: 100,
          notes: 'Lab checked',
        ),
      ],
      cropCycles: [
        PondCropHistoryEntry(
          stockingDate: cropDay,
          closedAt: null,
          stockings: [
            PondStockingHistoryEntry(
              stockingDate: cropDay,
              supplierName: 'Hatchery A',
              sourceKind: 'EXTERNAL',
              purchasedPl: 10000,
              bonusPl: 1000,
            ),
          ],
        ),
      ],
      harvestRecords: [
        PondHarvestHistoryEntry(
          date: yesterday,
          isPartial: true,
          weightKg: 25,
          countPerKg: 90,
          pricePerKg: 400,
          totalPriceRupees: 10000,
          buyerName: 'Local buyer',
          notes: 'Partial pickup',
        ),
      ],
      financials: PondFinancialHistory(
        seedAndTransportRupees: 15000,
        otherManualExpensesRupees: 0,
        totalFeedKg: 7,
        totalFeedCostRupees: 1000,
        applicationExpensesRupees: 200,
        realizedHarvestRevenueRupees: 10000,
        expenses: [
          PondExpenseHistoryEntry(
            date: cropDay,
            category: 'PL purchase',
            description: 'Seed purchase',
            amountRupees: 15000,
          ),
        ],
        countPrices: {90: 285, 100: 275, 200: 155},
        approvedFeedPercent: 2,
        priceAsOf: today,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith((ref) async => [pond]),
          pondHistoryProvider.overrideWith((ref, pondId) async => history),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const PondHistoryScreen(pondId: 'pond-a'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pond history'), findsOneWidget);
    expect(find.text('Feed'), findsOneWidget);
    expect(find.text('Daily feed'), findsOneWidget);
    expect(find.text('Total feed'), findsOneWidget);

    Future<void> expand(String label) async {
      await tester.scrollUntilVisible(
        find.text(label),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await expand('Treatments');
    expect(find.text('Probiotic'), findsOneWidget);
    await expand('Feeding trays');
    expect(find.text('Tray 1'), findsOneWidget);
    await expand('Sampling');
    expect(find.text('Recorded sample weight'), findsOneWidget);
    await expand('Water reports');
    expect(find.text('Dissolved oxygen'), findsOneWidget);
    await expand('Vibrio reports');
    expect(find.text('Total vibrio'), findsOneWidget);
    await expand('Crop start & harvest');
    expect(find.text('Partial harvest'), findsOneWidget);
    await expand('Economics');
    expect(find.text('Seed & transport'), findsOneWidget);
    expect(find.text('Total feed cost'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Update the Current Shrimp Count For Accurate Economics'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text('Update the Current Shrimp Count For Accurate Economics'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('Currently in profit'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Currently in profit'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _PendingHistoryRepository extends DemoAppRepository {
  int calls = 0;
  final request = Completer<PondHistory>();

  @override
  Future<PondHistory> pondHistory(String pondId) {
    calls++;
    return request.future;
  }
}

class _FailingHistoryRepository extends DemoAppRepository {
  int calls = 0;

  @override
  Future<PondHistory> pondHistory(String pondId) {
    calls++;
    return Future.error(
      const FormatException(
        'Pond history is unavailable because the app and database are out of sync. Please contact support.',
      ),
    );
  }
}
