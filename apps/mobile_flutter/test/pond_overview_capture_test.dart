// Actual Flutter widget renders of the approved Pond Overview implementation.
import 'dart:io';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pond_overview_screen_test.dart' as fixtures;

Future<void> _loadFonts(WidgetTester tester) => tester.runAsync(() async {
  for (final entry in {
    'Manrope': ['assets/fonts/Manrope-Variable.ttf'],
    'Noto Sans': [
      'assets/fonts/NotoSans-Regular.ttf',
      'assets/fonts/NotoSans-Bold.ttf',
    ],
    'MaterialIcons': ['fonts/MaterialIcons-Regular.otf'],
  }.entries) {
    final loader = FontLoader(entry.key);
    for (final asset in entry.value) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
  }
});

Future<void> _capture(WidgetTester tester, GlobalKey boundary, String name) =>
    tester.runAsync(() async {
      final image =
          await (boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory(
        Platform.environment['POND_OVERVIEW_CAPTURE_DIR'] ??
            '../../preview/pond-overview-unified-implemented',
      );
      await dir.create(recursive: true);
      await File(
        '${dir.path}/$name.png',
      ).writeAsBytes(png!.buffer.asUint8List());
      image.dispose();
    });

void main() {
  final enabled =
      Platform.environment['BLUETRACE_CAPTURE_POND_OVERVIEW'] == '1';
  for (final config in [
    (name: 'phone', size: const Size(390, 844), scale: 1.0),
    (name: 'small-phone', size: const Size(320, 640), scale: 1.0),
    (name: 'tablet', size: const Size(800, 1100), scale: 1.0),
    (name: 'landscape', size: const Size(844, 390), scale: 1.0),
    (name: 'large-text', size: const Size(360, 740), scale: 1.5),
    (name: 'largest-text', size: const Size(320, 640), scale: 2.0),
  ]) {
    testWidgets('capture grouped pond actions ${config.name}', (tester) async {
      await _loadFonts(tester);
      final key = GlobalKey();
      await fixtures.pumpOverview(
        tester,
        size: config.size,
        textScale: config.scale,
        withBackStack: true,
        captureBoundary: key,
        pond: config.scale > 1
            ? fixtures.overviewPond(name: 'North Reservoir Production Pond A1')
            : null,
      );
      expect(find.byType(FittedBox), findsNothing);
      expect(find.text('Pond Cycles'), findsNothing);
      await _capture(tester, key, config.name);
      await tester.scrollUntilVisible(
        fixtures.overviewSection('harvest'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Harvest Support').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (config.name != 'tablet') {
        await _capture(tester, key, '${config.name}-bottom');
      }
    }, skip: !enabled);
  }
  testWidgets('capture native missing, loading and inactive states', (
    tester,
  ) async {
    if (!enabled) return;
    await _loadFonts(tester);
    final key = GlobalKey();
    for (final name in [
      'missing-count',
      'summary-error',
      'estimated-growth',
      'nursery-feed',
      'ready',
      'closed',
      'menu',
      'loading',
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await fixtures.pumpOverview(
        tester,
        withBackStack: true,
        captureBoundary: key,
        settle: name != 'loading',
        pond: fixtures.overviewPond(
          doc: name == 'estimated-growth' ? 20 : 46,
          count: name == 'missing-count' ? null : 80,
          stocked: name != 'ready',
          closed: name == 'closed',
        ),
        insights: name == 'missing-count'
            ? fixtures.overviewInsights(weight: null, method: null)
            : name == 'estimated-growth'
            ? fixtures.overviewInsights(weight: 4.62, method: 'DENSITY_DOC')
            : null,
        feed: name == 'nursery-feed'
            ? const PondCropFeedBreakdown(
                actualFeedKg: 100,
                carriedInKg: 25,
                transferredOutKg: 0,
              )
            : const PondCropFeedBreakdown(
                actualFeedKg: 1500,
                carriedInKg: 0,
                transferredOutKg: 0,
              ),
        feedLoader: name == 'loading'
            ? () => Completer<PondCropFeedBreakdown?>().future
            : name == 'summary-error'
            ? () => Future.error(StateError('feed unavailable'))
            : null,
        insightsLoader: name == 'loading'
            ? () => Completer<PondInsightsData>().future
            : name == 'summary-error'
            ? () => Future.error(StateError('weight unavailable'))
            : null,
      );
      if (name == 'ready') {
        expect(find.text('Not stocked'), findsOneWidget);
        expect(find.text('Start Cycle'), findsOneWidget);
      }
      if (name == 'closed') {
        expect(find.text('Closed'), findsOneWidget);
        expect(find.text('View history'), findsOneWidget);
      }
      if (name == 'estimated-growth') {
        expect(fixtures.overviewText('Estimated Growth'), findsOneWidget);
        expect(find.text('4.62 g'), findsOneWidget);
      }
      if (name == 'menu') {
        await tester.tap(find.byKey(const ValueKey('pond-overview-menu')));
        await tester.pumpAndSettle();
      }
      await _capture(tester, key, name);
      expect(tester.takeException(), isNull);
    }
  });
}
