import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_preparation_provider.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/features/farmer/pond_preparation_history.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'pond_overview_screen_test.dart' as overview;
import 'cycle_overview_slides_test.dart' as archive_fixture;
import 'fixtures/phase_history.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_screen.dart';

final captureEnabled =
    Platform.environment['BLUETRACE_CAPTURE_PREPARATION'] == '1';
Future<void> fonts(WidgetTester tester) async {
  await tester.runAsync(() async {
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
}

Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  if (!captureEnabled) return;
  await tester.runAsync(() async {
    final img =
        await (key.currentContext!.findRenderObject() as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(
      Platform.environment['BLUETRACE_PREPARATION_CAPTURE_DIR'] ??
          '../../preview/pond-preparation-implemented-20261205',
    );
    await dir.create(recursive: true);
    await File(
      '${dir.path}/$name.png',
    ).writeAsBytes(data!.buffer.asUint8List());
    img.dispose();
  });
}

Future<void> pumpInput(
  WidgetTester tester, {
  required GlobalKey boundary,
  required Size size,
  required double scale,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        quickInputRepositoryProvider.overrideWithValue(
          QuickInputRepository(demo: true),
        ),
        inventoryRepositoryProvider.overrideWithValue(
          InventoryRepository(demo: true),
        ),
        seedFarmsProvider.overrideWith(
          (ref) async => const [FarmChoice('farm', 'Lakshmi Aqua Farm')],
        ),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => RepaintBoundary(
          key: boundary,
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
        home: const QuickInputScreen(
          kind: QuickInputKind.treatment,
          initialPondId: 'prep-pond',
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode({
          'id': 'prep-pond',
          'name': 'Pond A1',
          'farm_id': 'farm',
          'status': 'ACTIVE',
          'species': 'VANNAMEI',
          'stocking_date': null,
          'purchased_pl': 0,
          'bonus_pl': 0,
        }),
      ],
      'aqualedger.demo.farm.v1': 'Lakshmi Aqua Farm',
    }),
  );
  for (final config in [(390.0, 844.0, 1.0), (320.0, 740.0, 1.4)]) {
    final suffix = '${config.$1.toInt()}';
    testWidgets('Preparation inputs and locked Feed at $suffix', (
      tester,
    ) async {
      await fonts(tester);
      final key = GlobalKey();
      await pumpInput(
        tester,
        boundary: key,
        size: Size(config.$1, config.$2),
        scale: config.$3,
      );
      expect(
        find.textContaining('Before stocking · Pond preparation'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('save-treatment')), findsOneWidget);
      await capture(tester, key, 'treatment-$suffix');
      await tester.ensureVisible(find.text('Feed').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Feed').first);
      await tester.pumpAndSettle();
      expect(find.byType(PondInputStockingLock), findsOneWidget);
      expect(find.text('Start Cycle'), findsOneWidget);
      expect(
        find.textContaining('You can record this before stocking'),
        findsNothing,
      );
      expect(
        find.textContaining('These records will be included'),
        findsNothing,
      );
      await capture(tester, key, 'feed-locked-$suffix');
      final tab = find.text('Expenses');
      await tester.ensureVisible(tab);
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(find.byType(PondInputStockingLock), findsNothing);
      expect(
        find.textContaining('Before stocking · Pond preparation'),
        findsOneWidget,
      );
      await capture(tester, key, 'expenses-$suffix');
      expect(tester.takeException(), isNull);
    });
    testWidgets('Ready overview preparation summary and locks at $suffix', (
      tester,
    ) async {
      await fonts(tester);
      final key = GlobalKey();
      await overview.pumpOverview(
        tester,
        pond: overview.overviewPond(stocked: false),
        size: Size(config.$1, config.$2),
        textScale: config.$3,
        captureBoundary: key,
      );
      expect(
        find.byKey(const ValueKey('pond-preparation-message')),
        findsOneWidget,
      );
      expect(find.text('Start Cycle').hitTestable(), findsOneWidget);
      expect(find.text('Vannamei'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Icon && w.icon == Icons.lock_outline_rounded && w.size == 17,
        ),
        findsNWidgets(3),
      );
      await capture(tester, key, 'ready-overview-$suffix');
      await tester.ensureVisible(find.text('Pond Insights'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pond Insights'));
      await tester.pumpAndSettle();
      expect(
        find.text('Pond Insights is available after stocking.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'History Preparation excludes stocking-day records and redacts money',
    (tester) async {
      await fonts(tester);
      final key = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondPreparationHistoryProvider('pond').overrideWith(
              (ref) async => {
                'stocking_date': '2026-12-05',
                'can_write_records': false,
                'can_view_financials': false,
                'applications': [
                  {
                    'id': 'old',
                    'treatment_date': '2026-12-04',
                    'display_name_snapshot': 'Bleaching',
                    'quantity': 2,
                    'unit': 'kg',
                    'category_snapshot': 'Chemicals',
                  },
                  {
                    'id': 'same',
                    'treatment_date': '2026-12-05',
                    'display_name_snapshot': 'Stocking day treatment',
                    'quantity': 1,
                    'unit': 'kg',
                  },
                ],
              },
            ),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: Scaffold(
              appBar: AppBar(title: const Text('Pond History')),
              body: RepaintBoundary(
                key: key,
                child: const PondPreparationHistory(
                  pondId: 'pond',
                  phase: PondHistoryPhase.preparation,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bleaching'), findsOneWidget);
      expect(find.text('Stocking day treatment'), findsNothing);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(find.textContaining('₹'), findsNothing);
      await capture(tester, key, 'history-preparation');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('archived cycle shows preparation and cycle tables together', (
    tester,
  ) async {
    await fonts(tester);
    await tester.pumpWidget(
      archive_fixture.overviewApp(
        const PondHistoryDetailScreen(
          pondId: 'pond-a',
          cycleId: 'old-crop',
          initialIndex: 1,
        ),
        archive: phaseHistoryArchive(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PondHistoryPhaseControls), findsNothing);
    expect(
      find.byKey(const ValueKey('pond-history-section-preparation')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('pond-history-section-during')),
      findsOneWidget,
    );
    expect(find.text('Preparation lime'), findsOneWidget);
    expect(find.text('Stocking-day mineral'), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
