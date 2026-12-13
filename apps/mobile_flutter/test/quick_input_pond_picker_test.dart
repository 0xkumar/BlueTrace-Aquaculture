import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_selection_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/core/widgets/session_draft.dart';
import 'package:aqualedger_mobile/core/data/session_drafts.dart';
import 'package:aqualedger_mobile/features/farmer/quick_cycle_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_feed_form.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_menu.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pond_preparation_ui_test.dart' show fonts;
import 'record_form_test_support.dart'
    show
        recordFeedPurchase,
        addRecord,
        chooseRecordProduct,
        recordQuantity,
        saveRecordForm;
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';

class PickerTestRepository extends PondSelectionRepository {
  PickerTestRepository(this.loader) : super(demo: true);
  final Future<List<PondSelection>> Function(List<QuickPond>) loader;
  @override
  Future<List<PondSelection>> options(List<QuickPond> ponds) => loader(ponds);
}

Map<String, dynamic> pickerPond(int i, {String? day, String farm = 'farm'}) => {
  'id': 'p$i',
  'name': 'Pond $i',
  'farm_id': farm,
  'species': 'VANNAMEI',
  'status': 'ACTIVE',
  'stocking_date': day,
  'purchased_pl': day == null ? 0 : 10000,
  'bonus_pl': 0,
  'check_tray_count': 4,
};
void seedPicker() => SharedPreferences.setMockInitialValues({
  QuickInputRepository.pondsKey: [
    jsonEncode(pickerPond(1, day: '2026-01-20')),
    jsonEncode(pickerPond(2, day: '2026-10-09')),
    jsonEncode(pickerPond(3, day: '2026-10-16')),
    jsonEncode(pickerPond(4)),
    jsonEncode(pickerPond(5, day: '2026-10-14')),
  ],
  QuickInputRepository.cyclesKey: [
    for (final (id, pond, day, closed) in [
      ('c1', 'p1', '2026-01-20', false),
      ('c2-old', 'p2', '2026-01-01', true),
      ('c2', 'p2', '2026-10-09', false),
      ('c3', 'p3', '2026-10-16', false),
      ('c5-old1', 'p5', '2026-01-01', true),
      ('c5-old2', 'p5', '2026-05-01', true),
      ('c5', 'p5', '2026-10-14', false),
    ])
      jsonEncode({
        'id': id,
        'pond_id': pond,
        'stocking_date': day,
        'closed_at': closed ? '${day}T12:00:00Z' : null,
      }),
  ],
  'aqualedger.demo.farm.v1': 'kokkiligadda farma',
});

Future<({ProviderContainer container, GoRouter router, GlobalKey boundary})>
mountPicker(
  WidgetTester t, {
  QuickInputKind kind = QuickInputKind.feed,
  String? initialPond,
  Size size = const Size(390, 844),
  double scale = 1,
  bool menu = false,
  bool start = false,
  PondSelectionRepository? selections,
  Future<List<QuickPond>> Function()? ponds,
  bool settle = true,
  bool oldDraft = false,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final container = ProviderContainer(
    overrides: [
      quickInputRepositoryProvider.overrideWithValue(
        QuickInputRepository(demo: true),
      ),
      inventoryRepositoryProvider.overrideWithValue(
        InventoryRepository(demo: true),
      ),
      appRepositoryProvider.overrideWithValue(DemoAppRepository()),
      if (selections != null)
        pondSelectionRepositoryProvider.overrideWithValue(selections),
      if (ponds != null) quickPondsProvider.overrideWith((ref) => ponds()),
    ],
  );
  addTearDown(container.dispose);
  if (oldDraft) {
    container
        .read(sessionDraftStoreProvider)
        .write(
          'quick-input/page/QuickInputKind.feed/null/null/null/null',
          SessionDraftSnapshot(
            text: {},
            values: {
              'pondId': 'p2',
              'visited': <String>{'p2'},
              'tab': 1,
            },
          ),
        );
  }
  final router = GoRouter(
    initialLocation: menu
        ? '/'
        : start
        ? '/start'
        : '/record',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showQuickInput(context),
              child: const Text('Quick Input'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/record',
        builder: (_, _) =>
            QuickInputScreen(kind: kind, initialPondId: initialPond),
      ),
      GoRoute(
        path: '/farmer/quick-input/feed',
        builder: (_, _) => const QuickInputScreen(kind: QuickInputKind.feed),
      ),
      GoRoute(path: '/start', builder: (_, _) => const QuickCycleScreen()),
    ],
  );
  addTearDown(router.dispose);
  final boundary = GlobalKey();
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AquaTheme.light,
        debugShowCheckedModeBanner: false,
        routerConfig: router,
        builder: (context, child) => RepaintBoundary(
          key: boundary,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              padding: const EdgeInsets.only(top: 28, bottom: 24),
            ),
            child: SessionDraftScope(
              store: container.read(sessionDraftStoreProvider),
              child: child!,
            ),
          ),
        ),
      ),
    ),
  );
  if (settle) {
    await t.pumpAndSettle();
  } else {
    await t.pump(const Duration(milliseconds: 400));
  }
  return (container: container, router: router, boundary: boundary);
}

void main() {
  setUp(seedPicker);

  testWidgets(
    'Quick Input menu Feed requires explicit selection and opens only that pond',
    (t) async {
      final host = await mountPicker(t, menu: true);
      await t.tap(find.text('Quick Input'));
      await t.pumpAndSettle();
      await t.tap(find.text('Feed'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('pond-picker-sheet')), findsOneWidget);
      expect(find.text('Pond 1 - Cycle1 - 20/01/2026'), findsOneWidget);
      expect(find.text('Pond 2 - Cycle2 - 09/10/2026'), findsOneWidget);
      expect(find.text('Pond 4 - Not started'), findsOneWidget);
      expect(find.byType(QuickFeedForm), findsNothing);
      expect(
        t.getSize(find.byKey(const ValueKey('pond-picker-sheet'))).height,
        closeTo(844 * .4, .001),
      );
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(find.text('Select Pond First'), findsOneWidget);
      expect(find.byType(QuickFeedForm), findsNothing);
      await t.tap(find.byKey(const ValueKey('quick-input-pond-selector')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('choose-pond-p2')));
      await t.pumpAndSettle();
      final field = t.widget<AquaDropdownButton<String>>(
        find.byKey(const ValueKey('quick-input-pond-selector')),
      );
      expect(field.value, 'p2');
      expect(find.byType(QuickFeedForm), findsOneWidget);
      expect(host.router.state.uri.path, '/farmer/quick-input/feed');
      expect(t.takeException(), isNull);
    },
  );

  for (final kind in QuickInputKind.values.where(
    (kind) => kind != QuickInputKind.close,
  )) {
    testWidgets(
      '${kind.name} begins with the picker, never an arbitrary pond',
      (t) async {
        await mountPicker(t, kind: kind);
        expect(find.byKey(const ValueKey('pond-picker-sheet')), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('choose-pond-p2')));
        await t.pumpAndSettle();
        expect(
          t
              .widget<AquaDropdownButton<String>>(
                find.byKey(const ValueKey('quick-input-pond-selector')),
              )
              .value,
          'p2',
        );
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text(kind.title),
          ),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'explicit pond route bypasses initial picker; ready Feed remains locked',
    (t) async {
      await mountPicker(t, initialPond: 'p4');
      expect(find.byKey(const ValueKey('pond-picker-sheet')), findsNothing);
      expect(find.byType(PondInputStockingLock), findsOneWidget);
      expect(find.text('Pond 4 - Not started'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'old page drafts never preselect a pond or change the requested Feed tab',
    (t) async {
      await mountPicker(t, oldDraft: true);
      expect(find.byKey(const ValueKey('pond-picker-sheet')), findsOneWidget);
      expect(find.byType(QuickFeedForm), findsNothing);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(find.text('Select Pond First'), findsOneWidget);
      expect(find.byType(QuickFeedForm), findsNothing);
      await t.tap(find.byKey(const ValueKey('quick-input-pond-selector')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('choose-pond-p1')));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Add Feed Data'),
        ),
        findsOneWidget,
      );
      expect(
        t
            .widget<AquaDropdownButton<String>>(
              find.byKey(const ValueKey('quick-input-pond-selector')),
            )
            .value,
        'p1',
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Feed saves only to the explicitly selected pond', (t) async {
    await InventoryRepository(
      demo: true,
    ).purchase(recordFeedPurchase(), 'picker-feed-stock');
    await mountPicker(t);
    await t.tap(find.byKey(const ValueKey('choose-pond-p2')));
    await t.pumpAndSettle();
    await addRecord(t);
    await chooseRecordProduct(t, 'Avanti · Feed 2');
    await t.enterText(recordQuantity(), '3');
    await saveRecordForm(t);
    final repo = QuickInputRepository(demo: true);
    expect((await repo.feedDay('p2', storePlToday())).total, 3);
    expect((await repo.feedDay('p1', storePlToday())).total, 0);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'loading does not open a form and errors can retry inside the sheet',
    (t) async {
      final pending = Completer<List<PondSelection>>();
      var calls = 0;
      final repository = PickerTestRepository((ponds) async {
        if (++calls == 1) return pending.future;
        return PondSelectionRepository(demo: true).options(ponds);
      });
      await mountPicker(t, selections: repository, settle: false);
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(QuickFeedForm), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      pending.completeError(StateError('offline'));
      await t.pumpAndSettle();
      expect(find.textContaining('Could not load your ponds'), findsOneWidget);
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('choose-pond-p2')), findsOneWidget);
      expect(find.byType(QuickFeedForm), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'only one pond still requires a tap; empty ponds never choose a form',
    (t) async {
      final raw = [QuickPond(pickerPond(4))];
      final host = await mountPicker(t, ponds: () async => raw);
      expect(find.byType(QuickFeedForm), findsNothing);
      expect(find.text('Pond 4 - Not started'), findsOneWidget);
      raw.clear();
      host.container.invalidate(quickPondsProvider);
      await t.pumpAndSettle();
      expect(find.text('No running or ready ponds'), findsOneWidget);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(find.byType(QuickFeedForm), findsNothing);
    },
  );

  testWidgets(
    'farm change clears the pond and restricts the sheet to the chosen farm',
    (t) async {
      final rows = [
        QuickPond({
          ...pickerPond(1, day: '2026-01-20'),
          'farms': {'name': 'Farm A'},
        }),
        QuickPond({
          ...pickerPond(2, day: '2026-10-09', farm: 'farm-b'),
          'farms': {'name': 'Farm B'},
        }),
      ];
      await mountPicker(t, ponds: () async => rows);
      await t.tap(find.byKey(const ValueKey('choose-pond-p1')));
      await t.pumpAndSettle();
      final farm = t.widget<AquaDropdownButton<String>>(
        find.byType(AquaDropdownButton<String>).first,
      );
      farm.onChanged!('farm-b');
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('choose-pond-p1')), findsNothing);
      expect(find.byKey(const ValueKey('choose-pond-p2')), findsOneWidget);
      expect(find.byType(QuickFeedForm), findsNothing);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(
        t
            .widget<AquaDropdownButton<String>>(
              find.byKey(const ValueKey('quick-input-pond-selector')),
            )
            .value,
        isNull,
      );
    },
  );

  testWidgets('a removed pond returned by a stale sheet is rejected', (
    t,
  ) async {
    final rows = [QuickPond(pickerPond(1, day: '2026-01-20'))];
    final host = await mountPicker(t, ponds: () async => rows);
    final old = (await host.container.read(
      pondSelectionsProvider.future,
    )).single;
    rows.clear();
    host.container.invalidate(quickPondsProvider);
    await t.pumpAndSettle();
    host.router.pop(old);
    await t.pumpAndSettle();
    expect(find.byType(QuickFeedForm), findsNothing);
    expect(
      find.text('This pond changed. Choose the pond again.'),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'Close Cycle shows only running ponds and keeps the confirmation',
    (t) async {
      await mountPicker(t, kind: QuickInputKind.close);
      expect(find.byKey(const ValueKey('pond-picker-sheet')), findsOneWidget);
      expect(find.text('Pond 4 - Not started'), findsNothing);
      await t.tap(find.byKey(const ValueKey('choose-pond-p2')));
      await t.pumpAndSettle();
      expect(find.text('Close Pond 2?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(
        (await QuickInputRepository(
          demo: true,
        ).ponds()).where((p) => p.id == 'p2').single.active,
        isTrue,
      );
    },
  );

  testWidgets('Start Cycle offers only ready ponds through the same sheet', (
    t,
  ) async {
    await mountPicker(t, start: true);
    expect(find.byKey(const ValueKey('pond-picker-sheet')), findsOneWidget);
    expect(find.text('Pond 4 - Not started'), findsOneWidget);
    expect(find.textContaining('Cycle1 -'), findsNothing);
    await t.tap(find.byKey(const ValueKey('choose-pond-p4')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('cycle-total-seed')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final (name, size, scale) in [
    ('phone', const Size(390, 844), 1.0),
    ('narrow-large', const Size(320, 844), 1.5),
    ('tablet', const Size(768, 1024), 1.0),
  ]) {
    testWidgets('approved actual picker render $name and back cancellation', (
      t,
    ) async {
      await fonts(t);
      final host = await mountPicker(t, size: size, scale: scale);
      expect(t.takeException(), isNull);
      if (Platform.environment['BLUETRACE_CAPTURE_POND_PICKER'] == '1') {
        await t.runAsync(() async {
          final image =
              await (host.boundary.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory(
            '../../preview/quick-input-pond-picker-implemented-20261206',
          )..createSync(recursive: true);
          await File(
            '${dir.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      host.router.pop();
      await t.pumpAndSettle();
      expect(find.text('Select Pond First'), findsOneWidget);
      expect(find.byType(QuickFeedForm), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
