import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_weight.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/core/widgets/common.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

PondSummary _pond({int doc = 30, double? count = 100, int? countAge = 2}) =>
    PondSummary(
      id: 'growth-pond',
      name: 'Growth Pond',
      species: Species.vannamei,
      doc: doc,
      todayFeedKg: 10,
      latestCount: count,
      countAgeDays: countAge,
      estimatedBiomassKg: null,
      status: DataStatus.good,
      purchasedPl: 100000,
    );

PondInsightsData _metrics({
  String? method = 'DENSITY_DOC',
  double? weight = 6.334,
  DateTime? sampledAt,
}) => PondInsightsData(
  calculatedAt: DateTime(2026, 10, 22),
  averageDailyFeedKg: null,
  estimatedBiomassKg: null,
  estimatedPopulation: null,
  averageBodyWeightG: weight,
  feedPercent: null,
  feedWindowDays: null,
  estimatedSurvivalPercent: null,
  dailyGrowthG: null,
  weeklyGrowthG: null,
  fcr: null,
  feedCost: null,
  applicationCost: null,
  otherExpenses: null,
  totalExpenditure: null,
  estimatedStockValue: null,
  ruleVersion: null,
  estimateMethod: method,
  countSampleDate: sampledAt,
);

Future<ProviderContainer> _pumpRoutes(
  WidgetTester tester, {
  required PondSummary pond,
  required Future<PondInsightsData> Function() load,
  GlobalKey? boundary,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: '/farmer/pond/${pond.id}',
    routes: [
      GoRoute(
        path: '/farmer/pond/:id',
        builder: (_, _) => PondDetailScreen(pondId: pond.id),
        routes: [
          GoRoute(
            path: 'insights',
            builder: (_, _) => PondInsightsScreen(pondId: pond.id),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pondsProvider.overrideWith((ref) async => [pond]),
        pondInsightsProvider(pond.id).overrideWith((ref) => load()),
        pondCropFeedBreakdownProvider(pond.id).overrideWith(
          (ref) async => const PondCropFeedBreakdown(
            actualFeedKg: 100,
            carriedInKg: 0,
            transferredOutKg: 0,
          ),
        ),
        pondShiftedOutPlProvider(pond.id).overrideWith((ref) async => 0),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          routerConfig: router,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(PondDetailScreen)),
  );
}

String _metricValue(WidgetTester tester, String label) {
  if (label == 'Overview weight') {
    final texts = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('pond-overview-weight-value')),
            matching: find.byType(Text),
          ),
        )
        .map((value) => value.data ?? value.textSpan!.toPlainText())
        .join(' ');
    final weight = RegExp(r'([0-9.]+)g').firstMatch(texts);
    return weight == null
        ? '—'
        : '${double.parse(weight[1]!).toStringAsFixed(2)} g';
  }
  final card = tester
      .widgetList<MetricCard>(find.byType(MetricCard))
      .singleWhere((card) => card.label == label);
  if (label == 'Average shrimp weight') {
    final grams = double.tryParse(
      (card.secondaryValue ?? '').replaceAll('g', ''),
    );
    return grams == null ? '—' : '${grams.toStringAsFixed(2)} g';
  }
  return card.value;
}

Future<void> _openInsights(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('pond-action-Pond Insights')));
  await tester.pumpAndSettle();
  expect(find.byType(PondInsightsScreen), findsOneWidget);
}

class _ProtocolRepository extends Fake implements AppRepository {
  PondSummary currentPond = _pond();
  PondInsightsData currentInsight = _metrics();
  int insightsLoads = 0;

  @override
  Future<List<PondSummary>> farmerPonds() async => [currentPond];

  @override
  Future<PondInsightsData> pondInsights(String pondId) async {
    insightsLoads++;
    return currentInsight;
  }
}

void main() {
  if (Platform.environment['BLUETRACE_CAPTURE_GROWTH'] == '1') {
    testWidgets('export matching Overview and Insights weights', (
      tester,
    ) async {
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
      for (final sampled in [false, true]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        final boundary = GlobalKey();
        await _pumpRoutes(
          tester,
          pond: _pond(
            doc: sampled ? 50 : 30,
            count: sampled ? 1000 / 12.345 : 100,
          ),
          load: () async => _metrics(
            method: sampled ? 'YESTERDAY_FEED' : 'DENSITY_DOC',
            weight: sampled ? 12.345 : 6.334,
            sampledAt: sampled ? DateTime(2026, 10, 20) : null,
          ),
          boundary: boundary,
        );
        await tester.runAsync(
          () => precacheImage(
            const AssetImage('assets/images/pond-detail-hero.webp'),
            tester.element(find.byType(PondDetailScreen)),
          ),
        );
        await tester.pumpAndSettle();
        final overview = _metricValue(tester, 'Overview weight');
        final prefix = sampled ? 'sampled-' : '';
        for (final page in ['overview', 'insights']) {
          if (page == 'insights') {
            await _openInsights(tester);
            expect(_metricValue(tester, 'Average shrimp weight'), overview);
          }
          await tester.runAsync(() async {
            final render =
                boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await render.toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final directory = Directory(
              '../../preview/shared-growth-implemented',
            );
            await directory.create(recursive: true);
            await File(
              '${directory.path}/$prefix$page.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      }
    });
  }

  test('crop and density refresh reloads the shared protocol result', () async {
    final repository = _ProtocolRepository();
    final container = ProviderContainer(
      overrides: [appRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    final provider = pondInsightsProvider(repository.currentPond.id);
    container.listen(provider, (_, _) {});
    expect((await container.read(provider.future)).averageBodyWeightG, 6.334);
    expect(repository.insightsLoads, 1);

    repository.currentPond = _pond(doc: 3, count: null);
    repository.currentInsight = _metrics(weight: 0.24);
    container.invalidate(pondsProvider);
    await container.read(pondsProvider.future);
    await container.pump();
    expect((await container.read(provider.future)).averageBodyWeightG, 0.24);
    expect(repository.insightsLoads, 2);
  });

  for (final method in ['DENSITY_DOC', 'DENSITY_FEED']) {
    testWidgets('$method weight is identical after navigating to Insights', (
      tester,
    ) async {
      await _pumpRoutes(
        tester,
        pond: _pond(),
        load: () async => _metrics(method: method),
      );
      final overview = _metricValue(tester, 'Overview weight');
      expect(overview, '6.33 g');
      expect(find.text('Expected Growth'), findsNothing);
      expect(find.text('Actual Growth'), findsNothing);
      expect(find.text('Shrimp Count'), findsOneWidget);
      await _openInsights(tester);
      expect(_metricValue(tester, 'Average shrimp weight'), overview);
      expect(find.text('Based on density & DOC'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('sampled weight remains authoritative on both pages', (
    tester,
  ) async {
    await _pumpRoutes(
      tester,
      pond: _pond(doc: 50),
      load: () async => _metrics(
        method: 'YESTERDAY_FEED',
        weight: 12.345,
        sampledAt: DateTime(2026, 10, 20),
      ),
    );
    final overview = _metricValue(tester, 'Overview weight');
    expect(overview, '12.35 g');
    await _openInsights(tester);
    expect(_metricValue(tester, 'Average shrimp weight'), overview);
    expect(find.text('Sampled Oct 20, 2026'), findsOneWidget);
  });

  for (final method in ['COUNT_REQUIRED', 'UNSUPPORTED']) {
    testWidgets('$method has no invented weight on either page', (
      tester,
    ) async {
      await _pumpRoutes(
        tester,
        pond: _pond(doc: 50, count: null),
        load: () async => _metrics(method: method, weight: null),
      );
      expect(_metricValue(tester, 'Overview weight'), '—');
      await _openInsights(tester);
      expect(_metricValue(tester, 'Average shrimp weight'), '—');
      expect(find.text('6.33 g'), findsNothing);
    });
  }

  testWidgets('previous crop count cannot replace a missing current weight', (
    tester,
  ) async {
    await _pumpRoutes(
      tester,
      pond: _pond(doc: 3, countAge: 12),
      load: () async => _metrics(method: 'COUNT_REQUIRED', weight: null),
    );
    expect(find.text('Actual Growth'), findsNothing);
    expect(_metricValue(tester, 'Overview weight'), '—');
    await _openInsights(tester);
    expect(_metricValue(tester, 'Average shrimp weight'), '—');
    expect(find.text('10.00 g'), findsNothing);
  });

  testWidgets(
    'refresh retains the dated estimate and labels it updating until new data arrives',
    (tester) async {
      final refreshed = Completer<PondInsightsData>();
      var calls = 0;
      final pond = _pond();
      final container = await _pumpRoutes(
        tester,
        pond: pond,
        load: () => ++calls == 1 ? Future.value(_metrics()) : refreshed.future,
      );
      expect(_metricValue(tester, 'Overview weight'), '6.33 g');
      container.invalidate(pondInsightsProvider(pond.id));
      await tester.pump();
      expect(_metricValue(tester, 'Overview weight'), '6.33 g');
      expect(find.text('Updating cycle summary…'), findsOneWidget);
      refreshed.complete(_metrics(weight: 7.25));
      await tester.pumpAndSettle();
      expect(_metricValue(tester, 'Overview weight'), '7.25 g');
    },
  );

  testWidgets('failed refresh does not display the earlier estimate', (
    tester,
  ) async {
    var calls = 0;
    final pond = _pond();
    final container = await _pumpRoutes(
      tester,
      pond: pond,
      load: () async {
        if (++calls == 1) return _metrics();
        throw StateError('Network unavailable');
      },
    );
    expect(_metricValue(tester, 'Overview weight'), '6.33 g');
    container.invalidate(pondInsightsProvider(pond.id));
    await tester.pumpAndSettle();
    expect(_metricValue(tester, 'Overview weight'), '—');
    expect(find.text('Estimates unavailable'), findsOneWidget);
    await _openInsights(tester);
    expect(find.text('Insights unavailable'), findsOneWidget);
    expect(find.text('6.33 g'), findsNothing);
  });

  test('missing modeled weight never falls back to sampling count', () {
    for (final method in ['DENSITY_DOC', 'DENSITY_FEED']) {
      expect(
        PondWeightReading.fromInsights(
          _metrics(method: method, weight: null),
          _pond(),
        ).grams,
        isNull,
      );
    }
  });

  test('nonfinite and nonpositive protocol weights are unavailable', () {
    for (final weight in [double.nan, double.infinity, 0.0, -2.0]) {
      final reading = PondWeightReading.fromInsights(
        _metrics(weight: weight),
        _pond(),
      );
      expect(reading.grams, isNull);
      expect(reading.formatted, '—');
    }
  });

  test('only a usable current-crop count can supply sample weight', () {
    final sample = _metrics(method: 'YESTERDAY_FEED', weight: null);
    expect(PondWeightReading.fromInsights(sample, _pond(doc: 31)).grams, 10);
    expect(
      PondWeightReading.fromInsights(sample, _pond(doc: 3, countAge: 3)).grams,
      isNull,
    );
    for (final count in [null, double.nan, double.infinity, 0.0, -1.0]) {
      expect(
        PondWeightReading.fromInsights(
          sample,
          _pond(doc: 31, count: count),
        ).grams,
        isNull,
      );
    }
  });
}
