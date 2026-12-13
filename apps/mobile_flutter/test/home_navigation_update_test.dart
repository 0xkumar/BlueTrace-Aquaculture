import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/app.dart';
import 'package:aqualedger_mobile/app/router.dart';
import 'package:aqualedger_mobile/core/data/farmer_dashboard_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_home_destinations.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _boundary = GlobalKey();
bool _fontsLoaded = false;

Future<void> _capture(WidgetTester tester, String name) async {
  if (Platform.environment['BLUETRACE_CAPTURE_COMPACT_HOME'] != '1') return;
  await tester.runAsync(() async {
    final boundary =
        _boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final path = Directory(
      '../../preview/home-navigation-implemented-20261207',
    );
    path.createSync(recursive: true);
    await File(
      '${path.path}/$name.png',
    ).writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> _home(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
  tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);
  if (!_fontsLoaded &&
      Platform.environment['BLUETRACE_CAPTURE_COMPACT_HOME'] == '1') {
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
        seedFarmsProvider.overrideWith((ref) async => const <FarmChoice>[]),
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
    'home has the requested tools, Store tab and small accessible bell',
    (tester) async {
      await _home(tester);
      for (final label in ['Farm Guide', 'News', 'Hatcheries']) {
        expect(find.byKey(ValueKey('home-tool-$label')), findsOneWidget);
      }
      for (final label in ['Store', 'Pond insights', 'PL purchases']) {
        expect(find.byKey(ValueKey('home-tool-$label')), findsNothing);
      }
      expect(_navLabel('Store'), findsOneWidget);
      expect(_navLabel('Farm Guide'), findsNothing);
      expect(find.byKey(const ValueKey('home-hatcheries-link')), findsNothing);
      expect(find.text('Hatcheries & seed'), findsNothing);
      final bell = find.byKey(const ValueKey('home-notifications'));
      final button = tester.widget<IconButton>(bell);
      expect((button.icon as Icon).size, 22);
      expect(button.tooltip, 'Notifications');
      expect(tester.getSize(bell).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(bell).height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Store tab opens the existing inventory with Store selected and returns Home',
    (tester) async {
      await _home(tester);
      await tester.tap(_navLabel('Store'));
      await tester.pumpAndSettle();
      expect(appRouter.state.uri.path, '/farmer/inventory');
      expect(find.byType(InventoryScreen), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      await _capture(tester, 'store-390');
      await tester.tap(_navLabel('Home'));
      await tester.pumpAndSettle();
      expect(appRouter.state.uri.path, '/farmer/home');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Farm Guide tool opens the sourced guides and Back returns Home',
    (tester) async {
      await _home(tester);
      await tester.tap(find.byKey(const ValueKey('home-tool-Farm Guide')));
      await tester.pumpAndSettle();
      expect(appRouter.state.uri.path, '/farmer/events-safety');
      expect(find.text('Prepare the pond before stocking'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      await _capture(tester, 'farm-guide-390');
      appRouter.pop();
      await tester.pumpAndSettle();
      expect(appRouter.state.uri.path, '/farmer/home');
      expect(tester.takeException(), isNull);
    },
  );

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
