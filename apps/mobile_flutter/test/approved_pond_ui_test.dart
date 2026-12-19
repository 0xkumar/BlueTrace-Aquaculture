import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/farmer_dashboard_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/quick_cycle_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

PondSummary _pond(
  String id, {
  String? name,
  String farm = 'blue',
  int doc = 0,
  int pl = 0,
  bool closed = false,
  DateTime? start,
  DataStatus status = DataStatus.unstocked,
}) => PondSummary(
  id: id,
  name: name ?? 'Pond $id',
  farmId: farm,
  species: Species.vannamei,
  doc: doc,
  purchasedPl: pl,
  todayFeedKg: 32,
  latestCount: 90,
  countAgeDays: 0,
  estimatedBiomassKg: 1300,
  status: status,
  cycleClosed: closed,
  cultureStartDate: start,
  closedAt: closed ? DateTime(2026, 10, 6) : null,
  areaSquareMeters: 8093.7128448,
);

final _ponds = [
  _pond('one', name: 'Test 1', doc: 67, pl: 250000, status: DataStatus.good),
  _pond('two', name: 'Test 2', doc: 48, pl: 200000, status: DataStatus.good),
  // A newly stocked pond and a restarted crop both stay Running at DOC 0.
  _pond('new', name: 'Test 3', pl: 100000, start: DateTime(2026, 10, 23)),
  _pond('first', name: 'Test 4'),
  _pond('closed', name: 'Pond 1', farm: 'coastal', doc: 90, closed: true),
  _pond('closed-two', name: 'Pond 2', farm: 'coastal', doc: 98, closed: true),
  _pond('unstocked', name: 'Pond 3', farm: 'coastal'),
];

Future<GoRouter> _pumpPonds(
  WidgetTester t, {
  List<PondSummary>? ponds,
  double width = 390,
  double scale = 1,
  bool insights = false,
  GlobalKey? capture,
}) async {
  t.view.physicalSize = Size(width, 1100);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: '/farmer/ponds',
    routes: [
      GoRoute(
        path: '/farmer/ponds',
        builder: (_, _) => FarmerPondsScreen(insightsOnly: insights),
      ),
      GoRoute(
        path: '/farmer/pond/:id/cycles',
        builder: (_, s) =>
            Scaffold(body: Text('Cycles ${s.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/farmer/quick-input/start-cycle',
        builder: (_, s) =>
            Scaffold(body: Text('Start ${s.uri.queryParameters['pond']}')),
      ),
      GoRoute(
        path: '/farmer/quick-input/feed',
        builder: (_, s) =>
            Scaffold(body: Text('Feed ${s.uri.queryParameters['pond']}')),
      ),
      GoRoute(
        path: '/farmer/pond/:id',
        builder: (_, s) =>
            Scaffold(body: Text('Open ${s.pathParameters['id']}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        pondsProvider.overrideWith((ref) async => ponds ?? _ponds),
        seedFarmsProvider.overrideWith(
          (ref) async => const [
            FarmChoice('blue', 'Blue Farm'),
            FarmChoice('coastal', 'Coastal Farm'),
          ],
        ),
      ],
      child: RepaintBoundary(
        key: capture,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          routerConfig: router,
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return router;
}

Future<void> _selectPondFilter(WidgetTester tester, String value) async {
  const labels = {
    'running': 'Running',
    'preparation': 'Pond Preparation',
    'all': 'All',
    'ready': 'Ready',
  };
  final visible = find.textContaining(RegExp('^${labels[value]}\u00a0'));
  if (visible.evaluate().isNotEmpty) {
    await tester.tap(visible.first);
    await tester.pumpAndSettle();
    return;
  }
  await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('pond-filter-$value')).last);
  await tester.tap(find.byKey(const ValueKey('pond-filter-apply')));
  await tester.pumpAndSettle();
}

Future<void> _loadFonts(WidgetTester t) async {
  await t.runAsync(() async {
    final fonts = FontLoader('Noto Sans');
    for (final weight in ['Regular', 'Bold']) {
      fonts.addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
            ).readAsBytes(),
          ),
        ),
      );
    }
    await fonts.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ).readAsBytes(),
          ),
        ),
      );
    await icons.load();
  });
}

Future<void> _capture(WidgetTester t, GlobalKey key, String name) async {
  expect(t.takeException(), isNull);
  await t.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject() as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('../../preview/pond-ui-implemented')
      ..createSync(recursive: true);
    await File(
      '${dir.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'aqualedger.your-ponds.filter.v1:demo': 'all',
    }),
  );

  testWidgets('All is Running plus Ready; closed and unstocked are Ready', (
    t,
  ) async {
    await _pumpPonds(t);
    expect(find.byKey(const ValueKey('pond-list-filter')), findsOneWidget);
    expect(find.text('All\u00a07'), findsOneWidget);
    expect(find.text('Closed'), findsNothing);
    expect(find.textContaining('Closed Ponds'), findsNothing);
    await _selectPondFilter(t, 'running');
    expect(find.byKey(const ValueKey('pond-card-one')), findsOneWidget);
    expect(find.byKey(const ValueKey('pond-card-new')), findsOneWidget);
    expect(find.text('DOC 0'), findsOneWidget);
    expect(find.text('Start Cycle'), findsNothing);
    expect(find.byKey(const ValueKey('pond-card-closed')), findsNothing);
    await _selectPondFilter(t, 'ready');
    expect(find.byKey(const ValueKey('pond-card-one')), findsNothing);
    expect(find.textContaining('DOC'), findsNothing);
    expect(find.text('Today feed'), findsNothing);
    expect(find.text('Open Pond'), findsWidgets);
    expect(find.byKey(const ValueKey('pond-card-closed')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('pond-cycle-history-closed')));
    await t.pumpAndSettle();
    expect(find.text('Cycles closed'), findsOneWidget);
  });

  testWidgets('search keeps the current farm visible while filtering ponds', (
    t,
  ) async {
    await _pumpPonds(t);
    await t.enterText(find.byKey(const ValueKey('pond-search')), 'Pond 1');
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('pond-list-filter')), findsOneWidget);
    expect(find.text('All\u00a01'), findsOneWidget);
    expect(find.text('Coastal Farm'), findsNothing);
    expect(find.text('Blue Farm'), findsOneWidget);
    expect(find.byKey(const ValueKey('pond-card-closed')), findsOneWidget);
    await _selectPondFilter(t, 'running');
    expect(find.text('No matching ponds'), findsOneWidget);
    await t.enterText(
      find.byKey(const ValueKey('pond-search')),
      'no such pond',
    );
    await t.pumpAndSettle();
    expect(find.text('No matching ponds'), findsOneWidget);
  });

  testWidgets('a restarted DOC 0 crop is running after a completed crop', (
    t,
  ) async {
    await _pumpPonds(
      t,
      ponds: [_pond('restart', start: DateTime(2026, 10, 23), pl: 200000)],
    );
    expect(find.byKey(const ValueKey('pond-card-restart')), findsOneWidget);
    expect(find.text('DOC 0'), findsOneWidget);
    expect(find.text('Start Cycle'), findsNothing);
    await _selectPondFilter(t, 'ready');
    expect(find.text('No ready ponds'), findsOneWidget);
  });

  testWidgets('insights chooser only includes running stocked ponds', (
    t,
  ) async {
    await _pumpPonds(t, insights: true);
    expect(find.text('Test 1'), findsOneWidget);
    expect(find.text('Test 3'), findsOneWidget);
    expect(find.text('Test 4'), findsNothing);
    expect(find.text('Pond 1'), findsNothing);
    expect(find.byKey(const ValueKey('pond-list-filter')), findsNothing);
  });

  for (final action in ['feed', 'open', 'start']) {
    testWidgets('compact pond $action action retains its route', (t) async {
      await _pumpPonds(
        t,
        ponds: action == 'start'
            ? [_pond('ready')]
            : [_pond('run', doc: 40, pl: 100000, status: DataStatus.good)],
      );
      await t.tap(
        find.text(switch (action) {
          'feed' => '+ Add feed',
          'open' => 'Open Pond',
          _ => 'Start Cycle',
        }),
      );
      await t.pumpAndSettle();
      expect(
        find.text(switch (action) {
          'feed' => 'Feed run',
          'open' => 'Open run',
          _ => 'Start ready',
        }),
        findsOneWidget,
      );
    });
  }

  testWidgets('compact pond cards fit at 360px with enlarged text', (t) async {
    await _pumpPonds(
      t,
      width: 360,
      scale: 1.5,
      ponds: [
        _pond(
          'a',
          name: 'Very long pond name for the farmer',
          doc: 100,
          pl: 200000,
          status: DataStatus.stale,
        ),
        _pond('ready'),
      ],
    );
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'Home keeps Pond History between Store and Reports and opens it',
    (t) async {
      t.view.physicalSize = const Size(390, 1100);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final router = GoRouter(
        initialLocation: '/farmer/home',
        routes: [
          GoRoute(
            path: '/farmer/home',
            builder: (_, _) => const FarmerHomeScreen(),
          ),
          GoRoute(
            path: '/farmer/pond-history',
            builder: (_, _) => const Scaffold(body: Text('All pond histories')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            farmerIdentityProvider.overrideWith(
              (ref) async =>
                  const FarmerIdentity(name: 'Kumar', farmName: 'Blue Farm'),
            ),
            farmOverviewProvider.overrideWith(
              (ref) async => const FarmOverviewTotals(
                pondCount: 7,
                biomassKg: 3900,
                feedKg: 1000,
                survivalPercent: 75,
                runningValueRupees: 85000,
                valuedPondCount: 7,
              ),
            ),
          ],
          child: MaterialApp.router(
            theme: AquaTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Pond History').hitTestable(), findsOneWidget);
      expect(
        t.getTopLeft(find.byKey(const ValueKey('home-tool-Pond History'))).dx,
        greaterThan(
          t.getTopLeft(find.byKey(const ValueKey('home-tool-Store'))).dx,
        ),
      );
      expect(
        t.getTopLeft(find.byKey(const ValueKey('home-tool-Pond History'))).dy,
        closeTo(
          t.getTopLeft(find.byKey(const ValueKey('home-tool-Store'))).dy,
          1,
        ),
      );
      await t.tap(find.text('Pond History'));
      await t.pumpAndSettle();
      expect(find.text('All pond histories'), findsOneWidget);
    },
  );

  testWidgets('Start Cycle chooser groups small outlined ready pond cards', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final rows = const [
      QuickPond({
        'id': 'first',
        'name': 'Test 1',
        'farm_id': 'blue',
        'farms': {'name': 'Blue Farm'},
        'status': 'ACTIVE',
        'area_square_meters': 9712.455,
        'purchased_pl': 0,
        'bonus_pl': 0,
      }),
      QuickPond({
        'id': 'closed',
        'name': 'Test 2',
        'farm_id': 'blue',
        'farms': {'name': 'Blue Farm'},
        'status': 'CLOSED',
        'area_square_meters': 7284.341,
        'purchased_pl': 100000,
        'bonus_pl': 0,
        'stocking_date': '2026-01-01',
      }),
      QuickPond({
        'id': 'coastal',
        'name': 'Pond 1',
        'farm_id': 'coastal',
        'farms': {'name': 'Coastal Farm'},
        'status': 'ACTIVE',
        'purchased_pl': 0,
        'bonus_pl': 0,
      }),
      QuickPond({
        'id': 'running',
        'name': 'Not Ready',
        'farm_id': 'blue',
        'farms': {'name': 'Blue Farm'},
        'status': 'ACTIVE',
        'purchased_pl': 100000,
        'bonus_pl': 0,
        'stocking_date': '2026-10-23',
      }),
    ];
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          quickPondsProvider.overrideWith((ref) async => rows),
          hatcheriesProvider.overrideWith((ref) async => []),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: QuickCycleScreen(now: () => DateTime.utc(2026, 10, 23)),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(find.text('Choose a pond'), findsOneWidget);
    expect(find.text('Blue Farm'), findsOneWidget);
    expect(find.text('Coastal Farm'), findsOneWidget);
    expect(find.text('2 ponds'), findsOneWidget);
    expect(find.text('1 pond'), findsOneWidget);
    expect(find.text('Previous cycle closed'), findsOneWidget);
    expect(find.text('2.4 acres'), findsOneWidget);
    expect(find.text('Not Ready'), findsNothing);
    final card = t.widget<Material>(
      find.byKey(const ValueKey('start-cycle-pond-first')),
    );
    final shape = card.shape! as RoundedRectangleBorder;
    expect(shape.side.color, AquaColors.line);
    expect(
      t.getSize(find.byKey(const ValueKey('start-cycle-pond-first'))).height,
      lessThan(90),
    );
    await t.tap(find.byKey(const ValueKey('start-cycle-pond-first')));
    await t.pumpAndSettle();
    expect(find.text('Total Stocking PL (Include Bonus)'), findsOneWidget);
    expect(find.text('Choose a pond'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'capture actual approved pond cards and ready filter',
    (t) async {
      await _loadFonts(t);
      final key = GlobalKey();
      await _pumpPonds(t, capture: key);
      await _capture(t, key, 'your-ponds-all');
      await _selectPondFilter(t, 'ready');
      await _capture(t, key, 'your-ponds-ready');
    },
    skip: Platform.environment['BLUETRACE_CAPTURE_APPROVED_PONDS'] != '1',
  );

  testWidgets(
    'capture actual approved Start Cycle chooser',
    (t) async {
      await _loadFonts(t);
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final key = GlobalKey();
      final rows = [
        for (final farm in ['Blue Farm', 'Coastal Farm'])
          for (var i = 1; i <= 2; i++)
            QuickPond({
              'id': '$farm-$i',
              'name': farm == 'Blue Farm' ? 'Test $i' : 'Pond $i',
              'farm_id': farm,
              'farms': {'name': farm},
              'status': i == 2 ? 'CLOSED' : 'ACTIVE',
              'area_square_meters': i == 1 ? 9712.455 : 7284.341,
              'purchased_pl': 0,
              'bonus_pl': 0,
            }),
      ];
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            quickPondsProvider.overrideWith((ref) async => rows),
            hatcheriesProvider.overrideWith((ref) async => []),
          ],
          child: RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AquaTheme.light,
              home: QuickCycleScreen(now: () => DateTime.utc(2026, 10, 23)),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await _capture(t, key, 'start-cycle-pond-selection');
    },
    skip: Platform.environment['BLUETRACE_CAPTURE_APPROVED_PONDS'] != '1',
  );
}
