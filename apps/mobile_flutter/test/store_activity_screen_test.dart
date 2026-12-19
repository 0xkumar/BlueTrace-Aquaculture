import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/store_activity_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_activity.dart';
import 'package:aqualedger_mobile/features/farmer/store_activity_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Activity extends StoreActivityRepository {
  _Activity(this.fetch)
    : super(
        demo: true,
        inventory: InventoryRepository(demo: true),
        pl: StorePlRepository(demo: true),
      );
  final Future<StoreActivityPage> Function(StoreActivity?) fetch;
  final List<StoreActivity?> cursors = [];
  @override
  Future<StoreActivityPage> load(
    String farm, {
    StoreActivity? before,
    int pageSize = 60,
  }) {
    expect(farm, 'farm');
    cursors.add(before);
    return fetch(before);
  }
}

StoreActivity _event(
  String key,
  String type,
  int day, {
  String actor = 'Ravi Kumar',
}) => StoreActivity.fromJson(
  demoStoreActivity(
    key: key,
    farm: 'farm',
    type: type,
    actor: actor,
    at: DateTime.utc(2026, 11, day, 15, 24),
    before: type.contains('edited') || type.contains('deleted')
        ? {
            'name': 'Avanthi Bact',
            'category': 'Probiotics',
            'quantity': 10,
            'unit': 'kg',
            'package_weight': 1,
            'package_unit': 'bottles',
            'total_cost': 1200,
            'record_date': '2026-11-27',
            'added_by': 'Rajesh',
            'added_display': '27 Nov 2026, 9:20 AM',
          }
        : null,
    after: type.contains('deleted')
        ? null
        : {
            'name': 'Avanthi Bact',
            'category': 'Probiotics',
            'quantity': 8,
            'unit': 'kg',
            'package_weight': 1,
            'package_unit': 'bottles',
            'total_cost': 1200,
            'record_date': '2026-11-27',
            'added_by': 'Rajesh',
            'added_display': '27 Nov 2026, 9:20 AM',
          },
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final family in ['Noto Sans', 'Discussion Sans', 'Manrope']) {
      final font = FontLoader(family)
        ..addFont(
          Future.value(
            ByteData.sublistView(
              await File(
                family == 'Manrope'
                    ? 'assets/fonts/Manrope-Variable.ttf'
                    : 'assets/fonts/NotoSans-Regular.ttf',
              ).readAsBytes(),
            ),
          ),
        );
      if (family == 'Noto Sans') {
        font.addFont(
          Future.value(
            ByteData.sublistView(
              await File('assets/fonts/NotoSans-Bold.ttf').readAsBytes(),
            ),
          ),
        );
      }
      await font.load();
    }
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  Future<void> pump(
    WidgetTester t,
    _Activity repo, {
    double width = 390,
    double scale = 1,
    GlobalKey? boundary,
  }) async {
    t.view.physicalSize = Size(width, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      ProviderScope(
        overrides: [storeActivityRepositoryProvider.overrideWithValue(repo)],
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
            home: const StoreActivityScreen(
              farmId: 'farm',
              farmName: 'Bluewater Farm',
            ),
          ),
        ),
      ),
    );
    await t.pump();
  }

  testWidgets(
    'read-only rows group by date with activity, product and user on the same row',
    (t) async {
      final repo = _Activity(
        (_) async => StoreActivityPage([
          _event('a', 'purchase_deleted', 27),
          _event('b', 'purchase_edited', 27),
          _event('c', 'purchase_added', 26, actor: 'Lakshmi'),
        ], hasMore: false),
      );
      await pump(t, repo);
      await t.pumpAndSettle();
      expect(find.text('Friday, 27 November 2026'), findsOneWidget);
      expect(find.text('Thursday, 26 November 2026'), findsOneWidget);
      expect(find.text('Store Activity'), findsOneWidget);
      expect(find.text('Activity'), findsOneWidget);
      expect(find.text('Product'), findsOneWidget);
      expect(find.text('Time'), findsNothing);
      expect(find.text('User name'), findsOneWidget);
      final row = find.byKey(const ValueKey('a'));
      final type = find.descendant(of: row, matching: find.text('Delete'));
      final time = find.descendant(
        of: row,
        matching: find.text('Avanthi Bact'),
      );
      final actor = find.descendant(of: row, matching: find.text('Ravi Kumar'));
      expect(t.getTopLeft(type).dy, t.getTopLeft(time).dy);
      expect(t.getTopLeft(time).dy, t.getTopLeft(actor).dy);
      expect(
        t.getTopLeft(type).dx,
        t.getTopLeft(find.byKey(const ValueKey('activity-column-heading'))).dx,
      );
      expect(t.getTopLeft(time).dx, t.getTopLeft(find.text('Product')).dx);
      expect(t.getTopLeft(actor).dx, t.getTopLeft(find.text('User name')).dx);
      expect(find.byType(TextField), findsNothing);
      expect(find.byIcon(Icons.edit), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('loading, failure, retry, empty state and refresh work', (
    t,
  ) async {
    final pending = Completer<StoreActivityPage>();
    var call = 0;
    final repo = _Activity((_) {
      call++;
      if (call == 1) return pending.future;
      if (call == 2) return Future.error(StateError('offline'));
      return Future.value(const StoreActivityPage([], hasMore: false));
    });
    await pump(t, repo);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.completeError(StateError('offline'));
    await t.pumpAndSettle();
    expect(
      find.text('Could not load Store activity. Try again.'),
      findsOneWidget,
    );
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(find.text('No Store activity yet'), findsOneWidget);
    await t.tap(find.byTooltip('Refresh activity'));
    await t.pumpAndSettle();
    expect(repo.cursors, hasLength(4));
  });

  testWidgets(
    'older page retry keeps cursor and one date band; refresh resets cursor',
    (t) async {
      var failed = false;
      final repo = _Activity((before) async {
        if (before == null) {
          return StoreActivityPage([
            _event('a', 'purchase_deleted', 27),
          ], hasMore: true);
        }
        if (!failed) {
          failed = true;
          throw StateError('offline');
        }
        return StoreActivityPage([
          _event('b', 'purchase_added', 27),
        ], hasMore: false);
      });
      await pump(t, repo);
      await t.pumpAndSettle();
      await t.tap(find.text('Load older activity'));
      await t.pumpAndSettle();
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(find.text('Friday, 27 November 2026'), findsOneWidget);
      expect(find.text('Add'), findsOneWidget);
      expect(repo.cursors.map((r) => r?.key), [null, 'a', 'a']);
      await t.tap(find.byTooltip('Refresh activity'));
      await t.pumpAndSettle();
      expect(repo.cursors.last, isNull);
      expect(find.text('Add'), findsNothing);
    },
  );

  testWidgets(
    'compact layout renders at normal and narrow widths with larger text',
    (t) async {
      for (final (width, scale) in [(390.0, 1.0), (320.0, 1.5)]) {
        final boundary = GlobalKey();
        final repo = _Activity(
          (_) async => StoreActivityPage([
            _event('1', 'purchase_deleted', 27),
            _event('2', 'purchase_edited', 27, actor: 'Lakshmi'),
            _event('3', 'purchase_added', 27),
            _event('4', 'stock_blocked', 27),
            _event('5', 'pack_retired', 26, actor: 'Lakshmi'),
            _event(
              '6',
              'stock_removal_reversed',
              26,
              actor: 'Venkata Satyanarayana',
            ),
            _event('7', 'purchase_added', 26),
            _event('8', 'stock_removed', 25),
          ], hasMore: false),
        );
        await pump(t, repo, width: width, scale: scale, boundary: boundary);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('Venkata Satyanarayana'), findsOneWidget);
        await t.runAsync(() async {
          final picture =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await picture.toByteData(
            format: ui.ImageByteFormat.png,
          );
          final directory = Directory(
            Platform.environment['BLUETRACE_STORE_ACTIVITY_CAPTURE_DIR'] ??
                '../../preview/store-activity-implemented',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/activity-${width.toInt()}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          picture.dispose();
        });
        await t.tap(find.byKey(const ValueKey('2')));
        await t.pumpAndSettle();
        expect(
          t
              .getSize(find.byKey(const ValueKey('store-activity-details')))
              .height,
          422,
        );
        expect(find.text('Before edit'), findsOneWidget);
        expect(find.text('After edit'), findsOneWidget);
        expect(find.text('10 kg'), findsOneWidget);
        expect(find.text('8 kg'), findsOneWidget);
        expect(find.textContaining('Added by Rajesh'), findsOneWidget);
        expect(find.text('Quantity: 10 kg to 8 kg'), findsOneWidget);
        expect(find.textContaining('Time of change'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(t.takeException(), isNull);
        await t.runAsync(() async {
          final picture =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await picture.toByteData(
            format: ui.ImageByteFormat.png,
          );
          await File(
            '../../preview/store-activity-implemented/details-${width.toInt()}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          picture.dispose();
        });
        await t.ensureVisible(find.textContaining('Time of change'));
        await t.pumpAndSettle();
        expect(
          t.getTopLeft(find.textContaining('Time of change')).dy,
          lessThan(844),
        );
        await t.tap(find.byTooltip('Close details'));
        await t.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('store-activity-details')),
          findsNothing,
        );
        await t.pumpWidget(const SizedBox());
      }
    },
  );
  testWidgets(
    'older logs without snapshots explain missing history without inventing values',
    (t) async {
      final old = StoreActivity.fromJson(
        demoStoreActivity(
          key: 'old',
          farm: 'farm',
          type: 'purchase_edited',
          actor: 'Rajesh',
          at: DateTime.utc(2026, 11, 27),
        ),
      );
      await pump(
        t,
        _Activity((_) async => StoreActivityPage([old], hasMore: false)),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('old')));
      await t.pumpAndSettle();
      expect(
        find.text('Purchase details were not saved for this older activity.'),
        findsOneWidget,
      );
      expect(find.text('10 kg'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
