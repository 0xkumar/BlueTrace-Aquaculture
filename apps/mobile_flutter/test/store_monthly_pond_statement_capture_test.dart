import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/features/farmer/store_monthly_consumption_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _sampleExpenses = [
  (12, 'Feed', 'Avanthi · Feed 3', 75, 'kg', 4800),
  (12, 'Minerals', 'Pond mineral mix', 4, 'kg', 1200),
  (11, 'Other expenses', 'Aerator electricity', null, null, 2400),
  (10, 'Feed', 'Avanthi · Feed 3', 100, 'kg', 6400),
  (9, 'Probiotics', 'Soil probiotic', 2, 'kg', 1600),
  (8, 'Supplements', 'Vitamin C', 1, 'kg', 950),
  (7, 'Other expenses', 'Pond labour', null, null, 1800),
  (6, 'Chemicals', 'Water disinfectant', 2, 'L', 700),
  (5, 'Feed', 'Avanthi · Feed 2', 125, 'kg', 8000),
  (3, 'Minerals', 'Calcium mineral mix', 5, 'kg', 1500),
  (1, 'Transportation', 'Feed delivery', null, null, 1300),
  (1, 'PL', 'Vannamei PL stocking', null, null, 18000),
];

StoreMonthlyConsumption _sampleStatement(String month) =>
    StoreMonthlyConsumption({
      'month': month,
      'months': ['2026-12-01', '2026-11-01', '2026-10-01'],
      'can_view_financials': true,
      'partial_access': false,
      'ponds': [
        {
          'pond_id': 'pond-a',
          'pond_name': 'Pond A',
          'entry_count': month == '2026-12-01' ? 12 : 0,
          'total_cost': month == '2026-12-01' ? 48650 : 0,
          'has_unpriced': false,
        },
      ],
      'entries': [
        if (month == '2026-12-01')
          for (final (index, record) in _sampleExpenses.indexed)
            {
              'id': 'expense-$index',
              'pond_id': 'pond-a',
              'pond_name': 'Pond A',
              'date': '2026-12-${record.$1.toString().padLeft(2, '0')}',
              'category': record.$2,
              'description': record.$3,
              'quantity': record.$4,
              'unit': record.$5,
              'amount': record.$6,
            },
      ],
    });

Future<void> _loadFonts(WidgetTester tester) => tester.runAsync(() async {
  for (final (family, weights) in [
    ('Noto Sans', ['Regular', 'Bold']),
    ('Discussion Sans', ['Regular', 'Medium', 'Bold']),
  ]) {
    final loader = FontLoader(family);
    for (final weight in weights) {
      loader.addFont(
        Future.value(
          ByteData.sublistView(
            await File('assets/fonts/NotoSans-$weight.ttf').readAsBytes(),
          ),
        ),
      );
    }
    await loader.load();
  }
  await (FontLoader('MaterialIcons')..addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ).readAsBytes(),
          ),
        ),
      ))
      .load();
});

Future<void> _pumpStatement(
  WidgetTester tester,
  GlobalKey boundary, {
  required Size size,
  required double textScale,
}) async {
  await tester.pumpWidget(const SizedBox());
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        storeMonthlyPondConsumptionProvider.overrideWith(
          (ref, query) async => _sampleStatement(query.month),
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
          routes: {'/': (_) => const Scaffold()},
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute<void>(builder: (_) => const Scaffold()),
            MaterialPageRoute<void>(
              builder: (_) => StoreMonthlyPondScreen(
                farmId: 'farm',
                month: '2026-12-01',
                pond: _sampleStatement('2026-12-01').ponds.single,
              ),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, GlobalKey boundary, String name) =>
    tester.runAsync(() async {
      final render =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final directory = Directory(
        '../../preview/pond-monthly-expenses-footer-only-20261213',
      )..createSync(recursive: true);
      await File(
        '${directory.path}/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });

void main() {
  testWidgets(
    'capture the compact pond statement with a single bottom total',
    (tester) async {
      final shadows = debugDisableShadows;
      debugDisableShadows = false;
      addTearDown(() => debugDisableShadows = shadows);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _loadFonts(tester);
      for (final (name, width, height, scale) in [
        ('phone', 390.0, 844.0, 1.0),
        ('full-statement', 390.0, 1100.0, 1.0),
        ('narrow', 320.0, 844.0, 1.0),
        ('large-text', 320.0, 844.0, 1.5),
        ('largest-text', 390.0, 844.0, 2.0),
        ('tablet', 768.0, 1024.0, 1.0),
        ('landscape', 844.0, 390.0, 1.0),
      ]) {
        final boundary = GlobalKey();
        await _pumpStatement(
          tester,
          boundary,
          size: Size(width, height),
          textScale: scale,
        );
        expect(find.text('Pond A'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('store-pond-month-total')),
          findsNothing,
        );
        if (['full-statement', 'tablet'].contains(name)) {
          expect(
            find.byKey(const ValueKey('store-pond-month-footer-total')),
            findsOneWidget,
          );
          expect(find.text('₹48,650.00'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await _capture(tester, boundary, name);
        if (name == 'phone') {
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('store-pond-month-footer-total')),
            400,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.pumpAndSettle();
          expect(find.text('₹48,650.00'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await _capture(tester, boundary, 'phone-bottom');
          tester
              .state<ScrollableState>(find.byType(Scrollable).last)
              .position
              .jumpTo(0);
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const ValueKey('store-pond-month-selector')),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await _capture(tester, boundary, 'month-dropdown');
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        }
        if (['phone', 'narrow', 'large-text', 'largest-text'].contains(name)) {
          await tester.tap(
            find.byKey(const ValueKey('store-pond-category-selector')),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (name == 'phone') {
            await _capture(tester, boundary, 'category-menu');
          }
          await tester.tap(find.text('Minerals').last);
          await tester.pumpAndSettle();
          expect(find.text('Pond mineral mix'), findsOneWidget);
          expect(find.text('Calcium mineral mix'), findsOneWidget);
          expect(find.text('Avanthi · Feed 3'), findsNothing);
          expect(find.text('₹2,700.00'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('store-pond-month-total')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('store-pond-month-footer-total')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await _capture(tester, boundary, '$name-minerals');
        }
      }
      await tester.pumpWidget(const SizedBox());
      debugDisableShadows = shadows;
    },
    skip: Platform.environment['BLUETRACE_CAPTURE_POND_STATEMENT'] != '1',
  );
}
