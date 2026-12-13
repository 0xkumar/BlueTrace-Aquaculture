import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/widgets/page_navigation.dart';
import 'package:aqualedger_mobile/features/farmer/harvest_contact.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<void> _open(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double scale = 1,
  GlobalKey? boundary,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: '/farmer/harvest-support',
    routes: [
      GoRoute(
        path: '/farmer/harvest-support',
        builder: (_, _) => const PageNavigation(
          path: '/farmer/harvest-support',
          child: HarvestContactScreen(),
        ),
      ),
      GoRoute(
        path: '/farmer/today-prices',
        builder: (_, _) =>
            const Scaffold(body: Text('Daily price destination')),
      ),
      GoRoute(
        path: '/farmer/home',
        builder: (_, _) =>
            const Scaffold(body: Text('Farmer home destination')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: AquaTheme.light,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _fonts(WidgetTester tester) => tester.runAsync(() async {
  final font = FontLoader('Noto Sans');
  for (final weight in ['Regular', 'Bold']) {
    font.addFont(
      Future.value(
        ByteData.sublistView(
          await File(
            '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
          ).readAsBytes(),
        ),
      ),
    );
  }
  await font.load();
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

void main() {
  const capture = bool.fromEnvironment('BLUETRACE_CAPTURE_HARVEST_SUPPORT');
  for (final scene in [
    (name: 'open-list', size: const Size(390, 844), scale: 1.0),
    (name: 'open-list-large-text', size: const Size(320, 640), scale: 1.5),
  ]) {
    testWidgets('${scene.name}: call stays visible and content is reachable', (
      tester,
    ) async {
      if (capture) await _fonts(tester);
      final boundary = GlobalKey();
      await _open(
        tester,
        size: scene.size,
        scale: scene.scale,
        boundary: boundary,
      );
      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/images/harvest-support-hero.webp'),
          tester.element(find.byType(HarvestContactScreen)),
        ),
      );
      await tester.pumpAndSettle();
      final call = find.byKey(const ValueKey('harvest-call-blue-trace'));
      final market = find.byKey(const ValueKey('harvest-market-prices'));
      final initialCallPosition = tester.getTopLeft(call);
      final initialMarketPosition = tester.getTopLeft(market);
      expect(market.hitTestable(), findsOneWidget);
      expect(
        tester.getBottomLeft(market).dy,
        lessThanOrEqualTo(initialCallPosition.dy),
      );
      expect(find.text('+91 99127 44675'), findsNothing);
      final labels = [
        'Best Market Price',
        'Farmer First Approach',
        'Spot Payment',
        'Fair & Transparent Grading',
      ];
      var previous = tester.getTopLeft(find.text('We buy your shrimp.')).dy;
      for (final label in labels) {
        final top = tester.getTopLeft(find.text(label)).dy;
        expect(top, greaterThan(previous));
        previous = top;
      }
      expect(
        tester
            .getTopLeft(
              find.text('Best Price & Farmer Satisfaction is our Priority'),
            )
            .dy,
        greaterThan(previous),
      );
      expect(find.byType(Divider), findsNWidgets(3));
      expect(call.hitTestable(), findsOneWidget);
      await tester.ensureVisible(
        find.text('Best Price & Farmer Satisfaction is our Priority'),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Market Prices'));
      await tester.pumpAndSettle();
      expect(find.text('Market Prices').hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(call), initialCallPosition);
      expect(tester.getTopLeft(market), initialMarketPosition);
      expect(call.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (capture) {
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .jumpTo(0);
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final target = Directory(
            '../../preview/harvest-full-photo-implemented',
          )..createSync(recursive: true);
          await File(
            '${target.path}/${scene.name}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    });
  }

  testWidgets('market prices opens its existing route and back returns', (
    tester,
  ) async {
    await _open(tester);
    await tester.ensureVisible(find.text('Market Prices'));
    await tester.tap(find.text('Market Prices'));
    await tester.pumpAndSettle();
    expect(find.text('Daily price destination'), findsOneWidget);
    final context = tester.element(find.text('Daily price destination'));
    GoRouter.of(context).pop();
    await tester.pumpAndSettle();
    expect(find.text('We buy your shrimp.'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Farmer home destination'), findsOneWidget);
  });

  for (final result in ['opened', 'unavailable', 'error']) {
    testWidgets('call action handles $result dialler', (tester) async {
      String? launched;
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method != 'launch') return null;
        launched = (call.arguments as Map)['url'] as String;
        if (result == 'error') throw PlatformException(code: 'unavailable');
        return result == 'opened';
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      await _open(tester);
      await tester.tap(find.text('Call Buyer'));
      await tester.pumpAndSettle();
      expect(launched, 'tel:+919912744675');
      expect(
        find.text('Call +91 9912744675 from your phone.'),
        result == 'opened' ? findsNothing : findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
