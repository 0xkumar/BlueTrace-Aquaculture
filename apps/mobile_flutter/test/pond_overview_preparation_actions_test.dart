import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_edit_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_preparation_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/features/farmer/pond_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pond_overview_screen_test.dart' as overview;
import 'pond_preparation_overview_test.dart' show preparationPond;
import 'pond_preparation_ui_test.dart' show fonts;

const pondId = overview.overviewPondId;
const startButton = ValueKey('pond-overview-start-cycle');
const menuButton = ValueKey('pond-overview-menu');
const farms = [FarmChoice('overview-farm', 'Lakshmi Aqua Farm')];

Map<String, dynamic> localPond(String id, String name) => {
  'id': id,
  'farm_id': 'overview-farm',
  'name': name,
  'species': 'VANNAMEI',
  'status': 'ACTIVE',
  'stocking_date': null,
  'purchased_pl': 0,
  'bonus_pl': 0,
  'check_tray_count': 0,
  'area': 1.0,
  'area_unit': 'acre',
  'area_square_meters': 4046.8564224,
  'depth': 5.0,
  'depth_unit': 'feet',
  'depth_meters': 1.524,
};

Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  if (Platform.environment['BLUETRACE_CAPTURE_PREPARATION_ACTIONS'] != '1') {
    return;
  }
  await tester.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject() as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final folder = Directory(
      '../../preview/pond-preparation-actions-implemented-20261215',
    )..createSync(recursive: true);
    await File(
      '${folder.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> openEdit(WidgetTester tester) async {
  await tester.tap(find.byKey(menuButton));
  await tester.pumpAndSettle();
  expect(find.text('Edit Pond'), findsOneWidget);
  expect(find.text('Edit Cycle'), findsNothing);
  expect(find.text('Viewing access'), findsNothing);
  await tester.tap(find.text('Edit Pond'));
  await tester.pumpAndSettle();
  expect(find.byType(EditPondScreen), findsOneWidget);
  expect(
    tester
        .widget<TextField>(find.byKey(const ValueKey('edit-pond-name')))
        .controller!
        .text,
    'Pond A1',
  );
}

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode(localPond(pondId, 'Pond A1')),
        jsonEncode(localPond('other-pond', 'Other pond')),
      ],
      PondPreparationRepository.demoKey: [
        jsonEncode({
          'id': 'prep',
          'pond_id': pondId,
          'crop_id': null,
          'first_record_date': '2026-12-01',
        }),
      ],
      PondPreparationRepository.recordKeys['expenses']!: [
        jsonEncode({
          'id': 'expense',
          'pond_id': pondId,
          'preparation_id': 'prep',
          'expense_date': '2026-12-01',
          'type': 'Labour',
          'amount': 150,
        }),
      ],
    }),
  );

  for (final (name, size, scale) in [
    ('phone', const Size(390, 844), 1.0),
    ('narrow-large', const Size(320, 844), 1.6),
    ('tablet', const Size(768, 1024), 1.0),
  ]) {
    testWidgets(
      'preparation bottom action and single-item menu remain usable at $name',
      (tester) async {
        await fonts(tester);
        final boundary = GlobalKey();
        final router = await overview.pumpOverview(
          tester,
          pond: preparationPond(),
          size: size,
          textScale: scale,
          farmsLoader: () async => farms,
          captureBoundary: boundary,
        );
        final button = find.byKey(startButton);
        expect(button.hitTestable(), findsOneWidget);
        final before = tester.getRect(button);
        await capture(tester, boundary, 'preparation-$name');
        await tester.drag(
          find.byKey(const ValueKey('pond-overview-scroll')),
          const Offset(0, -450),
        );
        await tester.pumpAndSettle();
        expect(tester.getRect(button), before);
        final harvest = find.byKey(const ValueKey('pond-action-Harvest'));
        await tester.ensureVisible(harvest);
        await tester.pumpAndSettle();
        expect(
          tester.getBottomRight(harvest).dy,
          lessThanOrEqualTo(before.top),
        );
        await tester.tap(find.byKey(menuButton));
        await tester.pumpAndSettle();
        expect(find.byType(PopupMenuItem<String>), findsOneWidget);
        expect(find.text('Edit Pond'), findsOneWidget);
        expect(find.text('Edit Cycle'), findsNothing);
        expect(find.text('Viewing access'), findsNothing);
        await capture(tester, boundary, 'menu-$name');
        router.pop();
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(
          router.state.uri.toString(),
          '/farmer/quick-input/start-cycle?pond=$pondId',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'starting a cycle refreshes the overview and restores the running menu',
    (tester) async {
      var pond = preparationPond();
      final router = await overview.pumpOverview(
        tester,
        pondsLoader: () async => [pond],
        farmsLoader: () async => farms,
      );
      await tester.tap(find.byKey(startButton));
      await tester.pumpAndSettle();
      pond = overview.overviewPond(doc: 0);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Running'), findsOneWidget);
      expect(find.byKey(startButton), findsNothing);
      await tester.tap(find.byKey(menuButton));
      await tester.pumpAndSettle();
      for (final option in ['Edit Cycle', 'Edit Pond', 'Viewing access']) {
        expect(find.text(option), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'never-stocked pond edits save, refresh the overview and preserve preparation',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final expenses = prefs.getStringList(
        PondPreparationRepository.recordKeys['expenses']!,
      );
      final repository = PondEditRepository(demo: true);
      final original = await repository.context(pondId);
      expect(original.cycle, isNull);
      expect(original.canEditStocking, isFalse);
      await overview.pumpOverview(
        tester,
        pondsLoader: DemoAppRepository().farmerPonds,
        farmsLoader: () async => farms,
        editRepository: repository,
      );
      await openEdit(tester);
      await tester.enterText(
        find.byKey(const ValueKey('edit-pond-name')),
        'Renamed Pond',
      );
      await tester.enterText(
        find.byKey(const ValueKey('edit-pond-area')),
        '1.50',
      );
      await tester.enterText(
        find.byKey(const ValueKey('edit-pond-depth')),
        '6',
      );
      await tester.tap(find.byKey(const ValueKey('save-pond-edit')));
      await tester.pumpAndSettle();
      expect(find.byType(EditPondScreen), findsNothing);
      expect(find.text('Renamed Pond'), findsOneWidget);
      expect(find.text('Area  1.50 acres'), findsOneWidget);
      expect(find.byKey(startButton).hitTestable(), findsOneWidget);
      final saved = await repository.context(pondId);
      expect(saved.pond['name'], 'Renamed Pond');
      expect(saved.pond['depth'], 6);
      expect(saved.cycle, isNull);
      expect(saved.pond['stocking_date'], isNull);
      expect(saved.pond['purchased_pl'], 0);
      expect(
        prefs.getStringList(PondPreparationRepository.recordKeys['expenses']!),
        expenses,
      );
      expect(find.text('₹150', findRichText: true), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('cancelling a pond edit leaves saved details unchanged', (
    tester,
  ) async {
    final repository = PondEditRepository(demo: true);
    final original = (await repository.context(pondId)).pond;
    await overview.pumpOverview(
      tester,
      pondsLoader: DemoAppRepository().farmerPonds,
      farmsLoader: () async => farms,
      editRepository: repository,
    );
    await openEdit(tester);
    await tester.enterText(
      find.byKey(const ValueKey('edit-pond-name')),
      'Not saved',
    );
    await tester.tap(find.byTooltip('Back').last);
    await tester.pumpAndSettle();
    expect(find.byType(EditPondScreen), findsNothing);
    expect(find.text('Pond A1'), findsOneWidget);
    expect((await repository.context(pondId)).pond, original);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'invalid and duplicate pond edits retain the form and original record',
    (tester) async {
      final repository = PondEditRepository(demo: true);
      final original = (await repository.context(pondId)).pond;
      await overview.pumpOverview(
        tester,
        pondsLoader: DemoAppRepository().farmerPonds,
        farmsLoader: () async => farms,
        editRepository: repository,
      );
      await openEdit(tester);
      await tester.enterText(
        find.byKey(const ValueKey('edit-pond-depth')),
        '-1',
      );
      await tester.tap(find.byKey(const ValueKey('save-pond-edit')));
      await tester.pumpAndSettle();
      expect(find.byType(EditPondScreen), findsOneWidget);
      expect((await repository.context(pondId)).pond, original);
      await tester.enterText(
        find.byKey(const ValueKey('edit-pond-depth')),
        '5',
      );
      await tester.enterText(
        find.byKey(const ValueKey('edit-pond-name')),
        'Other pond',
      );
      await tester.tap(find.byKey(const ValueKey('save-pond-edit')));
      await tester.pumpAndSettle();
      expect(find.byType(EditPondScreen), findsOneWidget);
      expect((await repository.context(pondId)).pond, original);
      final error = find.text(
        'A pond with this name already exists in this farm. Choose a different pond name.',
      );
      await tester.ensureVisible(error);
      await tester.pumpAndSettle();
      expect(error, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
