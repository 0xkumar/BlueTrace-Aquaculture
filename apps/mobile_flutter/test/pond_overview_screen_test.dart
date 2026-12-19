import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_edit_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const overviewPondId = 'pond-overview';
const overviewManageActions = [
  'Daily Records',
  'Pond Insights',
  'Pond History',
  'Nursery Shifting',
  'Harvest',
];

PondSummary overviewPond({
  int doc = 40,
  double? count = 80,
  int? countAgeDays = 0,
  bool closed = false,
  bool stocked = true,
  String name = 'Pond A1',
  double? area = 4046.8564224,
  int purchasedPl = 200000,
  int bonusPl = 50000,
  Species species = Species.vannamei,
}) => PondSummary(
  id: overviewPondId,
  name: name,
  species: species,
  doc: stocked ? doc : 0,
  todayFeedKg: 58.4,
  latestCount: count,
  countAgeDays: countAgeDays,
  estimatedBiomassKg: null,
  status: stocked ? DataStatus.good : DataStatus.unstocked,
  purchasedPl: stocked ? purchasedPl : 0,
  bonusPl: stocked ? bonusPl : 0,
  farmId: 'overview-farm',
  areaSquareMeters: area,
  cultureStartDate: stocked
      ? DateTime(2026, 10, 23).subtract(Duration(days: doc))
      : null,
  cycleClosed: closed,
);

PondInsightsData overviewInsights({
  double? weight = 12.5,
  String? method = 'COUNT',
  DateTime? basisDate,
  DateTime? sampleDate,
  DateTime? calculatedAt,
  double? biomass,
  int? population,
  double? survival,
  double? fcr,
  double? totalFeed,
  bool complete = true,
  bool frozen = false,
  DateTime? fcrDate,
}) => PondInsightsData(
  calculatedAt: calculatedAt ?? DateTime(2026, 10, 23, 9),
  averageDailyFeedKg: null,
  estimatedBiomassKg: biomass,
  estimatedPopulation: population,
  averageBodyWeightG: weight,
  feedPercent: null,
  feedWindowDays: null,
  estimatedSurvivalPercent: survival,
  dailyGrowthG: null,
  weeklyGrowthG: null,
  fcr: fcr,
  feedCost: null,
  applicationCost: null,
  otherExpenses: null,
  totalExpenditure: null,
  estimatedStockValue: null,
  ruleVersion: null,
  estimateMethod: method,
  countSampleDate: sampleDate ?? DateTime(2026, 10, 23),
  estimateBasisDate: basisDate ?? DateTime(2026, 10, 23),
  totalFeedKg: totalFeed,
  totalFeedComplete: complete,
  fcrFrozen: frozen,
  fcrBasisDate: fcrDate,
);

Finder overviewText(String text, {Finder? within}) {
  final finder = find.byWidgetPredicate(
    (widget) =>
        widget is Text &&
        (widget.data ?? widget.textSpan?.toPlainText())
                ?.replaceAll(RegExp(r'\s+'), ' ')
                .trim() ==
            text,
  );
  return within == null
      ? finder
      : find.descendant(of: within, matching: finder);
}

Finder overviewSection(String section) =>
    find.byKey(ValueKey('pond-overview-$section'));

Future<GoRouter> pumpOverview(
  WidgetTester tester, {
  PondSummary? pond,
  PondInsightsData? insights,
  PondCropFeedBreakdown? feed = const PondCropFeedBreakdown(
    actualFeedKg: 1500,
    carriedInKg: 0,
    transferredOutKg: 0,
  ),
  Future<List<PondSummary>> Function()? pondsLoader,
  Future<PondInsightsData> Function()? insightsLoader,
  Future<PondCropFeedBreakdown?> Function()? feedLoader,
  Future<List<FarmChoice>> Function()? farmsLoader,
  Size size = const Size(390, 844),
  double textScale = 1,
  bool settle = true,
  bool withBackStack = false,
  GlobalKey? captureBoundary,
  PondEditRepository? editRepository,
}) async {
  await tester.runAsync(() async {
    final font = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope-Variable.ttf'));
    await font.load();
  });
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final selectedPond = pond ?? overviewPond();
  Widget destination(BuildContext context, GoRouterState state) => Scaffold(
    appBar: AppBar(title: const Text('Selected destination')),
    body: Text(state.uri.toString()),
  );
  final router = GoRouter(
    initialLocation: withBackStack
        ? '/farmer/ponds'
        : '/farmer/pond/$overviewPondId',
    routes: [
      GoRoute(path: '/farmer/ponds', builder: destination),
      GoRoute(
        path: '/farmer/pond/:pondId',
        builder: (context, state) =>
            const PondDetailScreen(pondId: overviewPondId),
      ),
      for (final path in [
        '/farmer/quick-input/feed',
        '/farmer/quick-input/treatment',
        '/farmer/quick-input/harvest',
        '/farmer/quick-input/start-cycle',
        '/farmer/pond/:pondId/insights',
        '/farmer/pond/:pondId/history',
        '/farmer/pond/:pondId/nursery-shifting',
        '/farmer/pond/:pondId/economics',
        '/farmer/harvest-support',
      ])
        GoRoute(path: path, builder: destination),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (editRepository != null)
          pondEditRepositoryProvider.overrideWithValue(editRepository),
        pondsProvider.overrideWith(
          (ref) => pondsLoader?.call() ?? Future.value([selectedPond]),
        ),
        pondInsightsProvider(overviewPondId).overrideWith(
          (ref) =>
              insightsLoader?.call() ??
              Future.value(insights ?? overviewInsights()),
        ),
        pondCropFeedBreakdownProvider(
          overviewPondId,
        ).overrideWith((ref) => feedLoader?.call() ?? Future.value(feed)),
        seedFarmsProvider.overrideWith(
          (ref) =>
              farmsLoader?.call() ??
              Future.value(const [
                FarmChoice('overview-farm', 'Lakshmi Aqua Farm'),
                FarmChoice('another-farm', 'Another Farm'),
              ]),
        ),
      ],
      child: MaterialApp.router(
        theme: AquaTheme.light,
        routerConfig: router,
        builder: (context, child) {
          final page = MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          );
          return captureBoundary == null
              ? page
              : RepaintBoundary(key: captureBoundary, child: page);
        },
      ),
    ),
  );
  if (withBackStack) {
    unawaited(router.push('/farmer/pond/$overviewPondId'));
  }
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }
  return router;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final size in [const Size(390, 844), const Size(390, 900)]) {
    testWidgets(
      'overview groups actions and emphasizes daily and support at $size',
      (tester) async {
        await pumpOverview(tester, size: size);
        final header = overviewSection('header');
        for (final value in [
          'Pond A1',
          'Lakshmi Aqua Farm',
          'Running',
          'DOC 40',
          'Area 1.00 acre',
          'Species Vannamei',
          'Stocked 13 Sep 2026',
          'PL 2,50,000',
        ]) {
          expect(
            overviewText(value, within: header),
            findsOneWidget,
            reason: value,
          );
        }
        expect(find.text('Another Farm'), findsNothing);
        final statusDoc = find.byKey(
          const ValueKey('pond-overview-status-doc'),
        );
        expect(statusDoc, findsOneWidget);
        expect(
          tester.getTopLeft(statusDoc).dy,
          lessThan(
            tester.getTopLeft(overviewText('Running', within: header)).dy,
          ),
        );
        expect(
          tester.getTopLeft(statusDoc).dx,
          greaterThan(
            tester.getTopLeft(overviewText('Pond A1', within: header)).dx,
          ),
        );
        expect(find.textContaining('days of culture'), findsNothing);
        expect(tester.getSize(header).height, lessThan(260));
        expect(find.text('Pond Cycles'), findsNothing);
        expect(find.byType(FittedBox), findsNothing);
        expect(find.text('Manage this Pond'), findsNothing);
        final metrics = overviewSection('metrics');
        final daily = overviewSection('daily-primary');
        final manage = overviewSection('manage');
        final harvest = overviewSection('harvest');
        expect(
          tester.getTopLeft(metrics).dy,
          greaterThan(tester.getBottomRight(header).dy),
        );
        expect(
          tester.getTopLeft(daily).dy,
          greaterThan(tester.getBottomRight(metrics).dy),
        );
        expect(tester.getTopLeft(daily).dy, tester.getTopLeft(manage).dy);
        expect(
          tester.getTopLeft(harvest).dy,
          greaterThan(tester.getBottomRight(manage).dy),
        );
        expect(
          find.descendant(of: manage, matching: find.text('Daily Records')),
          findsOneWidget,
        );
        final primary = tester.widget<FilledButton>(
          find.byKey(const ValueKey('pond-action-Daily Records')),
        );
        expect(
          primary.style!.backgroundColor!.resolve({}),
          AquaColors.brandSoft,
        );
        expect(primary.style!.foregroundColor!.resolve({}), AquaColors.brand);
        expect(primary.style!.textStyle!.resolve({})!.fontSize, 14);
        expect(
          tester
              .getSize(find.byKey(const ValueKey('pond-action-Daily Records')))
              .height,
          50,
        );
        expect(tester.widget<Material>(harvest).color, AquaColors.brand);
        expect(find.text('Pond Economics'), findsNothing);
        final headerMaterial = tester.widget<Material>(header);
        expect(headerMaterial.color, Colors.white);
        for (final title in overviewManageActions) {
          expect(find.text(title).hitTestable(), findsOneWidget);
          final target = find.byKey(ValueKey('pond-action-$title'));
          expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
          if (title != 'Daily Records') {
            expect(tester.getSize(target).height, 49);
            expect(tester.widget<Text>(find.text(title)).style?.fontSize, 13);
            final icons = find.descendant(
              of: target,
              matching: find.byType(Icon),
            );
            expect(tester.widget<Icon>(icons.first).color, AquaColors.muted);
          }
        }
        expect(overviewText('Total Feed', within: metrics), findsOneWidget);
        expect(overviewText('Today Feed', within: metrics), findsOneWidget);
        expect(overviewText('Shrimp Count', within: metrics), findsOneWidget);
        for (final value in ['1,500 kg', '58.4 kg', '80 Count | 12.5g']) {
          expect(find.text(value), findsOneWidget);
        }
        expect(find.text('Harvest Support').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (size, scale) in [
    (const Size(320, 640), 1.0),
    (const Size(360, 640), 1.5),
    (const Size(320, 640), 2.0),
    (const Size(800, 1100), 1.0),
    (const Size(844, 390), 1.0),
  ]) {
    testWidgets(
      'overview retains three metric columns and accessible actions at $size/$scale',
      (tester) async {
        await pumpOverview(
          tester,
          size: size,
          textScale: scale,
          pond: overviewPond(
            name: 'Sri Lakshmi Narasimha Coastal Aquaculture Pond Number One',
          ),
        );
        final fitted = find.byType(FittedBox).evaluate().length;
        expect(
          find
              .descendant(
                of: overviewSection('metrics'),
                matching: find.byType(FittedBox),
              )
              .evaluate()
              .length,
          fitted,
          reason:
              'Only long metric numbers may scale; other UI text must not shrink',
        );
        final first = tester.getRect(overviewSection('total-feed-tile'));
        final second = tester.getRect(overviewSection('today-feed-tile'));
        final third = tester.getRect(overviewSection('fcr-tile'));
        expect(first.top, closeTo(second.top, .1));
        expect(first.top, closeTo(third.top, .1));
        expect(first.right, lessThan(second.left));
        expect(second.right, lessThan(third.left));
        for (final title in overviewManageActions) {
          await tester.ensureVisible(find.text(title));
          await tester.pumpAndSettle();
          expect(find.text(title).hitTestable(), findsOneWidget);
        }
        await tester.ensureVisible(overviewSection('harvest'));
        await tester.pumpAndSettle();
        expect(find.text('Harvest Support').hitTestable(), findsOneWidget);
        final countDisplay = find
            .descendant(
              of: overviewSection('weight'),
              matching: find.byType(Text),
            )
            .evaluate()
            .map((e) {
              final text = e.widget as Text;
              return text.data ?? text.textSpan!.toPlainText();
            })
            .join(' ');
        expect(countDisplay, contains('80 Count'));
        if (scale == 1 && size.width == 320) {
          final label = overviewText('Today Feed');
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: label, matching: find.byType(RichText)),
          );
          final text = tester.widget<Text>(label).data!;
          for (final box in paragraph.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: text.length),
          )) {
            expect(box.bottom, lessThanOrEqualTo(paragraph.size.height + 0.1));
          }
          expect(
            tester.getTopLeft(find.text('1,500 kg')).dy,
            closeTo(tester.getTopLeft(find.text('58.4 kg')).dy, 0.1),
          );
          expect(
            tester.getTopLeft(find.text('1,500 kg')).dy,
            closeTo(tester.getTopLeft(overviewSection('fcr-value')).dy, 0.1),
          );
        }
        expect(
          tester.getTopLeft(overviewSection('metrics')).dy,
          lessThan(tester.getTopLeft(overviewSection('daily-primary')).dy),
        );
        expect(find.text('Pond Cycles'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  final destinations = {
    'Daily Records': '/farmer/quick-input/feed?pond=$overviewPondId',
    'Pond Insights': '/farmer/pond/$overviewPondId/insights',
    'Pond History': '/farmer/pond/$overviewPondId/history',
    'Nursery Shifting': '/farmer/pond/$overviewPondId/nursery-shifting',
    'Harvest': '/farmer/quick-input/harvest?pond=$overviewPondId',
    'Harvest Support': '/farmer/harvest-support',
  };
  for (final action in destinations.entries) {
    testWidgets('${action.key} opens the existing destination', (tester) async {
      final router = await pumpOverview(tester);
      final target = find.byKey(ValueKey('pond-action-${action.key}'));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(router.state.uri.toString(), action.value);
      expect(find.text(action.value), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (feed, expected, detail) in [
    (
      const PondCropFeedBreakdown(
        actualFeedKg: 100,
        carriedInKg: 25,
        transferredOutKg: 0,
      ),
      '125 kg',
      'Includes nursery feed',
    ),
    (
      const PondCropFeedBreakdown(
        actualFeedKg: 100,
        carriedInKg: 0,
        transferredOutKg: 20,
      ),
      '80 kg',
      'After nursery transfer',
    ),
  ]) {
    testWidgets('total feed retains nursery allocation: $expected', (
      tester,
    ) async {
      await pumpOverview(tester, feed: feed);
      final total = overviewSection('total-feed');
      expect(overviewText(expected, within: total), findsOneWidget);
      expect(find.text(detail), findsOneWidget);
      // Stocked PL is the original purchase plus bonus, not a mutable balance.
      expect(
        overviewText('PL 2,50,000', within: overviewSection('header')),
        findsOneWidget,
      );
    });
  }

  for (final doc in [0, 30, 31, 45]) {
    testWidgets('DOC $doc shows the protocol estimate when appropriate', (
      tester,
    ) async {
      await pumpOverview(
        tester,
        pond: overviewPond(doc: doc, count: doc <= 30 ? 80 : null),
        insights: overviewInsights(weight: 4.62, method: 'DENSITY_DOC'),
      );
      expect(
        overviewText('Shrimp Count', within: overviewSection('weight')),
        findsOneWidget,
      );
      expect(find.textContaining('216 Count'), findsOneWidget);
      expect(find.textContaining('4.62g'), findsOneWidget);
      expect(overviewText('Estimates as of 23 Oct 2026'), findsOneWidget);
      expect(overviewText('Estimated count'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final doc in [31, 45, 46]) {
    testWidgets('DOC $doc uses the saved current-crop count weight', (
      tester,
    ) async {
      await pumpOverview(tester, pond: overviewPond(doc: doc));
      expect(overviewText('Shrimp Count'), findsOneWidget);
      expect(find.text('80 Count | 12.5g'), findsOneWidget);
      expect(overviewText('Estimates as of 23 Oct 2026'), findsOneWidget);
      expect(overviewText('Estimated count'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('late missing count asks for count and has no invented date', (
    tester,
  ) async {
    final router = await pumpOverview(
      tester,
      pond: overviewPond(doc: 46, count: null),
      insights: overviewInsights(weight: null, method: null),
    );
    final weight = overviewSection('weight');
    expect(overviewText('Shrimp Count', within: weight), findsOneWidget);
    expect(overviewText('—', within: weight), findsOneWidget);
    expect(find.text('Add shrimp count'), findsOneWidget);
    expect(find.textContaining('calculated on'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('pond-overview-add-count')));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/pond/$overviewPondId/insights');
    expect(tester.takeException(), isNull);
  });

  testWidgets('saved calculation date is retained instead of today', (
    tester,
  ) async {
    await pumpOverview(
      tester,
      insights: overviewInsights(
        basisDate: DateTime(2026, 10, 20),
        calculatedAt: DateTime(2026, 10, 23, 14),
        sampleDate: DateTime(2026, 10, 19),
      ),
    );
    expect(overviewText('Estimates as of 20 Oct 2026'), findsOneWidget);
    expect(overviewText('Estimates as of 23 Oct 2026'), findsNothing);
  });

  testWidgets('previous-crop count cannot become current shrimp weight', (
    tester,
  ) async {
    await pumpOverview(
      tester,
      pond: overviewPond(doc: 46, count: 80, countAgeDays: 50),
      insights: overviewInsights(weight: null, method: null),
    );
    expect(find.text('80 Count | 12.5g'), findsNothing);
    expect(find.text('Add shrimp count'), findsOneWidget);
    expect(find.textContaining('calculated on'), findsNothing);
  });

  testWidgets(
    'pending summaries leave navigation available and avoid fake zeroes',
    (tester) async {
      final pendingFeed = Completer<PondCropFeedBreakdown?>();
      final pendingGrowth = Completer<PondInsightsData>();
      await pumpOverview(
        tester,
        feedLoader: () => pendingFeed.future,
        insightsLoader: () => pendingGrowth.future,
        settle: false,
      );
      expect(find.text('Daily Records').hitTestable(), findsOneWidget);
      expect(find.text('Loading…'), findsNothing);
      expect(find.text('Updating cycle summary…'), findsOneWidget);
      expect(find.text('0 kg'), findsNothing);
      expect(find.text('0.00 g'), findsNothing);
      expect(tester.takeException(), isNull);
      pendingFeed.complete(null);
      pendingGrowth.complete(overviewInsights());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('failed summaries preserve daily feed and pond actions', (
    tester,
  ) async {
    await pumpOverview(
      tester,
      feedLoader: () => Future.error(StateError('feed unavailable')),
      insightsLoader: () => Future.error(StateError('growth unavailable')),
    );
    expect(find.text('Feed total unavailable'), findsOneWidget);
    expect(find.text('Estimates unavailable'), findsOneWidget);
    expect(find.text('58.4 kg'), findsOneWidget);
    expect(find.text('Daily Records').hitTestable(), findsOneWidget);
    await tester.ensureVisible(overviewSection('harvest'));
    await tester.pumpAndSettle();
    expect(find.text('Harvest Support').hitTestable(), findsOneWidget);
    expect(find.text('0 kg'), findsNothing);
    expect(find.textContaining('calculated on'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(320, 640), const Size(390, 844)]) {
    for (final feedFirst in [false, true]) {
      testWidgets(
        'Open Pond stays stable while summaries arrive at $size/feedFirst=$feedFirst',
        (tester) async {
          final feed = Completer<PondCropFeedBreakdown?>();
          final growth = Completer<PondInsightsData>();
          await pumpOverview(
            tester,
            size: size,
            settle: false,
            feedLoader: () => feed.future,
            insightsLoader: () => growth.future,
          );
          final actionsTop = tester.getTopLeft(overviewSection('manage')).dy;
          final metricsSize = tester.getSize(overviewSection('metrics'));
          expect(find.byType(CircularProgressIndicator), findsNothing);
          expect(find.text('Daily Records').hitTestable(), findsOneWidget);
          void checkPosition() {
            expect(tester.getTopLeft(overviewSection('manage')).dy, actionsTop);
            expect(tester.getSize(overviewSection('metrics')), metricsSize);
            expect(tester.takeException(), isNull);
          }

          void completeFeed() => feed.complete(
            const PondCropFeedBreakdown(
              actualFeedKg: 1500,
              carriedInKg: 0,
              transferredOutKg: 0,
            ),
          );
          if (feedFirst) {
            completeFeed();
          } else {
            growth.complete(overviewInsights());
          }
          await tester.pumpAndSettle();
          checkPosition();
          if (feedFirst) {
            growth.complete(overviewInsights());
          } else {
            completeFeed();
          }
          await tester.pumpAndSettle();
          checkPosition();
          expect(find.text('1,500 kg'), findsOneWidget);
          expect(find.textContaining('80 Count'), findsOneWidget);
        },
      );
    }
  }

  testWidgets('refresh keeps prior values visible and labels them updating', (
    tester,
  ) async {
    final pendingFeed = Completer<PondCropFeedBreakdown?>();
    final pendingGrowth = Completer<PondInsightsData>();
    var feedReads = 0;
    var growthReads = 0;
    await pumpOverview(
      tester,
      feedLoader: () => feedReads++ == 0
          ? Future.value(
              const PondCropFeedBreakdown(
                actualFeedKg: 1500,
                carriedInKg: 0,
                transferredOutKg: 0,
              ),
            )
          : pendingFeed.future,
      insightsLoader: () => growthReads++ == 0
          ? Future.value(overviewInsights())
          : pendingGrowth.future,
    );
    final actionsTop = tester.getTopLeft(overviewSection('manage')).dy;
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PondDetailScreen)),
    );
    container.invalidate(pondCropFeedBreakdownProvider(overviewPondId));
    container.invalidate(pondInsightsProvider(overviewPondId));
    await tester.pump();
    expect(find.text('1,500 kg'), findsOneWidget);
    expect(find.text('80 Count | 12.5g'), findsOneWidget);
    expect(find.text('Updating cycle summary…'), findsOneWidget);
    expect(tester.getTopLeft(overviewSection('manage')).dy, actionsTop);
    pendingFeed.complete(
      const PondCropFeedBreakdown(
        actualFeedKg: 1520,
        carriedInKg: 0,
        transferredOutKg: 0,
      ),
    );
    pendingGrowth.complete(overviewInsights(weight: 13.0));
    await tester.pumpAndSettle();
    expect(find.text('1,520 kg'), findsOneWidget);
    expect(find.text('77 Count | 13g'), findsOneWidget);
    expect(find.text('Updating cycle summary…'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Harvest Support rests at the bottom when the page has spare space',
    (tester) async {
      await pumpOverview(tester, size: const Size(800, 1100));
      final support = overviewSection('harvest');
      final scroll = find.byKey(const ValueKey('pond-overview-scroll'));
      expect(
        tester.getBottomRight(scroll).dy - tester.getBottomRight(support).dy,
        18,
      );
      expect(
        tester.getTopLeft(support).dy,
        greaterThan(tester.getBottomRight(overviewSection('manage')).dy + 16),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('farm lookup failure cannot show another farm name', (
    tester,
  ) async {
    await pumpOverview(
      tester,
      farmsLoader: () => Future.error(StateError('farm unavailable')),
    );
    expect(find.text('Farm unavailable'), findsOneWidget);
    expect(find.text('Lakshmi Aqua Farm'), findsNothing);
    expect(find.text('Daily Records').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pond load error offers retry and recovers', (tester) async {
    var attempts = 0;
    await pumpOverview(
      tester,
      pondsLoader: () async {
        if (attempts++ == 0) throw StateError('pond unavailable');
        return [overviewPond()];
      },
    );
    expect(find.text('Pond details unavailable'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Pond A1'), findsOneWidget);
    expect(find.text('Daily Records').hitTestable(), findsOneWidget);
    expect(find.text('Pond Cycles'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unknown pond ends loading with a useful empty state', (
    tester,
  ) async {
    await pumpOverview(tester, pondsLoader: () async => []);
    expect(find.text('Pond not found'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Pond Cycles'), findsNothing);
  });

  for (final closed in [false, true]) {
    testWidgets(
      '${closed ? 'closed' : 'ready'} pond retains history without cycles shortcut',
      (tester) async {
        final router = await pumpOverview(
          tester,
          pond: overviewPond(closed: closed, stocked: closed),
        );
        expect(find.text('Pond Cycles'), findsNothing);
        expect(overviewSection('metrics'), findsNothing);
        final history = find.text('Pond History');
        expect(history.hitTestable(), findsOneWidget);
        await tester.tap(history);
        await tester.pumpAndSettle();
        expect(router.state.uri.path, '/farmer/pond/$overviewPondId/history');
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'ready pond keeps Treatment access alongside the bottom Start Cycle button',
    (tester) async {
      final router = await pumpOverview(
        tester,
        pond: overviewPond(stocked: false),
      );
      expect(find.text('Start Cycle').hitTestable(), findsOneWidget);
      expect(
        find.byKey(const ValueKey('pond-preparation-message')),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Daily Records'));
      await tester.tap(find.text('Daily Records'));
      await tester.pumpAndSettle();
      expect(
        router.state.uri.toString(),
        '/farmer/quick-input/treatment?pond=$overviewPondId',
      );
    },
  );
}
