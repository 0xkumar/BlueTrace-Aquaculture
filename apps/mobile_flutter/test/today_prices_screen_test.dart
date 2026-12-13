import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/farmer_dashboard_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/today_prices_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_test/flutter_test.dart';

const sample = [
  ReferencePrice(
    species: Species.vannamei,
    count: 50,
    pricePerKg: 320.5,
    market: 'India',
  ),
  ReferencePrice(
    species: Species.vannamei,
    count: 30,
    pricePerKg: 430,
    market: 'India',
  ),
  ReferencePrice(
    species: Species.vannamei,
    count: 40,
    pricePerKg: 370,
    market: 'India',
  ),
  ReferencePrice(
    species: Species.tiger,
    count: 20,
    pricePerKg: 780,
    market: 'India',
  ),
];

Future<void> showPage(
  WidgetTester tester,
  Future<List<ReferencePrice>> Function() load, {
  double width = 390,
  double scale = 1,
  double height = 844,
  GlobalKey? boundary,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [todayReferencePricesProvider.overrideWith((ref) => load())],
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const TodayPricesScreen(),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  for (final width in [320.0, 390.0]) {
    testWidgets(
      'Eleven daily rates and Harvest Support fit one screen at $width',
      (tester) async {
        await showPage(
          tester,
          () async => [
            for (final count in [20, 25, 30, 40, 50, 60, 70, 80, 90, 100, 200])
              ReferencePrice(
                species: Species.vannamei,
                count: count.toDouble(),
                pricePerKg: 280,
                market: 'India',
              ),
          ],
          width: width,
        );
        await tester.pumpAndSettle();
        for (final count in [20, 25, 30, 40, 50, 60, 70, 80, 90, 100, 200]) {
          expect(find.text('$count').hitTestable(), findsOneWidget);
        }
        expect(find.text('Harvest Support').hitTestable(), findsOneWidget);
        expect(find.byType(Scrollable), findsNothing);
        expect(find.byKey(const ValueKey('price-next-page')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'Long lists use page controls with no vertical scrolling or lost rates',
    (tester) async {
      await showPage(
        tester,
        () async => [
          for (var count = 1; count <= 40; count++)
            ReferencePrice(
              species: Species.vannamei,
              count: count.toDouble(),
              pricePerKg: 280,
              market: 'India',
            ),
        ],
        width: 320,
        height: 640,
        scale: 1.5,
      );
      await tester.pumpAndSettle();
      expect(find.text('Harvest Support').hitTestable(), findsOneWidget);
      expect(find.byType(Scrollable), findsNothing);
      for (var page = 0; page < 40; page++) {
        final next = tester.widget<IconButton>(
          find.byKey(const ValueKey('price-next-page')),
        );
        if (next.onPressed == null) break;
        await tester.tap(find.byKey(const ValueKey('price-next-page')));
        await tester.pumpAndSettle();
      }
      expect(find.text('40').hitTestable(), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('price-previous-page')));
      await tester.pumpAndSettle();
      expect(find.text('40'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Harvest Support opens the existing support route', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/farmer/today-prices',
      routes: [
        GoRoute(
          path: '/farmer/today-prices',
          builder: (_, _) => const TodayPricesScreen(),
        ),
        GoRoute(
          path: '/farmer/harvest-support',
          builder: (_, _) =>
              const Scaffold(body: Text('Harvest support opened')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          todayReferencePricesProvider.overrideWith((ref) async => sample),
        ],
        child: MaterialApp.router(theme: AquaTheme.light, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Harvest Support'));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/harvest-support');
    expect(find.text('Harvest support opened'), findsOneWidget);
  });
  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 1.5]) {
      testWidgets(
        'two-column spacious prices at $width and text scale $scale',
        (tester) async {
          await showPage(
            tester,
            () async => sample,
            width: width,
            scale: scale,
          );
          await tester.pumpAndSettle();
          expect(find.text('All'), findsNothing);
          expect(find.text('Count'), findsOneWidget);
          expect(find.text('Price'), findsOneWidget);
          final table = tester.widget<Table>(find.byType(Table));
          expect(
            table.children.every((row) => row.children.length == 2),
            isTrue,
          );
          expect(
            tester.getTopLeft(find.text('30')).dy,
            lessThan(tester.getTopLeft(find.text('50')).dy),
          );
          expect(find.text('₹320.50'), findsOneWidget);
          expect(find.text('₹780'), findsNothing);
          expect(
            find.byKey(const ValueKey('price-species-tiger')),
            findsNothing,
          );
          expect(find.textContaining('Tiger'), findsNothing);
          expect(find.textContaining('Monodon'), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  testWidgets('missing species rates do not borrow the other species list', (
    tester,
  ) async {
    await showPage(
      tester,
      () async => sample.where((row) => row.species == Species.tiger).toList(),
    );
    await tester.pumpAndSettle();
    expect(find.text('No Vannamei prices published'), findsOneWidget);
    expect(
      find.text(
        'Admin’s saved prices will appear here and remain until updated.',
      ),
      findsOneWidget,
    );
    expect(find.text('₹780'), findsNothing);
    expect(find.byKey(const ValueKey('price-species-tiger')), findsNothing);
  });
  testWidgets(
    'only India Vannamei rates up to 200 count are shown without a market selector',
    (tester) async {
      await showPage(
        tester,
        () async => [
          sample.first,
          const ReferencePrice(
            species: Species.vannamei,
            count: 50,
            pricePerKg: 310,
            market: 'Nellore',
          ),
          const ReferencePrice(
            species: Species.vannamei,
            count: 201,
            pricePerKg: 111,
            market: 'India',
          ),
          const ReferencePrice(
            species: Species.vannamei,
            count: 250,
            pricePerKg: 222,
            market: 'India',
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.byType(Table), findsOneWidget);
      expect(find.text('Count'), findsOneWidget);
      expect(find.text('Price'), findsOneWidget);
      expect(find.text('₹320.50'), findsOneWidget);
      expect(find.text('₹310'), findsNothing);
      expect(find.text('₹111'), findsNothing);
      expect(find.text('₹222'), findsNothing);
      expect(find.text('201'), findsNothing);
      expect(find.text('250'), findsNothing);
      expect(find.text('Nellore'), findsNothing);
      expect(find.text('Market'), findsNothing);
      expect(find.byKey(const ValueKey('price-market')), findsNothing);
    },
  );
  testWidgets('other markets and above 200 counts leave the India list empty', (
    tester,
  ) async {
    await showPage(
      tester,
      () async => const [
        ReferencePrice(
          species: Species.vannamei,
          count: 50,
          pricePerKg: 310,
          market: 'Nellore',
        ),
        ReferencePrice(
          species: Species.vannamei,
          count: 201,
          pricePerKg: 111,
          market: 'India',
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('No Vannamei prices published'), findsOneWidget);
    expect(find.byType(Table), findsNothing);
    expect(find.text('₹310'), findsNothing);
    expect(find.text('₹111'), findsNothing);
    expect(find.byKey(const ValueKey('price-market')), findsNothing);
  });
  testWidgets('loading and retry display only Vannamei rates', (tester) async {
    var loads = 0;
    final first = Completer<List<ReferencePrice>>();
    await showPage(tester, () {
      loads++;
      return loads == 1 ? first.future : Future.value(sample);
    });
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    first.completeError(StateError('Offline'));
    await tester.pumpAndSettle();
    expect(find.text('Could not load prices'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(loads, 2);
    expect(find.text('₹430'), findsOneWidget);
    expect(find.text('₹780'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('refresh fetches current published Vannamei rates', (
    tester,
  ) async {
    var loads = 0;
    await showPage(tester, () async {
      loads++;
      return [
        ReferencePrice(
          species: Species.vannamei,
          count: 20,
          pricePerKg: loads == 1 ? 780 : 800,
          market: 'India',
        ),
      ];
    });
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Refresh prices'));
    await tester.pumpAndSettle();
    expect(loads, 2);
    expect(find.text('₹800'), findsOneWidget);
    expect(find.text('₹780'), findsNothing);
  });
  testWidgets('large currency values wrap without clipping the two columns', (
    tester,
  ) async {
    await showPage(
      tester,
      () async => const [
        ReferencePrice(
          species: Species.vannamei,
          count: 199.99,
          pricePerKg: 9999999999.99,
          market: 'India',
        ),
      ],
      width: 320,
      scale: 1.5,
    );
    await tester.pumpAndSettle();
    expect(find.text('₹9,99,99,99,999.99'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  if (Platform.environment['BLUETRACE_CAPTURE_PRICES'] == '1') {
    testWidgets('export implemented price screens', (tester) async {
      await tester.runAsync(() async {
        final font = FontLoader('Noto Sans');
        for (final path in [
          '/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf',
          '/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf',
        ]) {
          font.addFont(
            Future.value(ByteData.sublistView(await File(path).readAsBytes())),
          );
        }
        await font.load();
        final icons = FontLoader('MaterialIcons');
        icons.addFont(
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
      final key = GlobalKey();
      await showPage(
        tester,
        () async => [
          for (final (count, price) in [
            (20, 500),
            (25, 465),
            (30, 430),
            (40, 370),
            (50, 320),
            (60, 285),
            (70, 260),
            (80, 235),
            (90, 215),
            (100, 280),
            (200, 155),
          ])
            ReferencePrice(
              species: Species.vannamei,
              count: count.toDouble(),
              pricePerKg: price.toDouble(),
              market: 'India',
            ),
          for (final (count, price) in [
            (20, 780),
            (30, 660),
            (40, 560),
            (50, 480),
            (60, 415),
            (70, 370),
          ])
            ReferencePrice(
              species: Species.tiger,
              count: count.toDouble(),
              pricePerKg: price.toDouble(),
              market: 'India',
            ),
        ],
        boundary: key,
      );
      await tester.pumpAndSettle();
      for (final name in ['vannamei']) {
        await tester.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory('../../preview/today-prices-1.5.76')
            ..createSync(recursive: true);
          await File(
            '${dir.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    });
  }
}
