import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_list_preferences.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_organization_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_organization.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show FarmerPondsScreen, pondsProvider;
import 'package:aqualedger_mobile/features/farmer/pond_history_browser_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_cycles_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

const designPonds = [
  QuickPond({
    'id': 'a',
    'name': 'Pond A1',
    'farm_id': 'farm-a',
    'farms': {'name': 'Kaveri Farm'},
    'stocking_date': '2026-08-02',
    'purchased_pl': 200000,
  }),
  QuickPond({
    'id': 'b',
    'name': 'Pond A2',
    'farm_id': 'farm-a',
    'farms': {'name': 'Kaveri Farm'},
    'status': 'CLOSED',
  }),
  QuickPond({
    'id': 'c',
    'name': 'Pond B1',
    'farm_id': 'farm-b',
    'farms': {'name': 'Coastal Farm'},
    'stocking_date': '2026-09-20',
    'purchased_pl': 150000,
  }),
];
List<PondCycle> designCycles() => [
  PondCycle.fromRow({
    'id': 'current',
    'cycle_number': 3,
    'stocking_date': '2026-08-02',
    'total_seed': 200000,
  }),
  PondCycle.fromRow({
    'id': 'previous',
    'cycle_number': 2,
    'stocking_date': '2026-01-12',
    'closed_at': '2026-05-12',
    'harvest_date': '2026-05-10',
    'total_seed': 180000,
  }),
  PondCycle.fromRow({
    'id': 'old',
    'cycle_number': 1,
    'stocking_date': '2025-06-06',
    'closed_at': '2025-10-02',
    'total_seed': 150000,
  }),
];

Future<void> showHistoryDesign(
  WidgetTester tester, {
  bool cycles = false,
  double width = 390,
  double scale = 1,
  List<PondCycle>? cycleRows,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: cycles ? '/farmer/pond/a/cycles' : '/farmer/pond-history',
    routes: [
      GoRoute(
        path: '/farmer/pond-history',
        builder: (_, _) => const PondHistoryBrowserScreen(),
      ),
      GoRoute(
        path: '/farmer/pond-history/blocks/:id',
        builder: (_, state) => FarmerPondsScreen.block(
          blockId: state.pathParameters['id']!,
          blockName: state.extra as String?,
          historyOnly: true,
        ),
      ),
      GoRoute(
        path: '/farmer/pond/:id/cycles',
        builder: (_, state) =>
            PondCyclesScreen(pondId: state.pathParameters['id']!),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        quickPondsProvider.overrideWith((ref) async => designPonds),
        pondOrganizationProvider.overrideWith(
          (ref) async => const PondOrganization(
            blocks: [
              PondBlock(id: 'north', name: 'North block', pondIds: {'a', 'b'}),
              PondBlock(id: 'coast', name: 'Coastal block', pondIds: {'c'}),
            ],
          ),
        ),
        pondCyclesProvider(
          'a',
        ).overrideWith((ref) async => cycleRows ?? designCycles()),
        pondsProvider.overrideWith(
          (ref) async => [
            for (final pond in designPonds)
              PondSummary(
                id: pond.id,
                name: pond.name,
                farmId: pond.farmId,
                species: Species.vannamei,
                doc: pond.active ? 87 : 0,
                cycleClosed: pond.closed,
                todayFeedKg: 0,
                latestCount: null,
                countAgeDays: null,
                estimatedBiomassKg: null,
                status: pond.active ? DataStatus.good : DataStatus.unstocked,
              ),
          ],
        ),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> selectHistoryFilter(WidgetTester tester, String filter) async {
  await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('pond-filter-$filter')).last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'History starts on All after the update, then remembers selection',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('aqualedger.pond-history.filter.v1:demo', 'blocks');
      await showHistoryDesign(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pond-list-filter')),
          matching: find.text('All'),
        ),
        findsOneWidget,
      );
      expect(find.text('3 ponds'), findsOneWidget);
      await selectHistoryFilter(tester, 'blocks');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await showHistoryDesign(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pond-list-filter')),
          matching: find.text('Blocks'),
        ),
        findsOneWidget,
      );
      expect(find.text('2 blocks'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('History filter survives reopening until manually changed', (
    tester,
  ) async {
    await PondListPreferences().saveFilter('starred');
    await showHistoryDesign(tester);
    for (final entry in {
      'blocks': ('Blocks', '2 blocks'),
      'running': ('Running', '2 ponds'),
      'ready': ('Ready', '1 pond'),
      'all': ('All', '3 ponds'),
    }.entries) {
      await selectHistoryFilter(tester, entry.key);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await showHistoryDesign(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pond-list-filter')),
          matching: find.text(entry.value.$1),
        ),
        findsOneWidget,
      );
      expect(find.text(entry.value.$2), findsOneWidget);
      expect(await PondListPreferences().loadFilter(), 'starred');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('history combines pond search and the four requested filters', (
    tester,
  ) async {
    await showHistoryDesign(tester);
    expect(tester.widget<AppBar>(find.byType(AppBar)).backgroundColor, isNull);
    expect(
      Theme.of(tester.element(find.byType(AppBar))).appBarTheme.backgroundColor,
      AquaColors.background,
    );
    expect(find.text('3 ponds'), findsOneWidget);
    expect(find.text('Kaveri Farm'), findsNothing);
    expect(find.text('Coastal Farm'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
    await tester.pumpAndSettle();
    for (final filter in ['all', 'blocks', 'running', 'ready']) {
      expect(find.byKey(ValueKey('pond-filter-$filter')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('pond-filter-starred')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('pond-filter-ready')));
    await tester.pumpAndSettle();
    expect(find.text('Pond A2'), findsOneWidget);
    expect(find.text('Pond A1'), findsNothing);
    expect(find.text('1 pond'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('pond-history-search')),
      'Pond B1',
    );
    await tester.pumpAndSettle();
    expect(find.text('No matching ponds'), findsOneWidget);
    await selectHistoryFilter(tester, 'running');
    expect(find.byKey(const ValueKey('pond-card-c')), findsOneWidget);
    expect(find.text('Pond A1'), findsNothing);
    expect(find.text('1 pond'), findsOneWidget);
  });

  testWidgets('history blocks keep membership, tabs and cycle navigation', (
    tester,
  ) async {
    await showHistoryDesign(tester);
    await selectHistoryFilter(tester, 'blocks');
    expect(find.text('2 blocks'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('pond-history-search')),
      'Pond A2',
    );
    await tester.pumpAndSettle();
    expect(find.text('1 block'), findsOneWidget);
    expect(find.text('North block'), findsOneWidget);
    expect(find.text('Coastal block'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('pond-block-north')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('North block'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('pond-card-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('pond-card-b')), findsOneWidget);
    expect(find.byKey(const ValueKey('pond-card-c')), findsNothing);
    await tester.ensureVisible(
      find.byKey(const ValueKey('block-filter-ready')),
    );
    await tester.tap(find.byKey(const ValueKey('block-filter-ready')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pond-card-b')), findsOneWidget);
    expect(find.byKey(const ValueKey('pond-card-a')), findsNothing);
    expect(find.text('1 pond'), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('block-pond-tabs')),
      const Offset(300, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('No ponds in preparation'), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('block-pond-tabs')),
      const Offset(300, 0),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pond-card-a')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pond-history-pond-a')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pond-cycle-current')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('North block'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('pond-card-a')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('North block'), findsOneWidget);
    expect(find.text('1 block'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('pond-history-search')))
          .controller!
          .text,
      'Pond A2',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'timeline keeps yearly numbers and real harvest dates when filtering',
    (tester) async {
      await showHistoryDesign(tester, cycles: true);
      expect(
        tester.widget<AppBar>(find.byType(AppBar)).backgroundColor,
        isNull,
      );
      expect(
        find.byKey(const ValueKey('pond-cycle-status-filter')),
        findsNothing,
      );
      expect(find.text('Cycle 3'), findsNothing);
      expect(find.text('Cycle 2'), findsOneWidget);
      expect(find.text('Cycle 1'), findsNWidgets(2));
      expect(find.text('10 May 2026'), findsOneWidget);
      await tester.tap(find.text('All years'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2025').last);
      await tester.pumpAndSettle();
      expect(find.text('Cycle 1'), findsOneWidget);
      expect(find.text('Cycle 2'), findsNothing);
      expect(find.text('Not recorded'), findsOneWidget);
      expect(find.text('2 Oct 2025'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'stocking year owns cross-year harvests and total spans all years',
    (tester) async {
      final december = PondCycle.fromRow({
        'id': 'december',
        'cycle_number': 40,
        'stocking_date': '2025-12-04',
        'harvest_date': '2026-02-08',
        'closed_at': '2026-02-09',
      });
      final march = PondCycle.fromRow({
        'id': 'march',
        'cycle_number': 41,
        'stocking_date': '2026-03-01',
        'harvest_date': '2026-06-01',
        'closed_at': '2026-06-02',
      });
      final august = PondCycle.fromRow({
        'id': 'august',
        'cycle_number': 42,
        'stocking_date': '2026-08-01',
      });
      await showHistoryDesign(
        tester,
        cycles: true,
        cycleRows: [august, december, march],
      );
      expect(find.text('Total cycles: 3'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pond-cycle-august')),
          matching: find.text('Cycle 2'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('All years'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2025').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pond-cycle-december')), findsOneWidget);
      expect(find.text('Cycle 1'), findsOneWidget);
      expect(find.text('4 Dec 2025'), findsOneWidget);
      expect(find.text('8 Feb 2026'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-cycle-march')), findsNothing);
      expect(find.text('Total cycles: 3'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pond-cycle-year-2025')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026').last);
      await tester.pumpAndSettle();
      expect(find.text('Cycle 2'), findsOneWidget);
      expect(find.text('Cycle 1'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-cycle-august')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-cycle-march')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pond-cycle-year-2026')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All years').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pond-cycle-december')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-cycle-march')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-cycle-august')), findsOneWidget);
      expect(find.text('Total cycles: 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final cycles in [false, true]) {
    testWidgets(
      'lighter option A ${cycles ? 'cycles' : 'ponds'} fits 320px with large text',
      (tester) async {
        await showHistoryDesign(tester, cycles: cycles, width: 320, scale: 1.6);
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -650));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
