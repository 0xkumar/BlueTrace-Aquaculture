import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/farm_activity_repository.dart';
import 'package:aqualedger_mobile/core/domain/farm_activity.dart';
import 'package:aqualedger_mobile/features/farmer/farm_activity_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/farm_activity.dart';
import 'pond_preparation_ui_test.dart' show fonts;

class _Repo extends FarmActivityRepository {
  _Repo(this.fetch) : super(ponds: FarmPonds([]), store: FarmStore([]));
  final Future<FarmActivityPage> Function(
    String,
    FarmActivityFilter,
    FarmActivityCursor?,
  )
  fetch;
  @override
  Future<FarmActivityPage> load(
    String farm, {
    FarmActivityFilter filter = const FarmActivityFilter(),
    FarmActivityCursor? before,
    int pageSize = 40,
  }) => fetch(farm, filter, before);
}

Future<void> _pump(
  WidgetTester t,
  FarmActivityRepository repo, {
  double width = 390,
  double scale = 1,
  String farm = 'farm',
  GlobalKey? boundary,
}) async {
  t.view.physicalSize = Size(width, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await fonts(t);
  await t.pumpWidget(
    ProviderScope(
      key: ValueKey(repo),
      overrides: [farmActivityRepositoryProvider.overrideWithValue(repo)],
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
          home: FarmActivityFeed(farmId: farm, farmName: 'Lakshmi Aqua Farm'),
        ),
      ),
    ),
  );
  await t.pump();
}

Future<void> _choose(WidgetTester t, String key) async {
  await t.tap(find.byKey(const ValueKey('farm-activity-filter')));
  await t.pumpAndSettle();
  final option = find.byKey(ValueKey(key));
  await t.ensureVisible(option);
  await t.pumpAndSettle();
  await t.tap(option);
  await t.pumpAndSettle();
}

Future<void> _capture(WidgetTester t, GlobalKey key, String name) async {
  if (Platform.environment['BLUETRACE_CAPTURE_FARM_ACTIVITY'] != '1') return;
  await t.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject() as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory(
      Platform.environment['BLUETRACE_FARM_ACTIVITY_CAPTURE_DIR'] ??
          '../../preview/farm-activity-implemented',
    )..createSync(recursive: true);
    await File(
      '${directory.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  testWidgets(
    'older-page failure retains the current history and retries its cursor',
    (t) async {
      final seen = <FarmActivityCursor?>[];
      var failOlder = true;
      var refreshes = 0;
      final cursor = FarmActivityCursor(
        farmId: 'farm',
        filterKey: const FarmActivityFilter().key,
      );
      final repo = _Repo((_, _, before) async {
        seen.add(before);
        if (before == null) {
          refreshes++;
          return FarmActivityPage([
            FarmActivity.pond(farmPond('new', 10)),
          ], next: cursor);
        }
        if (failOlder) throw StateError('offline');
        return FarmActivityPage([
          FarmActivity.store(farmStore('old', 1)),
        ], next: null);
      });
      await _pump(t, repo);
      await t.pumpAndSettle();
      await t.tap(find.text('Load older activity'));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('farm-activity-ponds:new')),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      failOlder = false;
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(seen, [null, cursor, cursor]);
      expect(
        find.byKey(const ValueKey('farm-activity-store:old')),
        findsOneWidget,
      );
      await t.tap(find.byTooltip('Refresh activity'));
      await t.pumpAndSettle();
      expect(refreshes, 2);
      expect(
        find.byKey(const ValueKey('farm-activity-store:old')),
        findsNothing,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'approved table combines feeds; source and product choices apply together and keep native details',
    (t) async {
      final repo = FarmActivityRepository(
        ponds: FarmPonds([
          farmPond('edit', 600, type: 'Edit'),
          farmPond('mineral', 500, category: 'Minerals', pond: 'Pond 2'),
          farmPond('feed', 400, pond: 'Pond 3'),
        ]),
        store: FarmStore([
          farmStore('purchase', 650),
          farmStore('probiotic', 450, category: 'Probiotics'),
        ]),
      );
      final boundary = GlobalKey();
      await _pump(t, repo, boundary: boundary);
      await t.pumpAndSettle();
      final columns = find.ancestor(
        of: find.text('Product'),
        matching: find.byType(Row),
      );
      for (final heading in ['Activity', 'Product', 'Quantity', 'Name']) {
        expect(
          find.descendant(of: columns, matching: find.text(heading)),
          findsOneWidget,
        );
      }
      expect(
        find.byKey(const ValueKey('farm-activity-store:purchase')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('farm-activity-ponds:edit')),
        findsOneWidget,
      );
      expect(
        t
            .getTopLeft(
              find.byKey(const ValueKey('farm-activity-store:purchase')),
            )
            .dy,
        lessThan(
          t
              .getTopLeft(
                find.byKey(const ValueKey('farm-activity-ponds:edit')),
              )
              .dy,
        ),
      );
      expect(find.text('Friday, 18 December 2026'), findsOneWidget);
      await _capture(t, boundary, 'all-390');
      await t.tap(find.byKey(const ValueKey('farm-activity-filter')));
      await t.pumpAndSettle();
      for (final label in [
        'All Pond Activity',
        'Store Activity',
        'Feed',
        'Minerals',
        'Probiotics',
      ]) {
        expect(find.text(label), findsWidgets);
      }
      expect(find.text('Apply'), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
      await _capture(t, boundary, 'dropdown-390');
      await t.tap(find.byKey(const ValueKey('farm-activity-source-ponds')));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('farm-activity-store:purchase')),
        findsNothing,
      );
      await _choose(t, 'farm-activity-product-feed');
      expect(find.text('Pond 1'), findsOneWidget);
      expect(find.text('Pond 3'), findsOneWidget);
      expect(find.text('Pond 2'), findsNothing);
      await _capture(t, boundary, 'pond-feed-390');
      await t.tap(find.byKey(const ValueKey('farm-activity-ponds:edit')));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('pond-activity-details')),
        findsOneWidget,
      );
      expect(find.text('12 kg'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pond-activity-details')),
          matching: find.text('15 kg'),
        ),
        findsOneWidget,
      );
      await _capture(t, boundary, 'pond-edit-details-390');
      Navigator.of(t.element(find.byType(BottomSheet))).pop();
      await t.pumpAndSettle();
      await _choose(t, 'farm-activity-source-store');
      expect(
        find.byKey(const ValueKey('farm-activity-store:purchase')),
        findsOneWidget,
      );
      expect(find.text('Pond 1'), findsNothing);
      await _choose(t, 'farm-activity-product-probiotics');
      expect(
        find.byKey(const ValueKey('farm-activity-store:probiotic')),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('farm-activity-store:probiotic')));
      await t.pumpAndSettle();
      expect(find.text('Quantity'), findsWidgets);
      expect(find.text('500 kg'), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'sparse filtering continues beyond empty source windows before showing no results',
    (t) async {
      final repo = FarmActivityRepository(
        ponds: FarmPonds([
          for (var n = 10; n > 0; n--)
            farmPond('p$n', n, category: n == 1 ? 'Minerals' : 'Feed'),
        ]),
        store: FarmStore([]),
        batchSize: 2,
        maxScanPerLoad: 2,
      );
      await _pump(t, repo);
      await t.pumpAndSettle();
      await _choose(t, 'farm-activity-product-minerals');
      expect(
        find.byKey(const ValueKey('farm-activity-ponds:p1')),
        findsOneWidget,
      );
      expect(find.text('No matching Activity'), findsNothing);
    },
  );

  testWidgets(
    'empty, retry and no-results recovery preserve the approved filters',
    (t) async {
      var fail = true;
      final repo = _Repo((_, filter, _) async {
        if (fail) throw StateError('offline');
        final item = FarmActivity.pond(farmPond('feed', 1));
        return FarmActivityPage(filter.accepts(item) ? [item] : [], next: null);
      });
      await _pump(t, repo);
      await t.pumpAndSettle();
      expect(find.text('Could not load Activity. Try again.'), findsOneWidget);
      fail = false;
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(find.text('Pond 1'), findsOneWidget);
      await _choose(t, 'farm-activity-product-probiotics');
      expect(find.text('No matching Activity'), findsOneWidget);
      await t.tap(find.text('Clear filters'));
      await t.pumpAndSettle();
      expect(find.text('Pond 1'), findsOneWidget);
      await _pump(
        t,
        _Repo((_, _, _) async => FarmActivityPage([], next: null)),
      );
      await t.pumpAndSettle();
      expect(find.text('No Activity yet'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'out-of-order responses cannot leak records after a filter change',
    (t) async {
      final pending = Completer<FarmActivityPage>();
      final repo = _Repo(
        (_, filter, _) => filter.source == FarmActivitySource.all
            ? pending.future
            : Future.value(
                FarmActivityPage([
                  FarmActivity.pond(farmPond('current', 1)),
                ], next: null),
              ),
      );
      await _pump(t, repo);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('farm-activity-filter')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.byKey(const ValueKey('farm-activity-source-ponds')));
      await t.pumpAndSettle();
      pending.complete(
        FarmActivityPage([
          FarmActivity.store(farmStore('stale', 1)),
        ], next: null),
      );
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('farm-activity-store:stale')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('farm-activity-ponds:current')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'search reaches older records and closing it clears only the search',
    (t) async {
      final repo = FarmActivityRepository(
        ponds: FarmPonds([
          farmPond('new', 3),
          farmPond('old', 1, pond: 'West pond'),
        ]),
        store: FarmStore([]),
        batchSize: 1,
      );
      await _pump(t, repo);
      await t.pumpAndSettle();
      await _choose(t, 'farm-activity-source-ponds');
      await t.tap(find.byTooltip('Search activity'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('farm-activity-search')),
        'West pond',
      );
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('farm-activity-ponds:old')),
        findsOneWidget,
      );
      expect(find.text('Pond 1'), findsNothing);
      await t.tap(find.byTooltip('Close search'));
      await t.pumpAndSettle();
      expect(find.text('Pond 1'), findsOneWidget);
      expect(find.text('All Pond Activity'), findsOneWidget);
    },
  );

  testWidgets('switching farms drops old rows and an old pending response', (
    t,
  ) async {
    final pending = Completer<FarmActivityPage>();
    final repo = _Repo(
      (farm, _, _) => farm == 'farm'
          ? pending.future
          : Future.value(
              FarmActivityPage([
                FarmActivity.pond(farmPond('new-farm', 1)),
              ], next: null),
            ),
    );
    await _pump(t, repo);
    await _pump(t, repo, farm: 'other');
    await t.pumpAndSettle();
    pending.complete(
      FarmActivityPage([
        FarmActivity.pond(farmPond('old-farm', 1)),
      ], next: null),
    );
    await t.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('farm-activity-ponds:old-farm')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('farm-activity-ponds:new-farm')),
      findsOneWidget,
    );
  });

  for (final (width, scale) in [
    (320.0, 1.0),
    (390.0, 1.0),
    (768.0, 1.0),
    (320.0, 2.0),
  ]) {
    testWidgets(
      'activity layout and dropdown work at $width and scale $scale',
      (t) async {
        final boundary = GlobalKey();
        final repo = FarmActivityRepository(
          ponds: FarmPonds([
            farmPond('p', 1, pond: 'West pond with a very long name'),
          ]),
          store: FarmStore([farmStore('s', 2, category: 'Probiotics')]),
        );
        await _pump(t, repo, width: width, scale: scale, boundary: boundary);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await _capture(t, boundary, 'layout-${width.toInt()}-$scale');
        await _choose(t, 'farm-activity-product-probiotics');
        expect(
          find.byKey(const ValueKey('farm-activity-store:s')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
        await _capture(t, boundary, 'probiotics-${width.toInt()}-$scale');
      },
    );
  }
}
