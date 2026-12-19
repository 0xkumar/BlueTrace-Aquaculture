import 'dart:convert';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/running_pond_cycle_provider.dart';
import 'fixtures/running_cycle.dart';
import 'package:aqualedger_mobile/app/app.dart';
import 'package:aqualedger_mobile/app/router.dart';
import 'package:aqualedger_mobile/core/data/farmer_dashboard_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/pond_cycle_overview_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_browser_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_tables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Home opens one old cycle through the actual app routes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      SeedRepository.pondsKey: [
        jsonEncode({
          'id': 'pond-a',
          'name': 'Pond A',
          'farm_id': 'demo-farm',
          'species': 'VANNAMEI',
          'purchased_pl': 0,
          'bonus_pl': 0,
        }),
      ],
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final old = PondCycle.fromRow({
      'id': 'old-crop',
      'pond_id': 'pond-a',
      'cycle_number': 7,
      'stocking_date': '2025-02-01',
      'harvest_date': '2025-05-10',
      'closed_at': '2025-05-10T12:00:00Z',
      'total_seed': 100000,
      'species': 'VANNAMEI',
      'hatchery_name': 'Old hatchery',
      'total_harvest_kg': 1000,
    });
    final current = PondCycle.fromRow({
      'id': 'new-crop',
      'pond_id': 'pond-a',
      'cycle_number': 8,
      'stocking_date': '2026-10-01',
      'total_seed': 250000,
    });
    final selected = PondCycleArchive(
      cycle: old,
      history: PondHistory(
        feedEntries: [
          PondFeedHistoryEntry(
            date: DateTime(2025, 3, 1),
            session: 1,
            quantityKg: 7,
          ),
        ],
        applications: const [],
        counts: const [],
        harvestRecords: [
          PondHarvestHistoryEntry(
            date: DateTime(2025, 5, 10),
            isPartial: false,
            weightKg: 1000,
            countPerKg: 100,
            notes: '',
          ),
        ],
        currentCropStartDate: old.stockingDate,
        cropCycles: [
          PondCropHistoryEntry(
            stockingDate: old.stockingDate,
            closedAt: old.closedAt,
            stockings: const [],
          ),
        ],
      ),
    );
    var archiveLoads = 0;
    var directHistoryAllowed = false;
    var directHistoryLoads = 0;
    appRouter.go('/farmer/home');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          farmerIdentityProvider.overrideWith(
            (ref) async =>
                const FarmerIdentity(name: 'Farmer', farmName: 'Blue Farm'),
          ),
          farmOverviewProvider.overrideWith(
            (ref) async => const FarmOverviewTotals(
              pondCount: 1,
              biomassKg: 0,
              feedKg: 0,
              survivalPercent: null,
              runningValueRupees: 0,
            ),
          ),
          pondsProvider.overrideWith(
            (ref) async => const [
              PondSummary(
                id: 'pond-a',
                name: 'Test 1',
                species: Species.vannamei,
                doc: 22,
                todayFeedKg: 99,
                latestCount: null,
                countAgeDays: null,
                estimatedBiomassKg: null,
                status: DataStatus.good,
                purchasedPl: 250000,
              ),
            ],
          ),
          quickPondsProvider.overrideWith(
            (ref) async => const [
              QuickPond({
                'id': 'pond-a',
                'name': 'Test 1',
                'farm_id': 'farm-a',
                'farms': {'name': 'Blue Farm'},
                'stocking_date': '2026-10-01',
                'purchased_pl': 250000,
              }),
            ],
          ),
          pondCyclesProvider(
            'pond-a',
          ).overrideWith((ref) async => [current, old]),
          pondCycleHistoryProvider((
            pondId: 'pond-a',
            cycleId: 'old-crop',
          )).overrideWith((ref) async {
            archiveLoads++;
            return selected;
          }),
          pondHistoryProvider.overrideWith(
            (ref, id) async =>
                throw StateError('Do not load all-cycle history'),
          ),
          runningPondCycleProvider.overrideWith((ref, id) async {
            if (!directHistoryAllowed) {
              throw StateError(
                'Do not load running data for a selected old cycle',
              );
            }
            directHistoryLoads++;
            return runningArchive(selected.history);
          }),
        ],
        child: const AquaLedgerApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pond History'));
    // Complete the async route check without advancing any animation time.
    await tester.pump();
    await tester.pump();
    final browser = find.byType(PondHistoryBrowserScreen);
    final browserRoute = ModalRoute.of(tester.element(browser))!;
    expect(browserRoute.transitionDuration, Duration.zero);
    expect(browserRoute.reverseTransitionDuration, Duration.zero);
    expect(browserRoute.animation!.isCompleted, isTrue);
    expect(tester.getRect(browser), const Rect.fromLTWH(0, 0, 390, 844));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pond-history-pond-pond-a')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('pond-cycle-old-crop')),
    );
    await tester.tap(find.byKey(const ValueKey('pond-cycle-old-crop')));
    await tester.pumpAndSettle();
    expect(
      GoRouterState.of(
        tester.element(find.byType(PondCycleOverviewScreen)),
      ).uri.path,
      '/farmer/pond/pond-a/cycles/old-crop',
    );
    final tabs = find.byType(TabBarView);
    expect(DefaultTabController.of(tester.element(tabs)).index, 0);
    expect(find.text('Test 1 · Cycle 1 · 2025'), findsOneWidget);
    expect(find.byType(Tab), findsNWidgets(10));
    expect(find.text('Overview'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('cycle-overview-expenses')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('cycle-overview-economics')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('cycle-overview-result')), findsOneWidget);
    expect(find.text('Cycle Details'), findsNothing);
    expect(find.text('Cycle records'), findsNothing);
    expect(find.text('1,00,000'), findsWidgets);
    expect(find.text('1 Feb 2025'), findsOneWidget);
    expect(find.text('10 May 2025'), findsWidgets);
    await tester.drag(tabs, const Offset(-340, 0));
    await tester.pumpAndSettle();
    expect(DefaultTabController.of(tester.element(tabs)).index, 1);
    expect(
      GoRouterState.of(
        tester.element(find.byType(PondHistoryDetailScreen)),
      ).uri.path,
      '/farmer/pond/pond-a/cycles/old-crop',
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('cycle-feed-total-summary')),
        matching: find.text('7 kg'),
      ),
      findsOneWidget,
    );
    expect(find.text('99 kg'), findsNothing);
    expect(find.text('Total Feed Used'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('feed-history-view-filter')),
      findsOneWidget,
    );
    expect(find.text('General View'), findsNothing);
    expect(find.text('Detailed View'), findsNothing);
    expect(find.text('Feed entries'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('feed-history-view-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-history-view-detailed')));
    await tester.pumpAndSettle();
    expect(find.text('Feed 1'), findsWidgets);
    expect(
      GoRouterState.of(
        tester.element(find.byType(PondHistoryDetailScreen)),
      ).uri.path,
      '/farmer/pond/pond-a/cycles/old-crop',
    );
    expect(find.text('99 kg'), findsNothing);
    await tester.drag(tabs, const Offset(-340, 0));
    await tester.pumpAndSettle();
    expect(DefaultTabController.of(tester.element(tabs)).index, 2);
    expect(find.text('Treatment'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pond-cycle-old-crop')), findsOneWidget);
    appRouter.go('/farmer/pond/pond-a/cycles/old-crop/records?tab=7');
    await tester.pumpAndSettle();
    expect(
      DefaultTabController.of(tester.element(find.byType(TabBarView))).index,
      9,
    );
    appRouter.go('/farmer/pond/pond-a/cycles/old-crop/records?tab=0');
    await tester.pumpAndSettle();
    expect(
      DefaultTabController.of(tester.element(find.byType(TabBarView))).index,
      1,
    );
    expect(find.text('Total Feed Used'), findsOneWidget);
    expect(archiveLoads, greaterThan(0));
    expect(directHistoryLoads, 0);
    final cycleFeed = tester.widget<PondFeedWeeklyTables>(
      find.byType(PondFeedWeeklyTables),
    );
    expect(cycleFeed.compactLayout, isTrue);
    directHistoryAllowed = true;
    appRouter.go('/farmer/pond/pond-a/history');
    await tester.pumpAndSettle();
    expect(appRouter.state.uri.path, '/farmer/pond/pond-a/history');
    expect(directHistoryLoads, 1);
    expect(find.byType(Tab), findsNWidgets(9));
    expect(find.text('Pond Economics'), findsNothing);
    expect(find.text('Overview'), findsNothing);
    expect(find.text('Feed'), findsOneWidget);
    expect(find.text('Treatment'), findsOneWidget);
    final directFeed = tester.widget<PondFeedWeeklyTables>(
      find.byType(PondFeedWeeklyTables),
    );
    expect(directFeed.compactLayout, cycleFeed.compactLayout);
    expect(
      find.byKey(const ValueKey('feed-history-view-filter')),
      findsOneWidget,
    );
    expect(find.text('General View'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    appRouter.go('/login');
  });
}
