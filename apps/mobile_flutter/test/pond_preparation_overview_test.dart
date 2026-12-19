import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show PondDetailScreen, pondsProvider;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pond_overview_screen_test.dart' as overview;
import 'pond_preparation_ui_test.dart' show fonts;

PondSummary preparationPond({
  int records = 4,
  double? cost = 3800,
  bool closed = false,
}) => PondSummary(
  id: overview.overviewPondId,
  name: 'Pond A1',
  farmId: 'overview-farm',
  species: Species.vannamei,
  doc: closed ? 120 : 0,
  todayFeedKg: 0,
  latestCount: null,
  countAgeDays: null,
  estimatedBiomassKg: null,
  status: DataStatus.unstocked,
  areaSquareMeters: 4046.8564224,
  purchasedPl: closed ? 100000 : 0,
  cultureStartDate: closed ? DateTime(2026, 7, 1) : null,
  cycleClosed: closed,
  preparationRecordCount: records,
  preparationCostRupees: cost,
);

Finder metric(String key) => find.byKey(ValueKey('pond-preparation-$key'));

Finder metricValue(String key, String value) => find.descendant(
  of: metric(key),
  matching: find.text(value, findRichText: true),
);

Future<void> capture(WidgetTester t, GlobalKey key, String name) async {
  if (Platform.environment['BLUETRACE_CAPTURE_APPROVED_PREPARATION'] != '1') {
    return;
  }
  await t.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final rendered = await boundary.toImage(pixelRatio: 2);
    final bytes = await rendered.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory(
      '../../preview/pond-preparation-approved-implemented',
    );
    await directory.create(recursive: true);
    await File(
      '${directory.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    rendered.dispose();
  });
}

void main() {
  for (final (name, size, scale) in [
    ('phone', const Size(390, 844), 1.0),
    ('narrow-large', const Size(320, 844), 1.5),
    ('tablet', const Size(768, 1024), 1.0),
    ('landscape', const Size(844, 390), 1.0),
  ]) {
    testWidgets('approved preparation overview renders at $name', (t) async {
      await fonts(t);
      final key = GlobalKey();
      await overview.pumpOverview(
        t,
        pond: preparationPond(),
        size: size,
        textScale: scale,
        captureBoundary: key,
      );
      expect(
        find.byKey(const ValueKey('pond-preparation-message')),
        findsOneWidget,
      );
      expect(metricValue('records', '4'), findsOneWidget);
      expect(metricValue('cost', '₹3,800'), findsOneWidget);
      expect(find.text('Current cycle'), findsNothing);
      expect(find.textContaining('You can Add'), findsNothing);
      expect(find.textContaining('Cycle data will appear'), findsNothing);
      expect(
        find.text('Available after stocking details are added.'),
        findsNothing,
      );
      for (final action in overview.overviewManageActions) {
        expect(find.byKey(ValueKey('pond-action-$action')), findsOneWidget);
      }
      await capture(t, key, name);
      await t.ensureVisible(find.byKey(const ValueKey('pond-action-Harvest')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('empty preparation shows zero records and no invented cost', (
    t,
  ) async {
    await fonts(t);
    final key = GlobalKey();
    await overview.pumpOverview(
      t,
      pond: preparationPond(records: 0, cost: null),
      captureBoundary: key,
    );
    expect(metricValue('records', '0'), findsOneWidget);
    expect(metricValue('cost', '—'), findsOneWidget);
    expect(find.text('₹0', findRichText: true), findsNothing);
    await capture(t, key, 'empty');
  });

  testWidgets('unknown or restricted preparation cost stays unavailable', (
    t,
  ) async {
    await overview.pumpOverview(t, pond: preparationPond(cost: null));
    expect(metricValue('records', '4'), findsOneWidget);
    expect(metricValue('cost', '—'), findsOneWidget);
    expect(find.textContaining('₹', findRichText: true), findsNothing);
  });

  testWidgets(
    'a recorded zero cost remains distinct from an unavailable cost',
    (t) async {
      await overview.pumpOverview(t, pond: preparationPond(cost: 0));
      expect(metricValue('cost', '₹0'), findsOneWidget);
    },
  );

  testWidgets(
    'closed pond displays preparation rather than previous crop metrics',
    (t) async {
      await overview.pumpOverview(
        t,
        pond: preparationPond(closed: true, cost: 3800.5),
      );
      expect(metricValue('cost', '₹3,800.5'), findsOneWidget);
      expect(find.text('Current cycle'), findsNothing);
      expect(find.text('DOC 120'), findsNothing);
      expect(overview.overviewText('PL —'), findsOneWidget);
    },
  );

  testWidgets('large preparation totals remain readable without overflowing', (
    t,
  ) async {
    await overview.pumpOverview(
      t,
      pond: preparationPond(records: 999999, cost: 999999999999.99),
    );
    expect(metricValue('records', '999999'), findsOneWidget);
    expect(metricValue('cost', '₹9,99,99,99,99,999.99'), findsOneWidget);
    expect(
      t.getSize(metricValue('cost', '₹9,99,99,99,99,999.99')).height,
      lessThanOrEqualTo(26),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('cycle-only actions stay locked while History stays available', (
    t,
  ) async {
    final router = await overview.pumpOverview(t, pond: preparationPond());
    for (final action in ['Pond Insights', 'Nursery Shifting', 'Harvest']) {
      final button = find.byKey(ValueKey('pond-action-$action'));
      await t.ensureVisible(button);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.text('$action is available after stocking.'), findsOneWidget);
      expect(router.state.uri.path, '/farmer/pond/${overview.overviewPondId}');
      ScaffoldMessenger.of(t.element(button)).removeCurrentSnackBar();
      await t.pumpAndSettle();
    }
    final history = find.byKey(const ValueKey('pond-action-Pond History'));
    await t.ensureVisible(history);
    await t.tap(history);
    await t.pumpAndSettle();
    expect(
      router.state.uri.path,
      '/farmer/pond/${overview.overviewPondId}/history',
    );
  });

  testWidgets('returning from Daily Records refreshes preparation totals', (
    t,
  ) async {
    var pond = preparationPond(records: 0, cost: null);
    final router = await overview.pumpOverview(
      t,
      pondsLoader: () async => [pond],
    );
    final daily = find.byKey(const ValueKey('pond-action-Daily Records'));
    await t.ensureVisible(daily);
    await t.tap(daily);
    await t.pumpAndSettle();
    expect(
      router.state.uri.toString(),
      '/farmer/quick-input/treatment?pond=${overview.overviewPondId}',
    );
    pond = preparationPond(records: 2, cost: 350.5);
    router.pop();
    await t.pumpAndSettle();
    expect(metricValue('records', '2'), findsOneWidget);
    expect(metricValue('cost', '₹350.5'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'stocking replaces the preparation summary with the running overview',
    (t) async {
      var pond = preparationPond();
      await overview.pumpOverview(t, pondsLoader: () async => [pond]);
      final context = t.element(find.byType(PondDetailScreen));
      final container = ProviderScope.containerOf(context);
      pond = overview.overviewPond(doc: 0);
      container.invalidate(pondsProvider);
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('pond-preparation-message')),
        findsNothing,
      );
      expect(find.text('Current cycle'), findsOneWidget);
      expect(find.text('Running'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pond-overview-manage')),
          matching: find.byIcon(Icons.lock_outline_rounded),
        ),
        findsNothing,
      );
      expect(t.takeException(), isNull);
    },
  );
}
