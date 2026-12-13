import 'dart:async';
import 'dart:convert';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_preparation_history_model.dart';
import 'package:aqualedger_mobile/core/data/pond_preparation_provider.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/running_pond_cycle_provider.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_history_doc.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show pondsProvider;
import 'package:aqualedger_mobile/features/farmer/pond_history_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_tables.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_other_expenses.dart';
import 'package:aqualedger_mobile/features/farmer/pond_preparation_history.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/running_cycle.dart';
import 'pond_preparation_ui_test.dart' as visual;

Map<String, dynamic> records({bool write = true, bool money = true}) => {
  'pond_id': 'prep-pond',
  'stocking_date': null,
  'current_crop_id': null,
  'preparation_record_count': 4,
  'can_write_records': write,
  'can_view_financials': money,
  'applications': [
    {
      'id': 'bleaching-record',
      'treatment_date': '2026-12-02',
      'display_name_snapshot': 'Bleaching powder',
      'category_snapshot': 'Chemicals',
      'quantity': 20,
      'unit': 'kg',
      'amount': 800,
      'product_type': 'POWDER',
    },
  ],
  'expenses': [
    {
      'id': 'labour-record',
      'expense_date': '2026-12-03',
      'daily_input_type': 'Labour',
      'description': 'Pond drying and cleaning',
      'amount': 1500,
    },
  ],
  'water_reports': [
    {
      'id': 'water-record',
      'report_date': '2026-12-04',
      'ph': 7.8,
      'salinity': 12,
      'notes': 'Before stocking',
    },
  ],
  'microbiology_reports': [
    {
      'id': 'micro-record',
      'report_date': '2026-12-04',
      'yellow_colonies': 12,
      'green_colonies': 3,
      'total_vibrio_count': 15,
      'notes': '',
    },
  ],
};

PondSummary pond({bool running = false, bool closed = false, int count = 4}) =>
    PondSummary(
      id: 'prep-pond',
      name: 'Pond A2',
      farmId: 'farm',
      species: Species.vannamei,
      doc: running ? 5 : 0,
      todayFeedKg: 0,
      latestCount: null,
      countAgeDays: null,
      estimatedBiomassKg: null,
      status: running ? DataStatus.good : DataStatus.unstocked,
      purchasedPl: running || closed ? 100000 : 0,
      cycleClosed: closed,
      preparationRecordCount: count,
    );

Future<GoRouter> pumpHistory(
  WidgetTester tester, {
  GlobalKey? boundary,
  double width = 390,
  double scale = 1,
  PondSummary? summary,
  Future<Map<String, dynamic>> Function()? load,
  Future<List<PondSummary>> Function()? loadPonds,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: '/history',
    routes: [
      GoRoute(
        path: '/history',
        builder: (_, _) => const PondHistoryScreen(pondId: 'prep-pond'),
      ),
      GoRoute(
        path: '/farmer/quick-input/start-cycle',
        builder: (_, state) => Scaffold(
          body: Text('Stocking ${state.uri.queryParameters['pond']}'),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pondsProvider.overrideWith(
          (_) => loadPonds != null
              ? loadPonds()
              : Future.value([summary ?? pond()]),
        ),
        pondPreparationHistoryProvider(
          'prep-pond',
        ).overrideWith((_) async => load != null ? load() : records()),
        runningPondCycleProvider('prep-pond').overrideWith(
          (_) async => runningArchive(
            const PondHistory(feedEntries: [], applications: [], counts: []),
          ),
        ),
        pondCycleHistoryProvider.overrideWith(
          (_, _) =>
              throw StateError('Preparation must never read a closed cycle'),
        ),
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        quickInputRepositoryProvider.overrideWithValue(
          QuickInputRepository(demo: true),
        ),
        inventoryRepositoryProvider.overrideWithValue(
          InventoryRepository(demo: true),
        ),
        seedFarmsProvider.overrideWith(
          (_) async => const [FarmChoice('farm', 'Lakshmi Aqua Farm')],
        ),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: AquaTheme.light,
        routerConfig: router,
        builder: (context, child) => RepaintBoundary(
          key: boundary,
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return router;
}

Future<void> select(WidgetTester tester, int record) async {
  final tab = find.byKey(ValueKey('preparation-history-tab-$record'));
  await tester.ensureVisible(tab);
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode({
          'id': 'prep-pond',
          'name': 'Pond A2',
          'farm_id': 'farm',
          'status': 'ACTIVE',
          'species': 'VANNAMEI',
          'stocking_date': null,
          'purchased_pl': 0,
          'bonus_pl': 0,
        }),
      ],
    }),
  );

  test(
    'preparation adapter preserves original records without inventing a cycle or DOC',
    () {
      final result = preparationRecordHistory(records());
      expect(result.currentCropStartDate, isNull);
      expect(result.cropCycles, isEmpty);
      expect(pondHistoryCultureDay(result, DateTime(2026, 12, 4)), isNull);
      expect(result.applications.single.id, 'bleaching-record');
      expect(result.applications.single.category, 'Chemicals');
      expect(result.applications.single.amount, 800);
      expect(result.financials!.expenses.single.date, DateTime(2026, 12, 3));
      expect(result.financials!.otherManualExpensesRupees, 1500);
      expect(result.waterReports.single.measurements, {
        'ph': 7.8,
        'salinity': 12.0,
      });
      expect(result.waterReports.single.daysOfCulture, isNull);
      expect(result.vibrioReports.single.totalVibrioCount, 15);
    },
  );

  test(
    'preparation adapter fails closed on financial permissions, including unredacted input',
    () {
      for (final flag in [false, null]) {
        final data = records()..['can_view_financials'] = flag;
        final result = preparationRecordHistory(data);
        expect(result.applications.single.amount, isNull);
        expect(result.financials, isNull);
        expect(result.applications.single.quantity, 20);
      }
    },
  );

  test(
    'preparation adapter preserves missing water values, optional bacteria, and numeric strings',
    () {
      final data = records();
      data['water_reports'] = [
        {
          'report_date': '2026-12-04',
          'ph': '7.8',
          'salinity': null,
          'days_of_culture': 99,
        },
      ];
      data['microbiology_reports'] = [
        {
          'report_date': '2026-12-04',
          'yellow_colonies': 12,
          'green_colonies': 3,
        },
      ];
      final result = preparationRecordHistory(data);
      expect(result.waterReports.single.measurements, {'ph': 7.8});
      expect(result.waterReports.single.daysOfCulture, isNull);
      expect(result.vibrioReports.single.totalVibrioCount, 15);
      expect(result.vibrioReports.single.totalBacteriaCount, isNull);
    },
  );

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.4)]) {
    testWidgets(
      'native preparation pages and five locked pages at $width / $scale',
      (tester) async {
        await visual.fonts(tester);
        final boundary = GlobalKey();
        final router = await pumpHistory(
          tester,
          boundary: boundary,
          width: width,
          scale: scale,
        );
        await tester.pumpAndSettle();
        expect(find.byType(PondHistoryPhaseControls), findsNothing);
        expect(find.byType(Tab), findsNWidgets(9));
        final tabBar = find.byType(TabBar);
        expect(
          find.descendant(
            of: tabBar,
            matching: find.byIcon(Icons.lock_outline_rounded),
          ),
          findsNWidgets(5),
        );
        expect(find.text('Pond A2 · Pond Preparation'), findsOneWidget);
        expect(find.byType(PondTreatmentWeeklyTables), findsOneWidget);
        expect(find.textContaining('Bleaching powder'), findsWidgets);
        expect(find.text('DOC —'), findsWidgets);
        await visual.capture(
          tester,
          boundary,
          'history-treatment-${width.toInt()}',
        );
        await tester.drag(find.byType(TabBarView), Offset(-width, 0));
        await tester.pumpAndSettle();
        expect(find.byType(PondHistoryOtherExpenses), findsOneWidget);
        await tester.drag(find.byType(TabBarView), Offset(width, 0));
        await tester.pumpAndSettle();
        expect(find.byType(PondTreatmentWeeklyTables), findsOneWidget);
        for (final (record, type, name) in [
          (8, PondHistoryOtherExpenses, 'expenses'),
          (4, PondWaterMatrix, 'water'),
          (5, PondMicrobiologyMatrix, 'microbiology'),
        ]) {
          await select(tester, record);
          expect(find.byType(type), findsOneWidget);
          expect(find.byType(PondInputStockingLock), findsNothing);
          await visual.capture(
            tester,
            boundary,
            'history-$name-${width.toInt()}',
          );
          expect(tester.takeException(), isNull);
        }
        for (final record in [0, 2, 3, 6, 7]) {
          await select(tester, record);
          expect(find.byType(PondInputStockingLock), findsOneWidget);
          expect(
            find.textContaining('Start the cycle and add stocking details'),
            findsOneWidget,
          );
          expect(find.text('Bleaching powder'), findsNothing);
          if (record == 0) {
            await visual.capture(
              tester,
              boundary,
              'history-locked-feed-${width.toInt()}',
            );
          }
          expect(tester.takeException(), isNull);
        }
        await tester.tap(find.text('Start Cycle'));
        await tester.pumpAndSettle();
        expect(find.text('Stocking prep-pond'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Ready and closed ponds show only pending preparation with no old crop data',
    (tester) async {
      for (final closed in [false, true]) {
        final empty = records()..['preparation_record_count'] = 0;
        for (final key in [
          'applications',
          'expenses',
          'water_reports',
          'microbiology_reports',
        ]) {
          empty[key] = <dynamic>[];
        }
        await pumpHistory(
          tester,
          summary: pond(count: 0, closed: closed),
          load: () async => empty,
        );
        await tester.pumpAndSettle();
        expect(find.text('Pond A2 · Ready'), findsOneWidget);
        expect(find.byType(Tab), findsNWidgets(9));
        expect(find.byType(PondHistoryPhaseControls), findsNothing);
        expect(find.text('Start: —  ·  Harvest: —'), findsOneWidget);
        expect(
          find.text('No medicine or application records yet.'),
          findsOneWidget,
        );
        await select(tester, 8);
        expect(
          find.text('No preparation expenses recorded yet.'),
          findsOneWidget,
        );
        expect(find.text('₹0'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('loading, failure and retry keep the preparation tab layout', (
    tester,
  ) async {
    final pending = Completer<Map<String, dynamic>>();
    var calls = 0;
    await pumpHistory(
      tester,
      load: () {
        calls++;
        return calls == 1 ? pending.future : Future.value(records());
      },
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    pending.completeError(const FormatException('Connection unavailable'));
    await tester.pumpAndSettle();
    expect(find.text('Pond history is unavailable right now.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byType(PondTreatmentWeeklyTables), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('read-only preparation hides edit controls and all money', (
    tester,
  ) async {
    await pumpHistory(
      tester,
      load: () async => records(write: false, money: false),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(find.textContaining('₹'), findsNothing);
    await select(tester, 8);
    expect(
      find.text('Financial details are unavailable for this account.'),
      findsOneWidget,
    );
    for (final index in [8, 4, 5]) {
      await select(tester, index);
      expect(find.text('Edit record'), findsNothing);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'preparation edit keeps the selected record ID and original date without a fake cycle',
    (tester) async {
      for (final (record, kind, id, day, menuLabel) in [
        (1, QuickInputKind.treatment, 'bleaching-record', 2, null),
        (
          8,
          QuickInputKind.expenses,
          'labour-record',
          3,
          '03 Dec 2026 · Labour',
        ),
        (4, QuickInputKind.water, 'water-record', 4, '04 Dec 2026'),
        (5, QuickInputKind.vibrio, 'micro-record', 4, '04 Dec 2026'),
      ]) {
        await pumpHistory(tester);
        await tester.pumpAndSettle();
        await select(tester, record);
        if (menuLabel == null) {
          await tester.tap(find.byIcon(Icons.edit_outlined).first);
        } else {
          await tester.tap(find.text('Edit record'));
          await tester.pumpAndSettle();
          await tester.tap(find.text(menuLabel));
        }
        await tester.pumpAndSettle();
        final edit = tester.widget<QuickInputScreen>(
          find.byType(QuickInputScreen),
        );
        expect(edit.kind, kind);
        expect(edit.initialDate, DateTime(2026, 12, day));
        expect(edit.initialRecordId, id);
        expect(edit.initialCycleId, isNull);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'starting stocking replaces preparation locks with normal running history',
    (tester) async {
      var active = false;
      await pumpHistory(tester, loadPonds: () async => [pond(running: active)]);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('preparation-history-tab-0')),
        findsOneWidget,
      );
      final context = tester.element(find.byType(PondHistoryScreen));
      final container = ProviderScope.containerOf(context);
      active = true;
      container.invalidate(pondsProvider);
      await tester.pumpAndSettle();
      expect(find.byType(PondHistoryPhaseControls), findsNothing);
      expect(
        find.byKey(const ValueKey('preparation-history-tab-0')),
        findsNothing,
      );
      expect(find.byType(PondFeedWeeklyTables), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
