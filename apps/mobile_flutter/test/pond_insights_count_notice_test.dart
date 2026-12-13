import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/core/domain/pond_insights_protocol.dart';
import 'package:aqualedger_mobile/core/widgets/common.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

Future<void> _pumpInsights(
  WidgetTester tester, {
  required DataStatus status,
  DateTime? calculatedAt,
  double? averageDailyFeedKg,
  double? estimatedStockValue,
  bool withBiologicalValues = false,
  PondInsightsData? metrics,
  int doc = 50,
  double width = 390,
  double textScale = 1,
  bool cropFeedError = false,
  GlobalKey? boundary,
  VoidCallback? onPondsLoad,
  PondCropFeedBreakdown? cropFeed = const PondCropFeedBreakdown(
    actualFeedKg: 125.5,
    carriedInKg: 20,
    transferredOutKg: 5,
  ),
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final pond = PondSummary(
    id: 'pond-insights',
    name: 'Pond Number 6',
    species: Species.vannamei,
    doc: doc,
    todayFeedKg: 10,
    latestCount: status == DataStatus.missing ? null : 60,
    countAgeDays: status == DataStatus.stale ? 15 : 2,
    estimatedBiomassKg: null,
    purchasedPl: 125000,
    status: status,
  );
  final insights =
      metrics ??
      PondInsightsData(
        calculatedAt: calculatedAt,
        averageDailyFeedKg: averageDailyFeedKg,
        estimatedBiomassKg: withBiologicalValues ? 2000 : null,
        estimatedPopulation: withBiologicalValues ? 100000 : null,
        averageBodyWeightG: withBiologicalValues ? 20 : null,
        feedPercent: null,
        feedWindowDays: null,
        estimatedSurvivalPercent: withBiologicalValues ? 80 : null,
        dailyGrowthG: null,
        weeklyGrowthG: null,
        fcr: null,
        feedCost: null,
        applicationCost: null,
        otherExpenses: null,
        totalExpenditure: null,
        estimatedStockValue: estimatedStockValue,
        ruleVersion: null,
      );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pondsProvider.overrideWith((ref) async {
          onPondsLoad?.call();
          return [pond];
        }),
        pondInsightsProvider(pond.id).overrideWith((ref) async => insights),
        pondCropFeedBreakdownProvider(pond.id).overrideWith((ref) async {
          if (cropFeedError) throw StateError('Feed breakdown unavailable');
          return cropFeed;
        }),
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
          home: PondInsightsScreen(pondId: pond.id),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

PondInsightsData _metrics({
  double? biomass = 1.188,
  bool modeled = true,
  double? weight = .01,
  double? feedRate = 184.95,
  double? totalFeed = 0,
  bool totalFeedComplete = true,
  DateTime? basisDate,
  DateTime? feedDate,
  String? method,
  int? availablePl,
  int shiftedPl = 0,
  bool frozen = false,
  double? frozenFcr,
  DateTime? fcrBasisDate,
  double? dailyFeed,
}) => PondInsightsData(
  calculatedAt: DateTime(2026, 10, 18),
  estimateBasisDate: basisDate,
  feedDate: feedDate,
  averageDailyFeedKg:
      (method ?? (modeled ? 'DENSITY_DOC' : 'YESTERDAY_FEED')) == 'DENSITY_DOC'
      ? null
      : dailyFeed ?? 48.6,
  estimatedBiomassKg: biomass,
  estimatedPopulation: biomass == null
      ? null
      : (method ?? (modeled ? 'DENSITY_DOC' : 'YESTERDAY_FEED')) ==
            'DENSITY_DOC'
      ? ((availablePl ?? 125000) * .95).round()
      : 100000,
  averageBodyWeightG: weight,
  feedPercent: feedRate,
  feedWindowDays: modeled ? 0 : 1,
  estimatedSurvivalPercent:
      (method ?? (modeled ? 'DENSITY_DOC' : 'YESTERDAY_FEED')) == 'DENSITY_DOC'
      ? 95
      : biomass == null
      ? null
      : 80,
  dailyGrowthG: .2,
  weeklyGrowthG: 1.4,
  fcr:
      frozenFcr ??
      (!totalFeedComplete ||
              biomass == null ||
              biomass <= 0 ||
              totalFeed == null
          ? null
          : totalFeed / biomass),
  feedCost: 12345678,
  applicationCost: 345678,
  otherExpenses: 567890,
  totalExpenditure: 13259246,
  estimatedStockValue: 34567890,
  ruleVersion: 20261018,
  totalStockedPl: 125000,
  availablePl: availablePl,
  shiftedPl: shiftedPl,
  totalFeedKg: totalFeed,
  totalFeedComplete: totalFeedComplete,
  estimateMethod: method ?? (modeled ? 'DENSITY_DOC' : 'YESTERDAY_FEED'),
  fcrFrozen: frozen,
  fcrBasisDate: fcrBasisDate,
);

void main() {
  testWidgets(
    'weight and survival pair their count with a small lower-right value',
    (tester) async {
      await _pumpInsights(
        tester,
        status: DataStatus.good,
        metrics: _metrics(modeled: false, weight: 19, biomass: 1900),
      );
      final cards = tester.widgetList<MetricCard>(find.byType(MetricCard));
      final weight = cards.singleWhere(
        (card) => card.label == 'Average shrimp weight',
      );
      expect(weight.value, '53 Count');
      expect(weight.secondaryValue, '19g');
      final survival = cards.singleWhere(
        (card) => card.label == 'Estimated survival',
      );
      expect(survival.value, '1,00,000');
      expect(survival.secondaryValue, '80.0%');
      for (final (label, secondary) in [
        ('Average shrimp weight', '19g'),
        ('Estimated survival', '80.0%'),
      ]) {
        final card = find.ancestor(
          of: find.text(label),
          matching: find.byType(MetricCard),
        );
        final primary = tester.widget<Text>(
          find.descendant(
            of: card,
            matching: find.byWidgetPredicate(
              (widget) => widget is Text && widget.textSpan != null,
            ),
          ),
        );
        final span = primary.textSpan! as TextSpan;
        expect((span.children![1] as TextSpan).text, ' | ');
        final suffix = span.children!.last as WidgetSpan;
        expect(suffix.alignment, PlaceholderAlignment.bottom);
        final text = suffix.child as Text;
        expect(text.data, secondary);
        expect(text.textScaler, TextScaler.noScaling);
        expect(text.style!.fontSize, lessThan(primary.style!.fontSize!));
      }
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('nursery shift shows available PL and uses it for blind feed', (
    tester,
  ) async {
    await _pumpInsights(
      tester,
      status: DataStatus.countNotDue,
      doc: 14,
      metrics: _metrics(availablePl: 80000, shiftedPl: 45000),
    );
    expect(find.text('80,000'), findsOneWidget);
    expect(find.text('Available · 45,000 PL shifted'), findsOneWidget);
    expect(find.text('4.4 kg'), findsOneWidget);
    expect(find.text('1,25,000'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'DOC26 uses feed survival while retaining modeled shrimp weight',
    (tester) async {
      await _pumpInsights(
        tester,
        status: DataStatus.countNotDue,
        doc: 26,
        metrics: _metrics(
          method: 'DENSITY_FEED',
          biomass: 2000,
          weight: 20,
          feedRate: 2.43,
        ),
      );
      expect(find.text('Today Blind Feed'), findsNothing);
      expect(find.text('80.0%'), findsOneWidget);
      expect(find.text('Based on density & DOC'), findsOneWidget);
      expect(find.textContaining('1,00,000 | '), findsOneWidget);
      expect(find.text('95.0%'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'stale FCR shows its own frozen date while Total Feed is current',
    (tester) async {
      final basis = DateTime(2026, 10, 12);
      await _pumpInsights(
        tester,
        status: DataStatus.stale,
        metrics: _metrics(
          modeled: false,
          biomass: 2000,
          weight: 20,
          totalFeed: 2000,
          frozen: true,
          frozenFcr: .55,
          basisDate: basis,
          fcrBasisDate: basis,
        ),
      );
      expect(find.text('2000.0 kg'), findsOneWidget);
      expect(find.text('0.55'), findsOneWidget);
      expect(find.text('Calculated on Oct 12, 2026'), findsOneWidget);
      expect(find.text('Last Updated on 12 Oct 2026'), findsOneWidget);
      expect(find.text('Update Count for Accurate Values'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final doc in [0, 25, 26, 30, 31, 44, 45, 46]) {
    testWidgets(
      'DOC $doc shows the six ordered cards and correct final metric',
      (tester) async {
        await _pumpInsights(
          tester,
          doc: doc,
          status: doc <= 30
              ? DataStatus.countNotDue
              : doc <= 45
              ? DataStatus.countOptional
              : DataStatus.good,
          metrics: _metrics(
            modeled: doc <= 45,
            method: doc <= 25
                ? 'DENSITY_DOC'
                : doc <= 45
                ? 'DENSITY_FEED'
                : 'YESTERDAY_FEED',
            biomass: 2000,
            weight: 20,
            feedRate: 2.43,
          ),
        );
        final cards = tester
            .widgetList<MetricCard>(find.byType(MetricCard))
            .toList();
        expect(cards.map((card) => card.label).toList(), [
          'Available PL',
          'Total feed used',
          'Average shrimp weight',
          'FCR',
          'Biomass',
          doc <= 25 ? 'Today Blind Feed' : 'Estimated survival',
        ]);
        expect(
          find.byKey(const ValueKey('insights-estimate-notice')),
          doc <= 30 ? findsNothing : findsOneWidget,
        );
        if (doc <= 30) {
          expect(find.text('Early pond estimates'), findsNothing);
          expect(find.text('Estimated from feed and growth'), findsNothing);
          expect(find.textContaining('assumed survival'), findsNothing);
          expect(
            find.byKey(const ValueKey('insights-update-count')),
            findsNothing,
          );
        }
        expect(find.text('FCR'), findsOneWidget);
        expect(find.text('FEED RATE'), findsNothing);
        if (doc <= 25) {
          expect(find.text('Estimated survival'), findsNothing);
          expect(find.text('Today Blind Feed'), findsOneWidget);
        } else {
          expect(find.text('Today Blind Feed'), findsNothing);
          expect(cards.last.value, '1,00,000');
          expect(cards.last.secondaryValue, '80.0%');
        }
        for (final pair in [0, 2, 4]) {
          expect(
            tester.getSize(find.byType(MetricCard).at(pair)),
            tester.getSize(find.byType(MetricCard).at(pair + 1)),
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  if (Platform.environment['BLUETRACE_CAPTURE_INSIGHTS'] == '1') {
    testWidgets('export reviewed Pond insights states', (tester) async {
      await tester.runAsync(() async {
        final font = FontLoader('Noto Sans');
        for (final file in ['NotoSans-Regular.ttf', 'NotoSans-Bold.ttf']) {
          font.addFont(
            Future.value(
              ByteData.sublistView(
                await File(
                  '/usr/share/fonts/truetype/noto/$file',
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
      final today = DateUtils.dateOnly(DateTime.now());
      for (final name in [
        'early',
        'density-feed',
        'current',
        'current-large-text',
        'retained',
        'shifted',
      ]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        final key = GlobalKey();
        final early = name == 'early';
        final densityFeed = name == 'density-feed';
        final shifted = name == 'shifted';
        final initial = early || shifted;
        final doc = early
            ? 25
            : densityFeed
            ? 26
            : shifted
            ? 14
            : 50;
        final availablePl = shifted ? 80000 : 125000;
        const pondAreaM2 = 2500.0;
        final weight = initial || densityFeed
            ? PondInsightsProtocol.weightByDensity(
                density: .95 * availablePl / pondAreaM2,
                doc: doc,
              )!
            : 20.0;
        final population = availablePl * (initial ? .95 : .80);
        final biomass = population * weight / 1000;
        final feedRate = PondInsightsProtocol.feedPercent(weight)!;
        final basis = name == 'retained'
            ? today.subtract(const Duration(days: 6))
            : today;
        await _pumpInsights(
          tester,
          boundary: key,
          width: name == 'current-large-text' ? 320 : 390,
          textScale: name == 'current-large-text' ? 1.6 : 1,
          doc: doc,
          status: initial
              ? DataStatus.countNotDue
              : name == 'retained'
              ? DataStatus.stale
              : DataStatus.good,
          metrics: _metrics(
            modeled: initial || densityFeed,
            method: densityFeed
                ? 'DENSITY_FEED'
                : shifted
                ? 'DENSITY_DOC'
                : null,
            biomass: biomass,
            weight: weight,
            feedRate: feedRate,
            dailyFeed: initial ? null : biomass * feedRate / 100,
            totalFeed: initial || densityFeed ? biomass * 1.2 : 1100,
            basisDate: basis,
            availablePl: availablePl,
            shiftedPl: shifted ? 45000 : 0,
            frozen: name == 'retained',
            fcrBasisDate: name == 'retained' ? basis : null,
            feedDate: initial ? null : basis.subtract(const Duration(days: 1)),
          ),
        );
        if (name == 'current-large-text') {
          await tester.scrollUntilVisible(
            find.text('Estimated survival'),
            160,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
        }
        await tester.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory(
            Platform.environment['BLUETRACE_INSIGHTS_CAPTURE_DIR'] ??
                '../../preview/pond-insights-reviewed',
          )..createSync(recursive: true);
          await File(
            '${dir.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    });
  }

  testWidgets(
    'pull refresh reloads count status despite an auxiliary feed error',
    (tester) async {
      var pondLoads = 0;
      await _pumpInsights(
        tester,
        status: DataStatus.good,
        metrics: _metrics(),
        cropFeedError: true,
        onPondsLoad: () => pondLoads++,
      );
      expect(pondLoads, 1);
      await tester.drag(find.byType(ListView), const Offset(0, 350));
      await tester.pumpAndSettle();
      expect(pondLoads, 2);
      expect(find.text('1.2 kg'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DOC0 starts with metrics and keeps assumptions in the explanation',
    (tester) async {
      await _pumpInsights(
        tester,
        status: DataStatus.countNotDue,
        doc: 0,
        metrics: _metrics(),
      );
      expect(find.text('1.2 kg'), findsOneWidget);
      expect(find.text('0.00 t'), findsNothing);
      expect(find.text('ASSUMED SURVIVAL'), findsNothing);
      expect(find.text('Estimated survival'), findsNothing);
      expect(find.text('Today Blind Feed'), findsOneWidget);
      expect(find.text('2.5 kg'), findsOneWidget);
      expect(find.textContaining('DOC 0–25'), findsNothing);
      expect(find.text('Early pond estimates'), findsNothing);
      final explanation = find.text('How is biomass calculated?');
      await tester.ensureVisible(explanation);
      await tester.tap(explanation);
      await tester.pumpAndSettle();
      expect(find.text('How calculated?'), findsOneWidget);
      expect(
        find.textContaining('biomass assumes 95% survival'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('authoritative total survives a failed auxiliary feed request', (
    tester,
  ) async {
    await _pumpInsights(
      tester,
      status: DataStatus.good,
      metrics: _metrics(totalFeed: 1100),
      cropFeedError: true,
    );
    expect(find.text('1100.0 kg'), findsOneWidget);
    expect(find.text('Recorded this crop'), findsOneWidget);
    expect(find.text('Feed unavailable'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'retained estimates display their biological basis and feed dates',
    (tester) async {
      await _pumpInsights(
        tester,
        status: DataStatus.stale,
        metrics: _metrics(
          modeled: false,
          biomass: 2000,
          weight: 20,
          feedRate: 2.43,
          basisDate: DateTime(2026, 10, 12),
          feedDate: DateTime(2026, 10, 11),
        ),
      );
      expect(find.text('Last Updated on 12 Oct 2026'), findsOneWidget);
      expect(find.text('Last Updated on 18 Oct 2026'), findsNothing);
      expect(find.text('Feed from 11 Oct'), findsOneWidget);
      expect(find.textContaining('Showing retained estimates'), findsNothing);
    },
  );

  testWidgets('a measured weight stays visible when daily feed is missing', (
    tester,
  ) async {
    await _pumpInsights(
      tester,
      status: DataStatus.good,
      metrics: _metrics(
        modeled: false,
        biomass: null,
        weight: 20,
        feedRate: 2.43,
      ),
    );
    expect(find.text('20g'), findsOneWidget);
    expect(find.text('Last Updated on 18 Oct 2026'), findsOneWidget);
    expect(find.text('FEED RATE'), findsNothing);
    expect(find.text('2.43%'), findsNothing);
    expect(
      find.text(
        'Record today’s feed, or yesterday’s if today has no entry, to calculate biomass and survival.',
      ),
      findsNothing,
    );
    expect(find.text('Biomass required for FCR'), findsOneWidget);
    expect(find.text('0.00 t'), findsNothing);
  });

  testWidgets('DOC 87 displays today feed basis and calculated FCR', (
    tester,
  ) async {
    final today = DateUtils.dateOnly(DateTime.now());
    await _pumpInsights(
      tester,
      status: DataStatus.good,
      doc: 87,
      metrics: _metrics(
        modeled: false,
        biomass: 2000,
        weight: 20,
        feedRate: 2.43,
        totalFeed: 1048.6,
        dailyFeed: 48.6,
        feedDate: today,
        basisDate: today,
      ),
    );
    final fcr = tester
        .widgetList<MetricCard>(find.byType(MetricCard))
        .singleWhere((card) => card.label == 'FCR');
    expect(fcr.value, '0.52');
    expect(fcr.detail, 'Total feed ÷ biomass');
    expect(
      find.text('Feed from ${DateFormat('d MMM').format(today)}'),
      findsOneWidget,
    );
    expect(find.text('2,000.0 kg'), findsOneWidget);
    expect(find.text('80.0%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('FCR explains an unknown previous-feed quantity', (tester) async {
    await _pumpInsights(
      tester,
      status: DataStatus.good,
      doc: 87,
      metrics: _metrics(
        modeled: false,
        biomass: 2000,
        weight: 20,
        totalFeed: 48.6,
        totalFeedComplete: false,
      ),
    );
    final fcr = tester
        .widgetList<MetricCard>(find.byType(MetricCard))
        .singleWhere((card) => card.label == 'FCR');
    expect(fcr.value, '—');
    expect(fcr.detail, 'Previous feed unknown');
    expect(find.text('2,000.0 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('FCR explains zero biomass without dividing by zero', (
    tester,
  ) async {
    await _pumpInsights(
      tester,
      status: DataStatus.good,
      doc: 87,
      metrics: _metrics(
        modeled: false,
        biomass: 0,
        weight: 20,
        totalFeed: 1000,
      ),
    );
    final fcr = tester
        .widgetList<MetricCard>(find.byType(MetricCard))
        .singleWhere((card) => card.label == 'FCR');
    expect(fcr.value, '—');
    expect(fcr.detail, 'FCR needs positive biomass');
    expect(tester.takeException(), isNull);
  });

  for (final (width, scale) in [(360.0, 1.0), (320.0, 1.6)]) {
    testWidgets(
      'insights and explanation fit width $width with text scale $scale',
      (tester) async {
        await _pumpInsights(
          tester,
          status: DataStatus.countNotDue,
          doc: 0,
          width: width,
          textScale: scale,
          metrics: _metrics(),
        );
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text('FCR'),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text('Estimated stock value'),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text('How is biomass calculated?'),
          -180,
          scrollable: find.byType(Scrollable).first,
        );
        final explainButton = find.ancestor(
          of: find.text('How is biomass calculated?'),
          matching: find.byWidgetPredicate((widget) => widget is TextButton),
        );
        await Scrollable.ensureVisible(
          tester.element(explainButton),
          alignment: .5,
        );
        await tester.pumpAndSettle();
        expect(explainButton.hitTestable(), findsOneWidget);
        await tester.tap(explainButton);
        await tester.pumpAndSettle();
        expect(find.text('How calculated?'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'an old count keeps biomass and survival with their calculation date',
    (tester) async {
      await _pumpInsights(
        tester,
        status: DataStatus.stale,
        calculatedAt: DateTime(2026, 10, 12),
        withBiologicalValues: true,
      );
      expect(find.text('2,000.0 kg'), findsOneWidget);
      expect(find.text('2.00 t'), findsNothing);
      expect(find.text('80.0%'), findsOneWidget);
      expect(find.text('20g'), findsOneWidget);
      expect(find.textContaining('Last Updated on '), findsOneWidget);
      expect(find.text('Update Count for Accurate Values'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Published stock valuation appears in the existing Financials row',
    (tester) async {
      await _pumpInsights(
        tester,
        status: DataStatus.good,
        estimatedStockValue: 80000,
      );
      await tester.scrollUntilVisible(
        find.text('Estimated stock value'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('₹80,000'), findsOneWidget);
      expect(find.text('Estimate · not guaranteed revenue'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Total Feed shows feed used in the pond instead of the average', (
    tester,
  ) async {
    await _pumpInsights(
      tester,
      status: DataStatus.good,
      averageDailyFeedKg: 10,
    );

    expect(find.text('Total feed used'), findsOneWidget);
    expect(find.text('125.5 kg'), findsOneWidget);
    expect(find.text('Recorded this crop'), findsOneWidget);
    expect(find.text('AVERAGE FEED'), findsNothing);
    expect(find.text('10.0 kg'), findsNothing);
    expect(find.text('140.5 kg'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Total Feed shows zero when the crop has no feed entries', (
    tester,
  ) async {
    await _pumpInsights(
      tester,
      status: DataStatus.good,
      cropFeed: const PondCropFeedBreakdown(
        actualFeedKg: 0,
        carriedInKg: 0,
        transferredOutKg: 0,
      ),
    );

    expect(find.text('0.0 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Total Feed leaves unavailable crop feed empty', (tester) async {
    await _pumpInsights(tester, status: DataStatus.good, cropFeed: null);

    final card = find.ancestor(
      of: find.text('Total feed used'),
      matching: find.byType(Card),
    );
    expect(find.descendant(of: card, matching: find.text('—')), findsOneWidget);
    expect(find.text('0.0 kg'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final status in [DataStatus.stale, DataStatus.missing]) {
    for (final hasSnapshot in [false, true]) {
      testWidgets(
        '$status shows a plain count reminder with snapshot=$hasSnapshot',
        (tester) async {
          await _pumpInsights(
            tester,
            status: status,
            calculatedAt: hasSnapshot ? DateTime(2026, 9, 28, 12) : null,
          );

          expect(find.text('Update Count for Accurate Values'), findsOneWidget);
          expect(find.text('Count update needed'), findsNothing);
          expect(find.text('Count is now required'), findsNothing);
          expect(
            find.text(
              hasSnapshot && status == DataStatus.stale
                  ? 'Last Updated on 28 Sep 2026'
                  : 'Last Updated on —',
            ),
            findsOneWidget,
          );
          expect(
            find.text('No metric snapshot has been generated yet.'),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'a waiting snapshot does not claim biological values were calculated',
    (tester) async {
      await _pumpInsights(
        tester,
        status: DataStatus.missing,
        doc: 46,
        metrics: _metrics(
          modeled: false,
          method: 'YESTERDAY_FEED',
          biomass: null,
          weight: null,
          feedRate: null,
          totalFeed: 1100,
          basisDate: DateTime(2026, 10, 18),
          feedDate: DateTime(2026, 10, 17),
          fcrBasisDate: DateTime(2026, 10, 18),
        ),
      );

      expect(find.text('Update Count for Accurate Values'), findsOneWidget);
      expect(
        find.text('Add a shrimp count to calculate biomass and survival.'),
        findsNothing,
      );
      expect(find.text('1100.0 kg'), findsOneWidget);
      expect(find.textContaining('Calculated on '), findsNothing);
      for (final label in [
        'Average shrimp weight',
        'FCR',
        'Biomass',
        'Estimated survival',
      ]) {
        final card = tester
            .widgetList<MetricCard>(find.byType(MetricCard))
            .singleWhere((card) => card.label == label);
        expect(card.value, '—');
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a current count retains its status and calculation date', (
    tester,
  ) async {
    await _pumpInsights(
      tester,
      status: DataStatus.good,
      calculatedAt: DateTime(2026, 9, 28, 12),
    );

    expect(find.text('Update Count for Accurate Values'), findsOneWidget);
    expect(find.text('Last Updated on 28 Sep 2026'), findsOneWidget);
    expect(find.text('Count is missing. Please update Count'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
