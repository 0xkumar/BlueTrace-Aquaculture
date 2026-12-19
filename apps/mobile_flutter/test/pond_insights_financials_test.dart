import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/pond_insights_sections.dart';
import 'package:aqualedger_mobile/features/farmer/pond_page_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pond_preparation_ui_test.dart' show fonts;

PondInsightsData financials({
  bool missing = false,
  bool zeroPrice = false,
  double price = 320,
  double stockValue = 640000,
}) => PondInsightsData(
  calculatedAt: null,
  averageDailyFeedKg: null,
  estimatedBiomassKg: 2000,
  estimatedPopulation: null,
  // Deliberately differs from the count selected for valuation.
  averageBodyWeightG: 19,
  feedPercent: null,
  feedWindowDays: null,
  estimatedSurvivalPercent: null,
  dailyGrowthG: .21,
  weeklyGrowthG: 1.47,
  fcr: null,
  feedCost: missing ? null : 352000,
  applicationCost: missing ? null : 48000,
  plCost: missing ? null : 100000,
  transportationCost: missing ? null : 10000,
  otherExpenses: missing ? null : 20000,
  totalExpenditure: missing ? null : 520000,
  valuationCount: missing ? null : 40,
  valuationPricePerKg: missing
      ? null
      : zeroPrice
      ? 0
      : price,
  estimatedStockValue: missing
      ? null
      : zeroPrice
      ? 0
      : stockValue,
  ruleVersion: null,
);

Future<GlobalKey> pumpSections(
  WidgetTester tester, {
  double width = 390,
  double scale = 1,
  bool missing = false,
  bool zeroPrice = false,
  double price = 320,
  double stockValue = 640000,
}) async {
  tester.view.physicalSize = Size(width, 1040);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final boundary = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AquaTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: RepaintBoundary(key: boundary, child: child!),
      ),
      home: Scaffold(
        appBar: AppBar(title: const Text('Pond Insights')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              const PondPageSection('Growth', meta: 'From sampling'),
              const SizedBox(height: 8),
              PondInsightsGrowth(data: financials(missing: missing)),
              const SizedBox(height: 18),
              const PondPageSection('Financials', meta: 'Recorded costs'),
              const SizedBox(height: 8),
              PondInsightsFinancials(
                data: financials(
                  missing: missing,
                  zeroPrice: zeroPrice,
                  price: price,
                  stockValue: stockValue,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return boundary;
}

void main() {
  testWidgets(
    'Financials includes transport in PL and shows valuation inputs below stock value',
    (tester) async {
      await pumpSections(tester);
      for (final label in [
        'PL Cost',
        'Other Expenses',
        'Estimated Stock Value',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      for (final value in [
        '₹3,52,000',
        '₹48,000',
        '₹1,10,000',
        '₹10,000',
        '₹5,20,000',
        'Count: 40 pcs/kg · Price: ₹320/kg',
        '₹6,40,000',
      ]) {
        expect(find.text(value), findsOneWidget);
      }
      expect(find.text('PL, transport & other expenses'), findsNothing);
      expect(find.text('Estimate · not guaranteed revenue'), findsNothing);
      expect(find.text('Total value'), findsNothing);
      expect(find.text('53 pcs/kg'), findsNothing);
      expect(find.text('Calculated count'), findsNothing);
      expect(find.text('Calculated price'), findsNothing);
      expect(find.text('40 pcs/kg'), findsNothing);
      expect(find.text('₹320 /kg'), findsNothing);
      expect(find.text('₹1,00,000'), findsNothing);
      expect(find.text('₹20,000'), findsNothing);
      expect(
        tester.getBottomRight(find.text('₹6,40,000')).dx,
        tester.getBottomRight(find.text('₹10,000')).dx,
      );
      expect(
        tester.getTopLeft(find.text('Count: 40 pcs/kg · Price: ₹320/kg')).dy,
        greaterThan(tester.getBottomRight(find.text('₹6,40,000')).dy),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Stock value uses compact readable typography', (tester) async {
    await pumpSections(tester);
    final label = tester
        .widget<Text>(find.text('Estimated Stock Value'))
        .style!;
    final amount = tester.widget<Text>(find.text('₹6,40,000')).style!;
    final detail = tester
        .widget<Text>(find.text('Count: 40 pcs/kg · Price: ₹320/kg'))
        .style!;
    expect(label.fontSize, 14);
    expect(label.color, AquaColors.ink);
    expect(amount.fontSize, 18);
    expect(amount.color, AquaColors.brand);
    expect(detail.fontSize, 12);
    expect(detail.color, const Color(0xFF40545A));
  });

  testWidgets(
    'Growth and Financials main labels are larger and darker than details',
    (tester) async {
      await pumpSections(tester);
      for (final pair in [
        ('Feed cost', 'Prices saved with your records'),
        ('Applications', 'Recorded amounts'),
        ('Daily growth', 'From last two valid samples'),
        ('Weekly growth', 'Normalized from sampling interval'),
      ]) {
        final label = tester.widget<Text>(find.text(pair.$1)).style!;
        final detail = tester.widget<Text>(find.text(pair.$2)).style!;
        expect(label.fontSize, greaterThan(detail.fontSize!));
        expect(label.fontWeight, FontWeight.w600);
        expect(label.color, AquaColors.ink);
        expect(detail.color, const Color(0xFF40545A));
      }
    },
  );

  testWidgets(
    'Unavailable financial values remain missing and a saved zero rate stays zero',
    (tester) async {
      await pumpSections(tester, missing: true);
      expect(find.text('—'), findsNWidgets(6));
      expect(find.text('Count: — · Price: —'), findsOneWidget);
      expect(find.text('₹0'), findsNothing);
      await pumpSections(tester, zeroPrice: true);
      expect(find.text('Count: 40 pcs/kg · Price: ₹0/kg'), findsOneWidget);
      expect(find.text('₹0'), findsOneWidget);
    },
  );

  for (final (width, scale) in [(320.0, 1.0), (320.0, 1.6), (390.0, 2.0)]) {
    testWidgets('Financials fits $width with text scale $scale', (
      tester,
    ) async {
      await pumpSections(tester, width: width, scale: scale);
      await tester.scrollUntilVisible(
        find.text('Count: 40 pcs/kg · Price: ₹320/kg'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('₹6,40,000'), findsOneWidget);
      expect(find.text('Count: 40 pcs/kg · Price: ₹320/kg'), findsOneWidget);
    });
  }

  for (final (price, total, expectedPrice, expectedTotal) in [
    (320.49, 640000.49, '₹320/kg', '₹6,40,000'),
    (320.50, 640000.50, '₹321/kg', '₹6,40,001'),
    (320.99, 640000.99, '₹321/kg', '₹6,40,001'),
  ]) {
    testWidgets('Stock prices round to whole rupees for $price', (
      tester,
    ) async {
      await pumpSections(tester, price: price, stockValue: total);
      expect(
        find.text('Count: 40 pcs/kg · Price: $expectedPrice'),
        findsOneWidget,
      );
      expect(find.text(expectedTotal), findsOneWidget);
      expect(find.textContaining('Calculated Count'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Capture implemented Growth and Financials', (tester) async {
    if (Platform.environment['BLUETRACE_CAPTURE_INSIGHTS'] != '1') return;
    await fonts(tester);
    final key = await pumpSections(tester);
    await tester.runAsync(() async {
      final picture =
          await (key.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
      final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
      final file = File(
        '../../preview/pond-insights-count-rounded-prices-20261215/growth-financials.png',
      );
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      picture.dispose();
    });
    expect(tester.takeException(), isNull);
  });
}
