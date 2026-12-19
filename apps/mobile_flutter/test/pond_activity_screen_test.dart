import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_activity_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_activity.dart';
import 'package:aqualedger_mobile/features/farmer/pond_activity_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fixtures/pond_activity.dart';
import 'pond_preparation_ui_test.dart' show fonts;

class ActivityRepository extends PondActivityRepository {
  ActivityRepository(this.fetch) : super(demo: true);
  final Future<PondActivityPage> Function(PondActivity?) fetch;
  final cursors = <PondActivity?>[];
  @override
  Future<PondActivityPage> load(
    String farm, {
    PondActivity? before,
    int pageSize = 60,
  }) {
    expect(farm, 'farm');
    cursors.add(before);
    return fetch(before);
  }
}

Future<void> pumpActivity(
  WidgetTester t,
  ActivityRepository repository, {
  double width = 390,
  double scale = 1,
  GlobalKey? capture,
}) async {
  t.view.physicalSize = Size(width, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    ProviderScope(
      overrides: [pondActivityRepositoryProvider.overrideWithValue(repository)],
      child: RepaintBoundary(
        key: capture,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const PondActivityScreen(
            farmId: 'farm',
            farmName: 'Lakshmi Aqua Farm',
          ),
        ),
      ),
    ),
  );
  await t.pump();
}

Future<void> captureActivity(WidgetTester t, GlobalKey key, String name) async {
  if (Platform.environment['BLUETRACE_CAPTURE_POND_ACTIVITY'] != '1') return;
  await t.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject() as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(
      Platform.environment['BLUETRACE_POND_ACTIVITY_CAPTURE_DIR'] ??
          '../../preview/pond-activity-implemented-20261215',
    )..createSync(recursive: true);
    await File(
      '${dir.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  testWidgets('Ponds is the default dropdown; Time applies without a sheet', (
    t,
  ) async {
    await fonts(t);
    PondActivity event(String key, String pond, int hour, int session) =>
        PondActivity.fromJson({
          ...pondActivityJson(
            key,
            pond: pond,
            product: 'Avanti Starter',
            sessionNumber: session,
            sessionLabel: 'Feed $session',
          ),
          'occurred_at': DateTime.utc(2026, 12, 15, hour).toIso8601String(),
        });
    final newest = event('newest', 'Pond 2', 14, 4);
    final boundary = event('boundary', 'Pond 1', 13, 3);
    final p2older = event('p2older', 'Pond 2', 12, 2);
    final p1older = event('p1older', 'Pond 1', 11, 1);
    final repository = ActivityRepository((cursor) async {
      if (cursor == null) {
        return PondActivityPage([newest, boundary], hasMore: true);
      }
      return PondActivityPage([p2older, p1older], hasMore: false);
    });
    await pumpActivity(t, repository);
    await t.pumpAndSettle();
    final dropdown = find.byKey(const ValueKey('activity-sort-dropdown'));
    expect(
      t.widget<DropdownButton<PondActivitySort>>(dropdown).value,
      PondActivitySort.ponds,
    );
    double y(String key) =>
        t.getTopLeft(find.byKey(ValueKey('pond-activity-row-$key'))).dy;
    expect(y('boundary'), lessThan(y('newest')));
    // Name appears once per row, without extra pond group headings.
    expect(find.text('Pond 1'), findsOneWidget);
    expect(find.text('Pond 2'), findsOneWidget);
    expect(find.text('Feed 3'), findsOneWidget);
    expect(find.text('Feed 4'), findsOneWidget);
    expect(find.text('Avanti Starter'), findsNothing);
    await t.tap(find.text('Load older activity'));
    await t.pumpAndSettle();
    expect(repository.cursors.map((e) => e?.key), [null, 'boundary']);
    expect(y('boundary'), lessThan(y('p1older')));
    expect(y('p1older'), lessThan(y('newest')));
    expect(y('newest'), lessThan(y('p2older')));
    expect(find.text('Tuesday, 15 December 2026'), findsOneWidget);
    await t.tap(dropdown);
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Apply'), findsNothing);
    expect(find.text('Time'), findsOneWidget);
    final options = t.widget<DropdownButton<PondActivitySort>>(dropdown).items!;
    expect(options.map((e) => e.value), [
      PondActivitySort.ponds,
      PondActivitySort.time,
    ]);
    await t.tap(find.text('Time'));
    await t.pumpAndSettle();
    expect(y('newest'), lessThan(y('boundary')));
    expect(y('boundary'), lessThan(y('p2older')));
    expect(y('p2older'), lessThan(y('p1older')));
    await t.tap(find.byTooltip('Refresh activity'));
    await t.pumpAndSettle();
    expect(repository.cursors.last, isNull);
    expect(
      t.widget<DropdownButton<PondActivitySort>>(dropdown).value,
      PondActivitySort.time,
    );
    // Feed session text opens the same unmodified record details.
    await t.tap(find.text('Feed 4'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('pond-activity-details')), findsOneWidget);
    expect(find.text('Avanti Starter'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'four exact columns, category instead of product, grouped action dates and row details',
    (t) async {
      await fonts(t);
      final key = GlobalKey();
      final repository = ActivityRepository(
        (_) async => PondActivityPage([
          pondActivity('add'),
          pondActivity('edit', type: 'Edit', quantity: 25),
          pondActivity('delete', type: 'Delete', day: 14, quantity: 2),
          pondActivity('pond', day: 14, category: 'Pond', quantity: null),
        ], hasMore: false),
      );
      await pumpActivity(t, repository, capture: key);
      await t.pumpAndSettle();
      final labels = ['Activity', 'Product', 'Quantity', 'Name'];
      for (var i = 0; i < labels.length; i++) {
        expect(find.text(labels[i]), findsOneWidget);
        if (i > 0) {
          expect(
            t.getTopLeft(find.text(labels[i])).dx,
            greaterThan(t.getTopLeft(find.text(labels[i - 1])).dx),
          );
        }
      }
      expect(find.text('Feed 3'), findsNothing);
      expect(find.text('Tuesday, 15 December 2026'), findsOneWidget);
      expect(find.text('Monday, 14 December 2026'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
      for (final (key, type) in [
        ('add', 'Add'),
        ('edit', 'Edit'),
        ('delete', 'Delete'),
        ('pond', 'Add'),
      ]) {
        final row = find.byKey(ValueKey('pond-activity-row-$key'));
        final action = find.descendant(of: row, matching: find.text(type));
        final time = find.descendant(of: row, matching: find.text('14:02'));
        expect(time, findsOneWidget);
        expect(t.getTopLeft(time).dy, greaterThan(t.getBottomLeft(action).dy));
        expect(t.getTopLeft(time).dx, t.getTopLeft(find.text('Activity')).dx);
      }
      await captureActivity(t, key, 'activity-390');
      await t.tap(find.byKey(const ValueKey('pond-activity-row-add')));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('pond-activity-details')),
        findsOneWidget,
      );
      expect(find.text('Feed 3'), findsOneWidget);
      expect(find.text('Added by Ravi Kumar'), findsOneWidget);
      expect(find.text('14 Dec 2026'), findsOneWidget);
      await captureActivity(t, key, 'add-details-390');
      await t.tap(find.byTooltip('Close details'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('pond-activity-row-edit')));
      await t.pumpAndSettle();
      expect(find.text('Before edit'), findsOneWidget);
      expect(find.text('After edit'), findsOneWidget);
      expect(find.text('23 kg'), findsOneWidget);
      await captureActivity(t, key, 'edit-details-390');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'paging retries keep visible rows and use the last committed cursor',
    (t) async {
      var olderCalls = 0;
      final repository = ActivityRepository((cursor) async {
        if (cursor == null) {
          return PondActivityPage([pondActivity('first')], hasMore: true);
        }
        if (++olderCalls == 1) throw StateError('offline');
        return PondActivityPage([
          pondActivity('first'),
          pondActivity('older', day: 14),
        ], hasMore: false);
      });
      await pumpActivity(t, repository);
      await t.pumpAndSettle();
      await t.tap(find.text('Load older activity'));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('pond-activity-row-first')),
        findsOneWidget,
      );
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('pond-activity-row-first')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('pond-activity-row-older')),
        findsOneWidget,
      );
      expect(repository.cursors.map((e) => e?.key), [null, 'first', 'first']);
      await t.tap(find.byTooltip('Refresh activity'));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('pond-activity-row-older')),
        findsNothing,
      );
    },
  );

  testWidgets('refresh supersedes a pending older page', (t) async {
    final pending = Completer<PondActivityPage>();
    var calls = 0;
    final repository = ActivityRepository((cursor) async {
      if (++calls == 1) {
        return PondActivityPage([pondActivity('old')], hasMore: true);
      }
      if (cursor != null) return pending.future;
      return PondActivityPage([pondActivity('new')], hasMore: false);
    });
    await pumpActivity(t, repository);
    await t.pumpAndSettle();
    await t.tap(find.text('Load older activity'));
    await t.pump();
    final refresh = t.widget<RefreshIndicator>(find.byType(RefreshIndicator));
    await refresh.onRefresh();
    await t.pumpAndSettle();
    pending.complete(PondActivityPage([pondActivity('stale')], hasMore: false));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('pond-activity-row-new')), findsOneWidget);
    expect(find.byKey(const ValueKey('pond-activity-row-stale')), findsNothing);
  });

  testWidgets('loading, database update error, retry and empty state', (
    t,
  ) async {
    final pending = Completer<PondActivityPage>();
    var calls = 0;
    final repository = ActivityRepository((_) {
      if (++calls == 1) return pending.future;
      return Future.value(const PondActivityPage([], hasMore: false));
    });
    await pumpActivity(t, repository);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.completeError(
      const PostgrestException(message: 'Missing RPC', code: 'PGRST202'),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('latest database update'), findsOneWidget);
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(find.text('No Pond Activity yet'), findsOneWidget);
  });

  for (final layout in [(320.0, 1.0), (320.0, 2.0), (600.0, 1.0)]) {
    testWidgets(
      'long categories, pond names, amounts and edit details fit at $layout',
      (t) async {
        final key = GlobalKey();
        await fonts(t);
        await pumpActivity(
          t,
          ActivityRepository(
            (_) async => PondActivityPage([
              pondActivity(
                'long',
                type: 'Edit',
                category: 'Nursery shift',
                quantity: 125000,
                pond: 'North eastern preparation pond with a long name',
              ),
            ], hasMore: false),
          ),
          width: layout.$1,
          scale: layout.$2,
          capture: key,
        );
        await t.pumpAndSettle();
        await captureActivity(
          t,
          key,
          'activity-${layout.$1.toInt()}-scale-${layout.$2}',
        );
        await t.tap(
          find.descendant(
            of: find.byKey(const ValueKey('pond-activity-row-long')),
            matching: find.text('Edit'),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('Before edit'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
}
