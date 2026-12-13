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

bool _fontsLoaded = false;

StoreMonthlyConsumption _statement({
  bool partial = false,
  bool unpriced = false,
  bool longName = false,
}) => StoreMonthlyConsumption({
  'month': '2026-12-01',
  'months': ['2026-12-01', '2026-10-01'],
  'can_view_financials': true,
  'partial_access': partial,
  'ponds': [
    for (final (id, count, total) in [
      ('A', 18, 48650),
      ('B', 14, 34280),
      ('C', 10, 23820),
    ])
      {
        'pond_id': id,
        'pond_name': longName
            ? 'North nursery · Pond $id extension'
            : 'Pond $id',
        'entry_count': count,
        'total_cost': total,
        'has_unpriced': unpriced && id == 'B',
      },
  ],
  'entries': [],
});

Future<void> _pump(
  WidgetTester tester, {
  double width = 390,
  double height = 844,
  double scale = 1,
  bool partial = false,
  bool unpriced = false,
  bool longName = false,
  GlobalKey? boundary,
}) async {
  await _loadFonts(tester);
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        storeMonthlyConsumptionProvider.overrideWith(
          (ref, query) async => _statement(
            partial: partial,
            unpriced: unpriced,
            longName: longName,
          ),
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
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            appBar: AppBar(title: const Text('Store')),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                StoreMonthlyConsumptionView(
                  farmId: 'farm',
                  selectedMonth: null,
                  onMonthChanged: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _loadFonts(WidgetTester tester) async {
  if (_fontsLoaded) return;
  await tester.runAsync(() async {
    final text = FontLoader('Noto Sans');
    for (final weight in ['Regular', 'Bold']) {
      text.addFont(
        Future.value(
          ByteData.sublistView(
            await File('assets/fonts/NotoSans-$weight.ttf').readAsBytes(),
          ),
        ),
      );
    }
    await text.load();
    final amounts = FontLoader('Discussion Sans');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      amounts.addFont(
        Future.value(
          ByteData.sublistView(
            await File('assets/fonts/NotoSans-$weight.ttf').readAsBytes(),
          ),
        ),
      );
    }
    await amounts.load();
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
  _fontsLoaded = true;
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
) async {
  await tester.runAsync(() async {
    final render =
        boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory(
      '../../preview/pond-consumption-refined-20261213',
    )..createSync(recursive: true);
    await File(
      '${directory.path}/$name.png',
    ).writeAsBytes(png!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  testWidgets(
    'statement shows compact pond costs and totals without entry counts',
    (tester) async {
      await _pump(tester);
      expect(find.text('3 ponds'), findsOneWidget);
      expect(find.textContaining('recorded entries'), findsNothing);
      expect(find.text('Entries'), findsNothing);
      expect(find.text('₹1,06,750.00'), findsOneWidget);
      expect(find.text('18'), findsNothing);
      expect(find.text('14'), findsNothing);
      expect(find.text('10'), findsNothing);
      expect(find.text('How totals are calculated'), findsNothing);
      expect(find.byTooltip('Previous month'), findsNothing);
      expect(find.byTooltip('Next month'), findsNothing);
      final title = tester.getRect(find.text('Pond consumption'));
      final month = tester.getRect(find.text('Dec 2026'));
      expect(title.center.dy, closeTo(month.center.dy, 1));
      final first = tester.getRect(
        find.byKey(const ValueKey('store-month-pond-A')),
      );
      final last = tester.getRect(
        find.byKey(const ValueKey('store-month-pond-C')),
      );
      expect(first.height, lessThanOrEqualTo(60));
      expect(last.height, lessThanOrEqualTo(60));
      expect(
        tester.getRect(find.byKey(const ValueKey('store-month-total'))).top,
        greaterThan(last.bottom),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('partial access and unavailable prices qualify recorded totals', (
    tester,
  ) async {
    await _pump(tester, partial: true, unpriced: true);
    expect(find.text('₹1,06,750.00'), findsOneWidget);
    expect(
      find.text('Only ponds with financial access are included.'),
      findsOneWidget,
    );
    expect(find.textContaining('Known recorded cost'), findsOneWidget);
    expect(find.text('Some prices unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (width, height, scale) in [
    (320.0, 844.0, 1.0),
    (320.0, 844.0, 1.5),
    (390.0, 844.0, 2.0),
    (768.0, 1024.0, 1.0),
    (844.0, 390.0, 1.0),
  ]) {
    testWidgets('statement supports $width × $height at text scale $scale', (
      tester,
    ) async {
      await _pump(
        tester,
        width: width,
        height: height,
        scale: scale,
        partial: true,
        unpriced: true,
        longName: true,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('store-month-total')),
      );
      expect(find.text('₹1,06,750.00'), findsOneWidget);
      final amount = tester.renderObject<RenderParagraph>(
        find.text('₹48,650.00'),
      );
      expect(
        amount.getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 10),
        ),
        hasLength(1),
        reason: 'A recorded cost must remain readable on one line.',
      );
      expect(tester.takeException(), isNull);
    });
  }

  if (Platform.environment['BLUETRACE_CAPTURE_CONSUMPTION'] == '1') {
    testWidgets('capture the implemented compact monthly statement', (
      tester,
    ) async {
      await _loadFonts(tester);
      for (final (name, width, height, scale) in [
        ('statement-phone', 390.0, 844.0, 1.0),
        ('statement-narrow', 320.0, 844.0, 1.0),
        ('statement-large-text', 320.0, 844.0, 1.5),
        ('statement-largest-text', 390.0, 844.0, 2.0),
        ('statement-tablet', 768.0, 1024.0, 1.0),
        ('statement-landscape', 844.0, 390.0, 1.0),
      ]) {
        await tester.pumpWidget(const SizedBox());
        final boundary = GlobalKey();
        await _pump(
          tester,
          width: width,
          height: height,
          scale: scale,
          boundary: boundary,
        );
        expect(tester.takeException(), isNull);
        await _capture(tester, boundary, name);
        if (name == 'statement-phone') {
          await tester.tap(
            find.byKey(const ValueKey('store-month-selector-2026-12-01')),
          );
          await tester.pumpAndSettle();
          await _capture(tester, boundary, 'statement-month-dropdown');
        }
      }
    });
  }
}
