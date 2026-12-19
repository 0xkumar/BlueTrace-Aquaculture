import 'package:shared_preferences/shared_preferences.dart';
import 'package:aqualedger_mobile/core/data/running_pond_cycle_provider.dart';
import 'fixtures/running_cycle.dart';
import 'dart:async';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show pondsProvider, pondHistoryProvider;
import 'package:aqualedger_mobile/features/farmer/pond_cycle_overview_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

PondCycleArchive overviewArchive({bool financialAccess = true}) =>
    PondCycleArchive.fromJson({
      'cycle': {
        'id': 'old-crop',
        'pond_id': 'pond-a',
        'cycle_number': 7,
        'stocking_date': '2025-02-01',
        'culture_origin_date': '2025-01-20',
        'harvest_date': '2025-05-10',
        'closed_at': '2025-05-10',
        'total_seed': 125000,
        'total_feed_kg': 1600,
        'total_harvest_kg': 1000,
      },
      'feeds': [
        {
          'feed_date': '2025-05-09',
          'session_number': 1,
          'quantity_kg': 20,
          'display_name_snapshot': 'Avanthi 3P',
          'inventory_product_id': 'store-feed',
          if (financialAccess) 'cost_snapshot': 1000,
        },
      ],
      'applications': [
        for (final (name, type, amount) in [
          ('Saved probiotic', 'PROBIOTICS', 2500),
          ('Saved mineral', 'MINERALS', 3500),
          ('Saved chemical', 'CHEMICALS', 4000),
          ('Saved supplement', 'SUPPLEMENTS', 5000),
        ])
          {
            'treatment_date': '2025-05-01',
            'display_name_snapshot': name,
            'inventory_product_id': 'store-$name',
            'product_type': 'POWDER',
            'category_snapshot': type,
            'quantity': 1,
            'unit': 'kg',
            if (financialAccess) 'amount': amount,
          },
      ],
      'counts': [],
      'harvests': [
        {
          'harvest_date': '2025-05-10',
          'weight_kg': 1000,
          'count_per_kg': 100,
          'source': 'QUICK_INPUT',
          if (financialAccess) 'total_price': 300000,
        },
        {
          'harvest_date': '2025-05-10',
          'weight_kg': 1200,
          'count_per_kg': 90,
          'source': 'DEAL_FINALIZATION',
          'revenue_excluded_from_estimate': true,
          if (financialAccess) 'total_price': 360000,
        },
      ],
      'financials': financialAccess
          ? {
              'seed_and_transport_rupees': 20000,
              'other_manual_expenses_rupees': 5000,
              'total_feed_kg': 1600,
              'total_feed_cost_rupees': 100000,
              'application_expenses_rupees': 15000,
              'realized_harvest_revenue_rupees': 300000,
              'total_expenditure': 140000,
              'costs_complete': true,
              'has_unpriced_harvests': false,
            }
          : null,
    }, 'pond-a');

Widget overviewApp(
  Widget home, {
  PondCycleArchive? archive,
  Future<PondCycleArchive> Function()? loadArchive,
  GlobalKey? boundary,
  double textScale = 1,
}) => ProviderScope(
  overrides: [
    pondsProvider.overrideWith(
      (ref) async => const [
        PondSummary(
          id: 'pond-a',
          name: 'Pond A1',
          species: Species.vannamei,
          doc: 777,
          todayFeedKg: 99,
          latestCount: 40,
          countAgeDays: 0,
          estimatedBiomassKg: 9999,
          status: DataStatus.good,
        ),
      ],
    ),
    pondCycleHistoryProvider.overrideWith((ref, key) async {
      if (key != (pondId: 'pond-a', cycleId: 'old-crop')) {
        throw StateError('Wrong cycle selected');
      }
      return loadArchive == null ? archive ?? overviewArchive() : loadArchive();
    }),
    pondHistoryProvider.overrideWith(
      (ref, id) async => throw StateError('Do not load the current crop'),
    ),
  ],
  child: RepaintBoundary(
    key: boundary,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AquaTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: home,
    ),
  ),
);

Future<void> showOverview(
  WidgetTester tester,
  Widget home, {
  PondCycleArchive? archive,
  Future<PondCycleArchive> Function()? loadArchive,
  double width = 390,
  double scale = 1,
  bool settle = true,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    overviewApp(
      home,
      archive: archive,
      loadArchive: loadArchive,
      textScale: scale,
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

int selectedPage(WidgetTester tester) =>
    DefaultTabController.of(tester.element(find.byType(TabBarView))).index;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'overview-entry history uses compact cycle designs without adding Overview',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondsProvider.overrideWith((ref) async => const []),
            runningPondCycleProvider.overrideWith(
              (ref, id) async => runningArchive(overviewArchive().history),
            ),
            pondHistoryProvider.overrideWith(
              (ref, id) async => overviewArchive().history,
            ),
            pondCycleHistoryProvider.overrideWith(
              (ref, id) async => throw StateError(
                'Legacy page must not load a selected cycle',
              ),
            ),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const PondHistoryScreen(pondId: 'pond-a'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Tab), findsNWidgets(9));
      expect(selectedPage(tester), 0);
      expect(find.text('Overview'), findsNothing);
      expect(find.text('Feed'), findsOneWidget);
      expect(find.text('General View'), findsNothing);
      expect(find.text('Pond Economics'), findsNothing);
      expect(
        find.byKey(const ValueKey('feed-history-view-filter')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'cycle opens Overview and swipes through the same archived records',
    (tester) async {
      await showOverview(
        tester,
        const PondCycleOverviewScreen(pondId: 'pond-a', cycleId: 'old-crop'),
      );
      expect(find.byType(Tab), findsNWidgets(10));
      expect(selectedPage(tester), 0);
      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Cycle Expenses'), findsOneWidget);
      expect(find.text('Cycle Economics'), findsOneWidget);
      expect(find.text('Cycle Result'), findsOneWidget);
      final biological = find.byKey(const ValueKey('cycle-overview-expenses'));
      for (final value in [
        '1 Feb 2025',
        '10 May 2025',
        '110',
        '1,25,000',
        '1,00,000',
        '1.60',
      ]) {
        expect(
          find.descendant(of: biological, matching: find.text(value)),
          findsOneWidget,
          reason: value,
        );
      }
      expect(find.text('777'), findsNothing);
      expect(find.text('2,08,000'), findsNothing);
      expect(find.textContaining('1,60,000'), findsOneWidget);
      final economics = find.byKey(const ValueKey('cycle-overview-economics'));
      for (final amount in ['2,500.00', '3,500.00', '4,000.00']) {
        expect(
          find.descendant(of: economics, matching: find.textContaining(amount)),
          findsOneWidget,
          reason: amount,
        );
      }
      await tester.drag(find.byType(TabBarView), const Offset(-340, 0));
      await tester.pumpAndSettle();
      expect(selectedPage(tester), 1);
      expect(find.text('Total Feed Used'), findsOneWidget);
      expect(find.text('1600 kg'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('feed-history-view-filter')),
        findsOneWidget,
      );
      expect(find.text('99 kg'), findsNothing);
      await tester.drag(find.byType(TabBarView), const Offset(-340, 0));
      await tester.pumpAndSettle();
      expect(selectedPage(tester), 2);
      expect(find.text('Saved Probiotic'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (var record = 0; record < 9; record++) {
    testWidgets('record deep link index $record preserves its destination', (
      tester,
    ) async {
      await showOverview(
        tester,
        PondHistoryDetailScreen(
          pondId: 'pond-a',
          cycleId: 'old-crop',
          initialIndex: record,
        ),
      );
      expect(find.byType(Tab), findsNWidgets(10));
      const destinations = [1, 2, 4, 5, 6, 7, 8, 9, 3];
      expect(selectedPage(tester), destinations[record]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'overview tab remains stable during initial loading and refresh',
    (tester) async {
      final first = Completer<PondCycleArchive>();
      final second = Completer<PondCycleArchive>();
      var calls = 0;
      await showOverview(
        tester,
        const PondCycleOverviewScreen(pondId: 'pond-a', cycleId: 'old-crop'),
        loadArchive: () => ++calls == 1 ? first.future : second.future,
        settle: false,
      );
      await tester.pump();
      expect(find.byType(Tab), findsNWidgets(10));
      expect(selectedPage(tester), 0);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      first.complete(overviewArchive());
      await tester.pumpAndSettle();
      expect(find.text('Total Survival'), findsOneWidget);
      final refreshing = tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator).first)
          .onRefresh();
      await tester.pump();
      expect(calls, 2);
      expect(find.byType(Tab), findsNWidgets(10));
      expect(selectedPage(tester), 0);
      second.complete(overviewArchive());
      await refreshing;
      await tester.pumpAndSettle();
      expect(selectedPage(tester), 0);
      expect(find.text('Total Survival'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('overview does not disclose costs without financial access', (
    tester,
  ) async {
    await showOverview(
      tester,
      const PondCycleOverviewScreen(pondId: 'pond-a', cycleId: 'old-crop'),
      archive: overviewArchive(financialAccess: false),
    );
    expect(find.text('1,00,000'), findsOneWidget);
    expect(find.textContaining('₹'), findsNothing);
    expect(
      find.text('Financial details are unavailable for this account.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('overview fits a narrow phone with larger text', (tester) async {
    await showOverview(
      tester,
      const PondCycleOverviewScreen(pondId: 'pond-a', cycleId: 'old-crop'),
      width: 320,
      scale: 1.5,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('cycle-overview-result')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Profit/Loss').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
