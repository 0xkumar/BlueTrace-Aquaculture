import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/app.dart';
import 'package:aqualedger_mobile/app/router.dart';
import 'package:aqualedger_mobile/core/data/farmer_dashboard_repository.dart';
import 'package:aqualedger_mobile/core/data/farm_activity_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_home_destinations.dart';
import 'package:aqualedger_mobile/features/farmer/farm_activity_screen.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/today_prices_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/farm_activity.dart';

final _boundary = GlobalKey();
bool _fontsLoaded = false;

Future<void> _capture(WidgetTester tester, String name) async {
  if (Platform.environment['BLUETRACE_CAPTURE_FARM_ACTIVITY'] != '1') return;
  await tester.runAsync(() async {
    final boundary =
        _boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final path = Directory(
      '${Platform.environment['BLUETRACE_FARM_ACTIVITY_CAPTURE_DIR'] ?? '../../preview/farm-activity-implemented'}/navigation',
    );
    path.createSync(recursive: true);
    await File(
      '${path.path}/$name.png',
    ).writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> _home(
  WidgetTester tester, {
  List<FarmChoice> farms = const [],
  FarmActivityRepository? activity,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
  tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);
  if (!_fontsLoaded &&
      Platform.environment['BLUETRACE_CAPTURE_FARM_ACTIVITY'] == '1') {
    await tester.runAsync(() async {
      for (final (family, files) in [
        ('Manrope', ['assets/fonts/Manrope-Variable.ttf']),
        (
          'Noto Sans',
          [
            'assets/fonts/NotoSans-Regular.ttf',
            'assets/fonts/NotoSans-Bold.ttf',
          ],
        ),
        (
          'MaterialIcons',
          [
            '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
          ],
        ),
      ]) {
        final loader = FontLoader(family);
        for (final file in files) {
          loader.addFont(
            Future.value(ByteData.sublistView(await File(file).readAsBytes())),
          );
        }
        await loader.load();
      }
    });
    _fontsLoaded = true;
  }
  appRouter.go('/farmer/home');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        farmerIdentityProvider.overrideWith(
          (ref) async =>
              const FarmerIdentity(name: 'Kumar', farmName: 'Test Farm'),
        ),
        farmOverviewProvider.overrideWith(
          (ref) async => const FarmOverviewTotals(
            pondCount: 0,
            biomassKg: null,
            feedKg: 0,
            survivalPercent: null,
            runningValueRupees: null,
          ),
        ),
        seedFarmsProvider.overrideWith((ref) async => farms),
        if (activity != null)
          farmActivityRepositoryProvider.overrideWithValue(activity),
      ],
      child: RepaintBoundary(key: _boundary, child: const AquaLedgerApp()),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _navLabel(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'home has Prices in the former guide position and Activity in the second tab',
    (tester) async {
      await _home(tester);
      for (final label in ['Prices', 'News', 'Hatcheries']) {
        expect(find.byKey(ValueKey('home-tool-$label')), findsOneWidget);
      }
      for (final label in ['Today prices', 'Pond insights', 'PL purchases']) {
        expect(find.byKey(ValueKey('home-tool-$label')), findsNothing);
      }
      final tools = ['Ponds', 'Store', 'Pond History', 'Reports'];
      final positions = [
        for (final label in tools)
          tester.getTopLeft(find.byKey(ValueKey('home-tool-$label'))),
      ];
      expect(positions.map((point) => point.dy).toSet(), hasLength(1));
      for (var i = 1; i < positions.length; i++) {
        expect(positions[i].dx, greaterThan(positions[i - 1].dx));
      }
      final prices = tester.getTopLeft(
        find.byKey(const ValueKey('home-tool-Prices')),
      );
      expect(prices.dx, positions[1].dx);
      expect(prices.dy, greaterThan(positions[1].dy));
      expect(_navLabel('Activity'), findsOneWidget);
      expect(_navLabel('Store'), findsNothing);
      expect(find.text('Farm Guide'), findsNothing);
      expect(find.byKey(const ValueKey('home-tool-Farm Guide')), findsNothing);
      expect(find.byKey(const ValueKey('home-hatcheries-link')), findsNothing);
      expect(find.text('Hatcheries & seed'), findsNothing);
      await _capture(tester, 'home-390');
      final bell = find.byKey(const ValueKey('home-notifications'));
      final button = tester.widget<IconButton>(bell);
      expect((button.icon as Icon).size, 22);
      expect(button.tooltip, 'Notifications');
      expect(tester.getSize(bell).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(bell).height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Activity tab opens the combined feed and returns Home', (
    tester,
  ) async {
    await _home(
      tester,
      farms: const [FarmChoice('farm', 'Lakshmi Aqua Farm')],
      activity: FarmActivityRepository(
        ponds: FarmPonds([farmPond('nav-feed', 1)]),
        store: FarmStore([farmStore('nav-purchase', 2)]),
      ),
    );
    await tester.tap(_navLabel('Activity'));
    await tester.pumpAndSettle();
    expect(appRouter.state.uri.path, '/farmer/farm-activity');
    expect(find.byType(FarmActivityScreen), findsOneWidget);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Activity')),
      findsOneWidget,
    );
    expect(find.text('Farm Activity'), findsNothing);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );
    expect(
      find.byKey(const ValueKey('farm-activity-ponds:nav-feed')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('farm-activity-store:nav-purchase')),
      findsOneWidget,
    );
    await _capture(tester, 'farm-activity-390');
    await tester.tap(_navLabel('Home'));
    await tester.pumpAndSettle();
    expect(appRouter.state.uri.path, '/farmer/home');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Store tool opens inventory and Back returns Home', (
    tester,
  ) async {
    await _home(tester);
    await tester.tap(find.byKey(const ValueKey('home-tool-Store')));
    await tester.pumpAndSettle();
    expect(appRouter.state.uri.path, '/farmer/inventory');
    expect(find.byType(InventoryScreen), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    expect(_navLabel('Activity'), findsOneWidget);
    expect(_navLabel('Store'), findsNothing);
    await _capture(tester, 'store-390');
    appRouter.pop();
    await tester.pumpAndSettle();
    expect(appRouter.state.uri.path, '/farmer/home');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Prices tool opens Today Prices and Back returns Home', (
    tester,
  ) async {
    await _home(tester);
    await tester.tap(find.byKey(const ValueKey('home-tool-Prices')));
    await tester.pumpAndSettle();
    expect(appRouter.state.uri.path, '/farmer/today-prices');
    expect(find.byType(TodayPricesScreen), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    await _capture(tester, 'prices-tool-390');
    appRouter.pop();
    await tester.pumpAndSettle();
    expect(appRouter.state.uri.path, '/farmer/home');
    expect(tester.takeException(), isNull);
  });

  for (final (title, path, key) in [
    ('Hatcheries', '/farmer/hatcheries', 'home-tool-Hatcheries'),
    ('News', '/farmer/news', 'home-tool-News'),
    ('Notifications', '/farmer/notifications', 'home-notifications'),
  ]) {
    testWidgets('$title opens its reserved destination and Back returns Home', (
      tester,
    ) async {
      await _home(tester);
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      expect(appRouter.state.uri.path, path);
      final screen = tester.widget<FarmerHomePlaceholderScreen>(
        find.byType(FarmerHomePlaceholderScreen),
      );
      expect(screen.title, title);
      if (title == 'Hatcheries') {
        expect(screen.message, isNull);
        expect(find.byType(TextField), findsNothing);
        expect(find.byType(FilledButton), findsNothing);
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).body,
          isA<SizedBox>(),
        );
      } else {
        expect(
          find.text('$title ${title == 'News' ? 'is' : 'are'} coming soon.'),
          findsOneWidget,
        );
      }
      await _capture(tester, '${title.toLowerCase()}-390');
      appRouter.pop();
      await tester.pumpAndSettle();
      expect(appRouter.state.uri.path, '/farmer/home');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Quick Input still opens the sheet and Profile remains accessible',
    (tester) async {
      await _home(tester);
      await tester.tap(_navLabel('Quick Input'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(appRouter.state.uri.path, '/farmer/home');
      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await tester.pumpAndSettle();
      await tester.tap(_navLabel('Profile'));
      await tester.pumpAndSettle();
      expect(appRouter.state.uri.path, '/farmer/profile');
      expect(find.text('Your account and farm preferences.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
