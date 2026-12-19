import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/farmer_dashboard_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _totals = FarmOverviewTotals(
  pondCount: 2,
  biomassKg: 2122.6,
  feedKg: 3184,
  survivalPercent: 89.1,
  runningValueRupees: 870266,
  valuedPondCount: 2,
);
const _tools = [
  ('Ponds', '/farmer/ponds'),
  ('Store', '/farmer/inventory'),
  ('Pond History', '/farmer/pond-history'),
  ('Reports', '/farmer/reports'),
  ('Hatcheries', '/farmer/hatcheries'),
  ('Prices', '/farmer/today-prices'),
  ('News', '/farmer/news'),
  ('Calculator', '/farmer/calculator'),
];
bool _fontsReady = false;

Future<void> _fonts(WidgetTester t) async {
  if (_fontsReady) return;
  await t.runAsync(() async {
    for (final (family, files) in [
      ('Manrope', ['assets/fonts/Manrope-Variable.ttf']),
      ('Noto Sans Telugu', ['assets/fonts/NotoSansTelugu-Bold.ttf']),
      (
        'Noto Sans',
        ['assets/fonts/NotoSans-Regular.ttf', 'assets/fonts/NotoSans-Bold.ttf'],
      ),
      (
        'MaterialIcons',
        [
          '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        ],
      ),
    ]) {
      final loader = FontLoader(family);
      for (final path in files) {
        loader.addFont(
          Future.value(ByteData.sublistView(await File(path).readAsBytes())),
        );
      }
      await loader.load();
    }
  });
  _fontsReady = true;
}

Future<GlobalKey> _mount(
  WidgetTester t, {
  Size size = const Size(390, 844),
  double scale = 1,
  FarmOverviewTotals totals = _totals,
  Future<FarmOverviewTotals> Function()? load,
  GoRouter? router,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await _fonts(t);
  final boundary = GlobalKey();
  Widget builder(BuildContext context, Widget? child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(scale),
      padding: const EdgeInsets.only(top: 24, bottom: 24),
      viewPadding: const EdgeInsets.only(top: 24, bottom: 24),
    ),
    child: child!,
  );
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        farmerIdentityProvider.overrideWith(
          (ref) async =>
              const FarmerIdentity(name: 'Kumar', farmName: 'Blue Pond Farm'),
        ),
        farmOverviewProvider.overrideWith(
          (ref) async => load == null ? totals : await load(),
        ),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: router == null
            ? MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AquaTheme.light,
                builder: builder,
                home: const FarmerHomeScreen(),
              )
            : MaterialApp.router(
                debugShowCheckedModeBanner: false,
                theme: AquaTheme.light,
                builder: builder,
                routerConfig: router,
              ),
      ),
    ),
  );
  await t.pumpAndSettle();
  await t.runAsync(
    () => Future.wait([
      precacheImage(
        const AssetImage('assets/images/harvest-support-hero.webp'),
        t.element(find.byType(FarmerHomeScreen)),
      ),
      precacheImage(
        const AssetImage('assets/images/moon-albedo-nasa.jpg'),
        t.element(find.byType(FarmerHomeScreen)),
      ),
    ]),
  );
  await t.pumpAndSettle();
  return boundary;
}

Future<void> _capture(WidgetTester t, GlobalKey key, String name) async {
  if (Platform.environment['BLUETRACE_CAPTURE_COMPACT_HOME'] != '1') return;
  await t.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final folder = Directory(
      Platform.environment['BLUETRACE_HOME_CAPTURE_DIR'] ??
          '../../preview/home-navigation-implemented-20261207',
    );
    folder.createSync(recursive: true);
    await File(
      '${folder.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> _revealHarvestBanner(WidgetTester t) async {
  final banner = find.byKey(const ValueKey('home-harvest-banner'));
  final navigation = t.getRect(find.byType(NavigationBar));
  final header = t.getRect(find.byKey(const ValueKey('home-fixed-header')));
  final needed = t.getRect(banner).bottom - navigation.top + 4;
  if (needed > 0) {
    final scroll = t.state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(const ValueKey('compact-home-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    scroll.position.jumpTo(
      (scroll.position.pixels + needed)
          .clamp(0.0, scroll.position.maxScrollExtent)
          .toDouble(),
    );
    await t.pumpAndSettle();
  }
  expect(t.getRect(find.byType(NavigationBar)), navigation);
  expect(t.getRect(find.byKey(const ValueKey('home-fixed-header'))), header);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final (size, scale) in [
    (const Size(390, 844), 1.0),
    (const Size(320, 740), 1.0),
    (const Size(320, 740), 2.0),
    (const Size(844, 390), 1.0),
  ]) {
    testWidgets('header stays fixed while Home scrolls at $size / $scale', (
      t,
    ) async {
      final boundary = await _mount(t, size: size, scale: scale);
      final header = find.byKey(const ValueKey('home-fixed-header'));
      final list = find.byKey(const ValueKey('compact-home-scroll'));
      final scroll = find.descendant(
        of: list,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      final headerBefore = t.getRect(header);
      final navigationBefore = t.getRect(find.byType(NavigationBar));
      expect(t.getTopLeft(list).dy, headerBefore.bottom);
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('home-contact-footer')),
        250,
        scrollable: scroll,
      );
      await t.drag(scroll, const Offset(0, -600));
      await t.pumpAndSettle();
      expect(t.state<ScrollableState>(scroll).position.pixels, greaterThan(0));
      expect(t.getRect(header), headerBefore);
      expect(t.getRect(find.byType(NavigationBar)), navigationBefore);
      expect(
        find.byKey(const ValueKey('home-notifications')).hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Blue Pond Farm').hitTestable(), findsOneWidget);
      expect(
        find.byKey(const ValueKey('farm-overview-card')).hitTestable(),
        findsNothing,
      );
      expect(find.text('Made with').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      await _capture(
        t,
        boundary,
        'fixed-header-bottom-${size.width.toInt()}-${size.height.toInt()}-$scale',
      );
      await t.drag(scroll, const Offset(0, 4000));
      await t.pumpAndSettle();
      expect(t.state<ScrollableState>(scroll).position.pixels, 0);
      expect(t.getRect(header), headerBefore);
      expect(
        t.getTopLeft(find.byKey(const ValueKey('farm-overview-card'))).dy,
        closeTo(headerBefore.bottom, .1),
      );
      expect(t.takeException(), isNull);
    });
  }

  for (final size in [
    const Size(390, 844),
    const Size(360, 800),
    const Size(320, 740),
  ]) {
    testWidgets(
      'approved white cards, two tool rows and taller banner remain accessible at $size',
      (t) async {
        final key = await _mount(t, size: size);
        final overview = find.byKey(const ValueKey('farm-overview-card'));
        expect(t.getSize(overview).height, lessThan(235));
        for (final label in [
          'Estimated biomass',
          'Total feed',
          'Estimated survival',
          'Est. farm value',
        ]) {
          final card = t.widget<Material>(
            find.byKey(ValueKey('home-metric-$label')),
          );
          expect(card.color, Colors.white);
        }
        final positions = _tools
            .map(
              (tool) =>
                  t.getTopLeft(find.byKey(ValueKey('home-tool-${tool.$1}'))),
            )
            .toList();
        for (var i = 0; i < 8; i++) {
          expect(positions[i].dy, closeTo(positions[i < 4 ? 0 : 4].dy, .1));
          if (i % 4 > 0) {
            expect(positions[i].dx, greaterThan(positions[i - 1].dx));
          }
          expect(
            find.byKey(ValueKey('home-tool-${_tools[i].$1}')).hitTestable(),
            findsOneWidget,
          );
        }
        expect(positions[4].dy, greaterThan(positions[0].dy));
        expect(
          find.byKey(const ValueKey('farmer-home-shortcut-indicator')),
          findsNothing,
        );
        await _revealHarvestBanner(t);
        final banner = t.getRect(
          find.byKey(const ValueKey('home-harvest-banner')),
        );
        final nav = t.getRect(find.byType(NavigationBar));
        expect(
          banner.bottom,
          lessThanOrEqualTo(nav.top - 4),
          reason:
              'The taller banner must scroll above navigation: $banner / $nav',
        );
        if (size.width == 390) expect(banner.height, 112);
        for (final text in [
          'Best harvest price',
          'Get help finding a buyer.',
          'Explore support',
        ]) {
          final rect = t.getRect(find.text(text));
          expect(rect.top, greaterThanOrEqualTo(banner.top));
          expect(rect.bottom, lessThanOrEqualTo(banner.bottom));
        }
        expect(t.takeException(), isNull);
        await _capture(t, key, 'home-${size.width.toInt()}');
      },
    );
  }

  testWidgets('running farm value stays accurate without opening a popup', (
    t,
  ) async {
    await _mount(
      t,
      totals: const FarmOverviewTotals(
        pondCount: 10,
        biomassKg: 400,
        feedKg: 1250,
        survivalPercent: 34,
        runningValueRupees: 87500,
        valuedPondCount: 5,
        above200PondCount: 5,
      ),
    );
    expect(find.text('400.0 kg'), findsOneWidget);
    expect(find.text('1,250 kg'), findsOneWidget);
    expect(find.text('34.0%'), findsOneWidget);
    expect(find.text('₹87,500'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('home-metric-Est. farm value')));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Estimated farm value'), findsNothing);
    expect(find.byIcon(Icons.info_outline_rounded), findsNothing);
    expect(
      find.byTooltip(
        '5 of 10 running ponds valued. Only ponds at or below 200 count are included.',
      ),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  for (final size in [
    (width: 390.0, scale: 1.0),
    (width: 320.0, scale: 1.0),
    (width: 320.0, scale: 1.5),
  ]) {
    testWidgets('partial farm value and coverage stay visible at $size', (
      t,
    ) async {
      final totals = FarmOverviewTotals.fromInputs(
        [
          const RunningFarmPondData(
            pondId: 'doc-47',
            cropId: 'crop-47',
            species: Species.vannamei,
            count: 100,
            biomassKg: 100,
            population: 8000,
            availablePl: 10000,
            survivalPercent: 80,
            feedKg: 60,
            feedComplete: true,
            canViewValue: true,
          ),
          const RunningFarmPondData(
            pondId: 'doc-0',
            cropId: 'crop-0',
            species: Species.vannamei,
            count: null,
            biomassKg: 2,
            population: 9500,
            availablePl: 10000,
            survivalPercent: 95,
            feedKg: 0,
            feedComplete: true,
            canViewValue: true,
          ),
        ],
        prices: [
          const ReferencePrice(
            species: Species.vannamei,
            count: 100,
            pricePerKg: 280,
            market: 'India',
          ),
        ],
      );
      final key = await _mount(
        t,
        size: Size(size.width, 844),
        scale: size.scale,
        totals: totals,
      );
      expect(find.text('₹28,000'), findsOneWidget);
      expect(find.text('1 of 2 running ponds valued'), findsOneWidget);
      final coverage = find.byKey(const ValueKey('farm-value-coverage'));
      final overview = t.getRect(
        find.byKey(const ValueKey('farm-overview-card')),
      );
      final line = t.getRect(coverage);
      expect(line.left, greaterThanOrEqualTo(overview.left));
      expect(line.right, lessThanOrEqualTo(overview.right));
      expect(line.bottom, lessThanOrEqualTo(overview.bottom));
      await _capture(
        t,
        key,
        'partial-${size.width.toInt()}-scale-${size.scale}',
      );
      await t.tap(find.byKey(const ValueKey('home-metric-Est. farm value')));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  for (final size in [
    const Size(390, 844),
    const Size(360, 800),
    const Size(320, 740),
  ]) {
    for (final failed in [false, true]) {
      testWidgets(
        'taller banner remains accessible at $size with ${failed ? 'failed' : 'retained'} totals',
        (t) async {
          final key = await _mount(
            t,
            size: size,
            totals: const FarmOverviewTotals(
              pondCount: 2,
              biomassKg: null,
              feedKg: null,
              survivalPercent: null,
              runningValueRupees: null,
              hasRetainedEstimates: true,
            ),
            load: failed ? () async => throw StateError('unavailable') : null,
          );
          await _revealHarvestBanner(t);
          final banner = t.getRect(
            find.byKey(const ValueKey('home-harvest-banner')),
          );
          final nav = t.getRect(find.byType(NavigationBar));
          expect(banner.bottom, lessThanOrEqualTo(nav.top - 4));
          expect(find.text('Explore support').hitTestable(), findsOneWidget);
          for (final text in [
            'Best harvest price',
            'Get help finding a buyer.',
            'Explore support',
          ]) {
            final rect = t.getRect(find.text(text));
            expect(banner.contains(rect.topLeft), isTrue);
            expect(banner.contains(rect.bottomRight), isTrue);
          }
          expect(t.takeException(), isNull);
          if (failed && size.width == 390) {
            await _capture(t, key, 'home-failed');
          }
        },
      );
    }
  }

  testWidgets('missing and retained estimates are not displayed as zero', (
    t,
  ) async {
    final key = await _mount(
      t,
      totals: const FarmOverviewTotals(
        pondCount: 2,
        biomassKg: null,
        feedKg: null,
        survivalPercent: null,
        runningValueRupees: null,
        hasRetainedEstimates: true,
      ),
    );
    expect(find.text('—'), findsNWidgets(4));
    expect(find.textContaining('Retained'), findsOneWidget);
    expect(find.byTooltip('Awaiting count, biomass or price'), findsOneWidget);
    expect(find.byTooltip('Awaiting feed totals'), findsOneWidget);
    expect(find.byTooltip('Awaiting pond estimates'), findsNWidgets(2));
    expect(find.text('₹0'), findsNothing);
    await _capture(t, key, 'home-retained-unavailable');
    await t.tap(find.byKey(const ValueKey('home-metric-Est. farm value')));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Value unavailable'), findsNothing);
    expect(find.text('—'), findsNWidgets(4));
    expect(t.takeException(), isNull);
  });

  testWidgets('no eligible ponds retains the genuine zero without a popup', (
    t,
  ) async {
    await _mount(
      t,
      totals: const FarmOverviewTotals(
        pondCount: 5,
        biomassKg: 100,
        feedKg: 250,
        survivalPercent: 80,
        runningValueRupees: 0,
        above200PondCount: 5,
      ),
    );
    expect(find.text('₹0'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('home-metric-Est. farm value')));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('No eligible ponds'), findsNothing);
    expect(find.text('₹0'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('loading keeps four placeholder cards', (t) async {
    final pending = Completer<FarmOverviewTotals>();
    await _mount(t, load: () => pending.future);
    expect(find.text('…'), findsNWidgets(4));
    expect(find.text('Updating…'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('failed totals can be retried without fabricated values', (
    t,
  ) async {
    var attempts = 0;
    await _mount(
      t,
      load: () async {
        if (++attempts == 1) throw StateError('offline');
        return _totals;
      },
    );
    expect(find.text('—'), findsNWidgets(4));
    await t.tap(find.text('Load failed · Retry'));
    await t.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('₹8,70,266'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('pull to refresh reloads the running overview', (t) async {
    var loads = 0;
    await _mount(
      t,
      load: () async {
        loads++;
        return _totals;
      },
    );
    await t.drag(
      find.byKey(const ValueKey('compact-home-scroll')),
      const Offset(0, 350),
    );
    await t.pumpAndSettle();
    expect(loads, greaterThanOrEqualTo(2));
    expect(t.takeException(), isNull);
  });

  for (final tool in [
    ..._tools,
    ('Harvest Support', '/farmer/harvest-support'),
  ]) {
    testWidgets('${tool.$1} opens the existing destination', (t) async {
      final router = GoRouter(
        initialLocation: '/farmer/home',
        routes: [
          GoRoute(
            path: '/farmer/home',
            builder: (_, _) => const FarmerHomeScreen(),
          ),
          GoRoute(
            path: tool.$2,
            builder: (_, _) => Scaffold(body: Text('Destination: ${tool.$1}')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await _mount(t, router: router);
      final target = tool.$1 == 'Harvest Support'
          ? find.byKey(const ValueKey('home-harvest-banner'))
          : find.byKey(ValueKey('home-tool-${tool.$1}'));
      await t.tap(target);
      await t.pumpAndSettle();
      expect(router.state.uri.path, tool.$2);
      expect(find.text('Destination: ${tool.$1}'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  for (final entry in [
    (const Size(320, 740), 1.5),
    (const Size(390, 844), 2.0),
    (const Size(768, 1024), 1.0),
  ]) {
    testWidgets(
      'long values, larger text and tablet remain scrollable ${entry.$1} / ${entry.$2}',
      (t) async {
        final key = await _mount(
          t,
          size: entry.$1,
          scale: entry.$2,
          totals: const FarmOverviewTotals(
            pondCount: 10,
            biomassKg: 1234567.8,
            feedKg: 9876543.2,
            survivalPercent: 89.6,
            runningValueRupees: 987654321,
            valuedPondCount: 5,
            hasRetainedEstimates: true,
          ),
        );
        expect(find.text('₹98,76,54,321'), findsOneWidget);
        await _capture(
          t,
          key,
          'home-${entry.$1.width.toInt()}-scale-${entry.$2}',
        );
        await t.scrollUntilVisible(
          find.text('Explore support'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        expect(find.text('Explore support').hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
}
