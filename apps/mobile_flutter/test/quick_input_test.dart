import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'dart:convert';
import 'record_form_test_support.dart'
    show
        addRecord,
        chooseRecordProduct,
        recordQuantity,
        recordOptions,
        recordFeedPurchase,
        recordTreatmentPurchase,
        saveRecordForm,
        seedTrayDayFeeds,
        selectTrayFeed,
        trayTimeField;
import 'package:aqualedger_mobile/app/app.dart';
import 'package:aqualedger_mobile/app/router.dart';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/feeding_tray_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/core/domain/quick_input.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/core/widgets/role_nav.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/quick_cycle_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

final boundary = PondBoundary(const [
  LatLng(16, 81),
  LatLng(16, 81.001),
  LatLng(16.001, 81.001),
  LatLng(16.001, 81),
]);
Map<String, dynamic> pondRow(String id, {int trays = 4}) => {
  'id': id,
  'name': 'Pond $id',
  'farm_id': 'farm',
  'species': 'VANNAMEI',
  'stocking_date': seedDate(DateTime.now().subtract(const Duration(days: 2))),
  'purchased_pl': 10000,
  'bonus_pl': 1000,
  'check_tray_count': trays,
  'boundary_geojson': boundary.toGeoJson(),
  'area_square_meters': boundary.areaSquareMeters,
  'location_updated_at': DateTime.now().toIso8601String(),
};

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode(pondRow('A')),
        jsonEncode(pondRow('B', trays: 2)),
      ],
      'aqualedger.demo.farm.v1': 'Blue Farm',
    }),
  );

  test('optional sessions plus balance equal the entered total exactly', () {
    expect(dailyFeedQuantities([null, null, null, null], 20), [0, 0, 0, 0, 20]);
    expect(dailyFeedQuantities([.1, .2, null, null], .3), [.1, .2, 0, 0, 0]);
    expect(dailyFeedQuantities([1, 2, 3, 4], 12), [1, 2, 3, 4, 2]);
    for (final total in [0.0, -1.0, double.nan, double.infinity]) {
      expect(
        () => dailyFeedQuantities([null, null, null, null], total),
        throwsFormatException,
      );
    }
    expect(
      () => dailyFeedQuantities([3, null, null, null], 2),
      throwsFormatException,
    );
    expect(
      () => dailyFeedQuantities([.0001, null, null, null], 2),
      throwsFormatException,
    );
  });

  test(
    'daily save is persisted, retry-safe, and counted once by existing history',
    () async {
      final repo = QuickInputRepository(demo: true);
      final day = DateUtils.dateOnly(DateTime.now());
      await repo.saveFeedDay(
        pondId: 'A',
        date: day,
        productId: 'feed-1',
        sessions: [null, null, null, null],
        total: 20,
      );
      await repo.saveFeedDay(
        pondId: 'A',
        date: day,
        productId: 'feed-1',
        sessions: [null, null, null, null],
        total: 20,
      );
      expect((await repo.feedDay('A', day)).rows.length, 1);
      expect((await DemoAppRepository().farmerPonds()).first.todayFeedKg, 20);
      await repo.saveFeedDay(
        pondId: 'A',
        date: day,
        productId: 'feed-1',
        sessions: [4, 5, null, null],
        total: 20,
      );
      final saved = await repo.feedDay('A', day);
      expect(saved.total, 20);
      expect(saved.session(1), 4);
      expect(saved.session(5), 11);
      await expectLater(
        repo.saveFeedDay(
          pondId: 'A',
          date: day,
          productId: 'feed-1',
          sessions: [30, null, null, null],
          total: 20,
        ),
        throwsFormatException,
      );
      expect((await repo.feedDay('A', day)).total, 20);
    },
  );

  test('yesterday feed can be entered and future feed stays blocked', () async {
    final repo = QuickInputRepository(demo: true);
    final yesterday = DateUtils.dateOnly(
      DateTime.now().subtract(const Duration(days: 1)),
    );
    await repo.saveFeedDay(
      pondId: 'A',
      date: yesterday,
      productId: 'feed-1',
      sessions: [2, null, null, null],
      total: 2,
    );
    expect((await repo.feedDay('A', yesterday)).total, 2);
    await expectLater(
      repo.saveFeedDay(
        pondId: 'A',
        date: DateTime.now().add(const Duration(days: 1)),
        productId: 'feed-1',
        sessions: [null, null, null, null],
        total: 2,
      ),
      throwsFormatException,
    );
  });

  test(
    'shifted ponds keep inherited DOC and allow feed on the shift day',
    () async {
      final today = DateUtils.dateOnly(DateTime.now());
      final origin = today.subtract(const Duration(days: 25));
      final shifted = {
        ...pondRow('shifted'),
        'stocking_date': seedDate(today),
        'culture_origin_date': seedDate(origin),
        'nursery_effective_date': seedDate(today.add(const Duration(days: 1))),
      };
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [jsonEncode(shifted)],
        'aqualedger.demo.farm.v1': 'Blue Farm',
      });
      final repo = QuickInputRepository(demo: true);
      final pond = (await repo.ponds()).single;
      expect(daysOfCulture(today, pond.cultureOriginDate!), 25);
      expect(seedDate(pond.firstRecordDate!), seedDate(today));
      await repo.saveFeedDay(
        pondId: pond.id,
        date: today,
        productId: 'feed-1',
        sessions: [1, null, null, null],
        total: 1,
      );
      await repo.saveFeedDetails(
        pondId: pond.id,
        date: today,
        feedingTime: '09:00',
        fasting: false,
        notes: '',
      );
      expect((await repo.feedDay(pond.id, today)).total, 1);
      await expectLater(
        repo.saveFeedDay(
          pondId: pond.id,
          date: today.subtract(const Duration(days: 1)),
          productId: 'feed-1',
          sessions: [1, null, null, null],
          total: 1,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'duplicate pond names show a clear error and a new name can save',
    () async {
      final repo = QuickInputRepository(demo: true);
      Future<void> create(String id, String name) async {
        await repo.createPond(
          id: id,
          farmId: 'farm',
          name: name,
          species: Species.vannamei,
          totalSeed: 10000,
          date: DateUtils.dateOnly(DateTime.now()),
          trays: 2,
          hatchery: 'Test Hatchery',
          boundary: boundary,
        );
      }

      await expectLater(
        create('duplicate', 'pond a'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('Open the existing pond, or choose a different name'),
          ),
        ),
      );
      await create('new-name', 'Pond C');
      expect(
        (await repo.ponds()).where((pond) => pond.name == 'Pond C'),
        hasLength(1),
      );
      final prefs = await SharedPreferences.getInstance();
      final pondRows = prefs
          .getStringList(QuickInputRepository.pondsKey)!
          .map((row) => jsonDecode(row) as Map<String, dynamic>)
          .toList();
      pondRows.firstWhere((row) => row['name'] == 'Pond A')['status'] =
          'CLOSED';
      await prefs.setStringList(
        QuickInputRepository.pondsKey,
        pondRows.map(jsonEncode).toList(),
      );
      await expectLater(create('reuse', 'Pond A'), throwsFormatException);
      expect(
        (await repo.ponds()).where((pond) => pond.name == 'Pond A'),
        hasLength(1),
      );
    },
  );

  test(
    'pond preparation survives restart and starting a cycle is separate',
    () async {
      final repo = QuickInputRepository(demo: true);
      await repo.createPond(
        id: 'new',
        farmId: 'farm',
        name: 'New Pond',
        species: Species.vannamei,
        totalSeed: 24000,
        date: DateUtils.dateOnly(DateTime.now()),
        trays: 4,
        hatchery: 'Test Hatchery',
        boundary: boundary,
      );
      final prepared = (await repo.ponds()).last;
      expect(prepared.stocked, false);
      expect(prepared.trayCount, 4);
      await repo.startCycle(prepared);
      await repo.startCycle(prepared);
      final started = (await QuickInputRepository(demo: true).ponds()).last;
      expect(started.active, true);
      expect(started.data['purchased_pl'], 24000);
      expect((await SeedRepository(demo: true).stocks('new')).length, 1);
      await repo.closeCycle('new');
      expect((await repo.ponds()).last.closed, true);
      await expectLater(
        repo.saveFeedDay(
          pondId: 'new',
          date: DateTime.now(),
          productId: 'feed-1',
          sessions: [null, null, null, null],
          total: 1,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'start cycle saves setup costs once and preserves an unedited amount',
    () async {
      final repo = QuickInputRepository(demo: true);
      await repo.createPond(
        id: 'costed',
        farmId: 'farm',
        name: 'Costed Pond',
        species: Species.vannamei,
        totalSeed: 24000,
        date: DateUtils.dateOnly(DateTime.now()),
        trays: 4,
        hatchery: 'Test Hatchery',
        boundary: boundary,
        totalPlPriceRupees: 100,
        transportationOtherExpensesRupees: 20,
      );
      final prepared = (await repo.ponds()).firstWhere((p) => p.id == 'costed');
      final existing = await repo.pondSetupCosts(prepared);
      expect(existing.totalPlPriceRupees, 100);
      expect(existing.transportationOtherExpensesRupees, 20);

      await repo.startCycle(prepared, totalPlPriceRupees: 125.5);
      await repo.startCycle(
        prepared,
        totalPlPriceRupees: 999,
        transportationOtherExpensesRupees: 999,
      );
      final started = (await repo.ponds()).firstWhere((p) => p.id == 'costed');
      final finalCosts = await repo.pondSetupCosts(started);
      expect(started.stocked, isTrue);
      expect(finalCosts.totalPlPriceRupees, 125.5);
      expect(finalCosts.transportationOtherExpensesRupees, 20);
      expect(
        (await DemoAppRepository().pondHistory(
          'costed',
        )).financials?.seedAndTransportRupees,
        145.5,
      );
      expect((await SeedRepository(demo: true).stocks('costed')), hasLength(1));
    },
  );

  testWidgets(
    'existing prepared pond prefills seed but keeps cycle fields separate',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({
            'id': 'prepared',
            'name': 'Prepared Pond',
            'farm_id': 'farm',
            'species': 'VANNAMEI',
            'status': 'ACTIVE',
            'stocking_date': null,
            'purchased_pl': 0,
            'bonus_pl': 0,
            'check_tray_count': 4,
            'planned_total_seed': 24000,
            'planned_stocking_date': seedDate(DateTime.now()),
            'hatchery_name': 'Test Hatchery',
            'total_pl_price_rupees': 125.5,
            'transportation_other_expenses_rupees': 20,
          }),
        ],
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            quickInputRepositoryProvider.overrideWithValue(
              QuickInputRepository(demo: true),
            ),
            seedFarmsProvider.overrideWith((ref) async => const []),
            hatcheriesProvider.overrideWith((ref) async => const []),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const QuickCycleScreen(pondId: 'prepared'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Start Cycle'), findsWidgets);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('cycle-total-seed')))
            .controller
            ?.text,
        '24000',
      );
      expect(find.text('Total PL Price (Rupees)'), findsNothing);
      expect(
        find.text('Transportation & Other Expenses (Rupees)'),
        findsNothing,
      );
      expect(find.text('Select Crop'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'tray count and check time are enforced and readings survive reload',
    () async {
      final repo = QuickInputRepository(demo: true);
      final pond = (await repo.ponds()).first;
      final now = DateTime.now();
      await expectLater(
        repo.saveTrays(
          id: 't1',
          pond: pond,
          feedingAt: now.subtract(const Duration(hours: 2)),
          checkingAt: now,
          readings: [TrayReading.empty],
        ),
        throwsFormatException,
      );
      await repo.saveTrays(
        id: 't1',
        pond: pond,
        feedingAt: now.subtract(const Duration(hours: 2)),
        checkingAt: now,
        readings: [
          TrayReading.empty,
          TrayReading.few,
          TrayReading.lot,
          TrayReading.empty,
        ],
      );
      final prefs = await SharedPreferences.getInstance();
      final row = jsonDecode(
        prefs.getStringList('aqualedger.demo.pond_tray_checks.v1')!.single,
      );
      expect(row['readings'], ['EMPTY', 'FEW', 'LOT', 'EMPTY']);
    },
  );

  test(
    'water context uses calendar days and legacy ponds can enter area',
    () async {
      expect(
        daysOfCulture(DateTime(2026, 10, 2), DateTime(2026, 10, 1, 23)),
        1,
      );
      final row = pondRow('legacy')..remove('area_square_meters');
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [jsonEncode(row)],
      });
      final repo = QuickInputRepository(demo: true);
      final pond = (await repo.ponds()).single;
      expect(pond.areaAcres, isNull);
      const readings = <String, double>{
        'ph': 8,
        'salinity': 15,
        'total_alkalinity': 120,
        'bicarbonates': 140,
        'calcium': 360,
        'magnesium': 1000,
        'total_hardness': 1300,
        'potassium': 180,
        'sodium': 220,
        'total_ammonia': 0.1,
        'ionised_ammonia': 0.08,
        'un_ionised_ammonia': 0.02,
        'nitrites': 2,
      };
      await expectLater(
        repo.saveWater(
          id: 'missing-area',
          pond: pond,
          date: DateTime.now(),
          readings: readings,
          waterDepthFeet: 5,
          notes: '',
        ),
        throwsFormatException,
      );
      await expectLater(
        repo.saveWater(
          id: 'tiny-depth',
          pond: pond,
          date: DateTime.now(),
          readings: readings,
          pondAreaAcres: 1.25,
          waterDepthFeet: 0.001,
          notes: '',
        ),
        throwsFormatException,
      );
      await expectLater(
        repo.saveWater(
          id: 'huge-nitrite',
          pond: pond,
          date: DateTime.now(),
          readings: {...readings, 'nitrites': 100000000},
          pondAreaAcres: 1.25,
          waterDepthFeet: 5,
          notes: '',
        ),
        throwsFormatException,
      );
      await repo.saveWater(
        id: 'legacy-water',
        pond: pond,
        date: DateTime.now(),
        readings: readings,
        pondAreaAcres: 1.25,
        waterDepthFeet: 5,
        notes: '',
      );
      final prefs = await SharedPreferences.getInstance();
      final saved = jsonDecode(
        prefs.getStringList('aqualedger.demo.pond_water_reports.v1')!.single,
      );
      expect(saved['pond_area_acres'], 1.25);
      expect(saved['water_depth_feet'], 5);
    },
  );

  test('feed details and expanded lab and harvest values persist', () async {
    final repo = QuickInputRepository(demo: true);
    final pond = (await repo.ponds()).first;
    final day = DateUtils.dateOnly(DateTime.now());
    await repo.saveFeedDetails(
      pondId: pond.id,
      date: day,
      feedingTime: '09:30',
      fasting: true,
      notes: 'Fasting after sampling',
    );
    final feed = await repo.feedDay(pond.id, day);
    expect(feed.details?['fasting'], true);
    expect(feed.details?['feeding_time'], '09:30');
    final water = {
      'ph': 8.2,
      'salinity': 15.0,
      'total_alkalinity': 120.0,
      'bicarbonates': 140.0,
      'calcium': 360.0,
      'magnesium': 1000.0,
      'total_hardness': 1300.0,
      'potassium': 180.0,
      'sodium': 220.0,
      'total_ammonia': 0.1,
      'ionised_ammonia': 0.08,
      'un_ionised_ammonia': 0.02,
      'nitrites': 2.0,
    };
    await repo.saveWater(
      id: 'water-1',
      pond: pond,
      date: day,
      readings: water,
      waterDepthFeet: 5,
      notes: 'Retest tomorrow',
    );
    await repo.saveHarvest(
      id: 'harvest-1',
      pond: pond,
      date: day,
      partial: true,
      weight: 125,
      count: 40,
      pricePerKg: 250,
      buyer: 'Buyer A',
      notes: 'Partial harvest',
    );
    final prefs = await SharedPreferences.getInstance();
    final waterRow = jsonDecode(
      prefs.getStringList('aqualedger.demo.pond_water_reports.v1')!.single,
    );
    final harvestRow = jsonDecode(
      prefs.getStringList('aqualedger.demo.pond_harvest_records.v1')!.single,
    );
    for (final entry in water.entries) {
      expect(waterRow[entry.key], entry.value);
    }
    expect(waterRow['nitrates'], isNull);
    expect(waterRow['days_of_culture'], daysOfCulture(day, pond.stockingDate!));
    expect(waterRow['pond_area_acres'], closeTo(pond.areaAcres!, 0.000001));
    expect(waterRow['water_depth_feet'], 5);
    expect(harvestRow['price_per_kg'], 250);
    expect(harvestRow['total_price'], 31250);
    expect(harvestRow['buyer_name'], 'Buyer A');
  });

  Future<void> screen(
    WidgetTester tester,
    QuickInputKind kind, {
    Size size = const Size(390, 844),
    String? initialPondId,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final stock = InventoryRepository(demo: true);
    await stock.purchase(recordFeedPurchase(), 'record-screen-feed-stock');
    await stock.purchase(
      recordTreatmentPurchase(name: 'Pond Mineral'),
      'record-screen-treatment-stock',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          inventoryRepositoryProvider.overrideWithValue(stock),
          quickInputRepositoryProvider.overrideWithValue(
            QuickInputRepository(demo: true),
          ),
          appRepositoryProvider.overrideWithValue(DemoAppRepository()),
          feedProductsProvider.overrideWith(
            (ref) async => const [
              FeedProductInfo(id: 'feed-1', label: 'Admin Feed Product'),
            ],
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: QuickInputScreen(kind: kind, initialPondId: initialPondId),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (kind != QuickInputKind.close && initialPondId == null) {
      await tester.tap(find.byKey(const ValueKey('choose-pond-A')));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('sampling rejects a rounded-zero count and saves a valid one', (
    tester,
  ) async {
    await screen(tester, QuickInputKind.sampling);
    final countField = find.byType(TextField).first;
    await tester.enterText(countField, '0.001');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('up to 2 decimal places'), findsOneWidget);
    expect(
      (await SharedPreferences.getInstance()).getStringList(
        'aqualedger.demo.counts.v1',
      ),
      isNull,
    );

    await tester.enterText(countField, '85.25');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final rows = (await SharedPreferences.getInstance()).getStringList(
      'aqualedger.demo.counts.v1',
    )!;
    expect(jsonDecode(rows.single)['count_value'], 85.25);
    expect(find.text('Record saved for Pond A'), findsOneWidget);
  });

  testWidgets('sampling calculates body weight and saves the optional note', (
    tester,
  ) async {
    await screen(tester, QuickInputKind.sampling);
    expect(find.text('Count (Shrimp/kg)'), findsOneWidget);
    expect(find.text('Average Shrimp Weight (gms)'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '80');
    await tester.pump();
    expect(find.text('12.500'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Healthy sample');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final rows = (await SharedPreferences.getInstance()).getStringList(
      'aqualedger.demo.counts.v1',
    )!;
    expect(jsonDecode(rows.single)['notes'], 'Healthy sample');
  });

  testWidgets(
    'Microbiology totals calculate and save as a separate lab report',
    (tester) async {
      await screen(tester, QuickInputKind.vibrio);
      expect(find.text('Yellow Colonies'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), '20');
      await tester.enterText(find.byType(TextField).at(1), '5');
      await tester.pump();
      expect(find.text('25.00'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final rows = (await SharedPreferences.getInstance()).getStringList(
        'aqualedger.demo.pond_vibrio_reports.v1',
      )!;
      final saved = jsonDecode(rows.single) as Map<String, dynamic>;
      expect(saved['yellow_colonies'], 20);
      expect(saved['green_colonies'], 5);
      expect(saved['total_bacteria_count'], isNull);
    },
  );

  testWidgets(
    'closed ponds remain available for preparation with Feed locked',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode(pondRow('A')),
          jsonEncode({...pondRow('B'), 'status': 'CLOSED'}),
        ],
        'aqualedger.demo.farm.v1': 'Blue Farm',
      });
      await screen(tester, QuickInputKind.feed);
      expect(find.textContaining('Pond B'), findsNothing);
      final picker = tester.widget<AquaDropdownButton<String>>(
        find.byType(AquaDropdownButton<String>).first,
      );
      expect(picker.items, hasLength(2));
      picker.onChanged!('B');
      await tester.pumpAndSettle();
      expect(find.byType(PondInputStockingLock), findsOneWidget);
    },
  );

  testWidgets(
    'water opens the compact Add Water Report form without Smart Report controls',
    (tester) async {
      await screen(tester, QuickInputKind.water);
      expect(find.text('Add Water Report'), findsWidgets);
      expect(find.byKey(const ValueKey('water-date')), findsOneWidget);
      expect(find.byKey(const ValueKey('water-select-ph-')), findsNothing);
      expect(find.byType(AquaDropdownFormField<String>), findsWidgets);
      expect(
        find.byKey(const ValueKey('generate-smart-water-report')),
        findsNothing,
      );
      expect(find.text('Pond conditions'), findsNothing);
      expect(find.text('Water depth'), findsNothing);
      expect(find.byKey(const ValueKey('save-water-report')), findsOneWidget);
    },
  );

  testWidgets('close cycle chooses a pond before showing the warning', (
    tester,
  ) async {
    await screen(tester, QuickInputKind.close);
    expect(find.text('Ponds'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('choose-pond-B')));
    await tester.pumpAndSettle();
    expect(find.text('Close Pond'), findsOneWidget);
    expect(
      find.textContaining('unsaved pond data may be lost'),
      findsOneWidget,
    );
    expect((await QuickInputRepository(demo: true).ponds()).last.active, true);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((await QuickInputRepository(demo: true).ponds()).last.active, true);
  });

  testWidgets('close link from Nursery Shifting names its target pond', (
    tester,
  ) async {
    await screen(tester, QuickInputKind.close, initialPondId: 'B');
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(of: dialog, matching: find.text('Choose pond')),
      findsNothing,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Close Pond B?')),
      findsOneWidget,
    );
    expect(find.text('Close Pond'), findsOneWidget);
    expect((await QuickInputRepository(demo: true).ponds()).last.active, true);
  });

  testWidgets('big plus opens the slide-up menu with all sections', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AquaTheme.light,
        home: const Scaffold(
          bottomNavigationBar: RoleNav(role: 'farmer', index: 0),
        ),
      ),
    );
    await tester.tap(find.text('Quick Input'));
    await tester.pumpAndSettle();
    for (final label in [
      'Daily',
      'Cultivation',
      'Laboratory Test',
      'Feed',
      'Treatment',
      'Feeding Tray',
      'Start Cycle',
      'Sampling',
      'Close Cycle',
      'Store',
      'Add Water Report',
      'Add Microbiology Report',
    ]) {
      expect(
        find.descendant(
          of: find.byType(QuickInputMenu),
          matching: find.text(label),
        ),
        findsOneWidget,
      );
    }
    expect(find.text('Harvest & Partial'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final entry in [
    (path: '/farmer/pond/B', action: 'Daily Records'),
    (path: '/farmer/pond/B', action: 'Harvest'),
    (path: '/farmer/ponds', action: '+ Add feed'),
    (path: '/farmer/ponds', action: 'Update records'),
  ]) {
    testWidgets('${entry.action} opens the correct pond screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      appRouter.go(entry.path);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondsProvider.overrideWith(
              (ref) async => [
                PondSummary(
                  id: 'B',
                  name: 'Pond B',
                  species: Species.vannamei,
                  doc: 3,
                  todayFeedKg: 0,
                  latestCount: null,
                  countAgeDays: null,
                  estimatedBiomassKg: null,
                  status: entry.action == 'Update records'
                      ? DataStatus.stale
                      : DataStatus.good,
                ),
              ],
            ),
            quickInputRepositoryProvider.overrideWithValue(
              QuickInputRepository(demo: true),
            ),
            appRepositoryProvider.overrideWithValue(DemoAppRepository()),
            farmerIdentityProvider.overrideWith(
              (ref) async => const FarmerIdentity(
                name: 'Test Farmer',
                farmName: 'Blue Farm',
              ),
            ),
            feedProductsProvider.overrideWith(
              (ref) async => const [
                FeedProductInfo(id: 'feed-1', label: 'Admin Feed Product'),
              ],
            ),
          ],
          child: const AquaLedgerApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(entry.action));
      await tester.tap(find.text(entry.action));
      await tester.pumpAndSettle();

      final isHarvest = entry.action == 'Harvest';
      expect(
        appRouter.state.uri.path,
        '/farmer/quick-input/${isHarvest ? 'harvest' : 'feed'}',
      );
      expect(appRouter.state.uri.queryParameters['pond'], 'B');
      expect(find.byType(QuickInputScreen), findsOneWidget);
      expect(
        find.text(isHarvest ? 'Harvest & Partial' : 'Add Feed Data'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<AquaDropdownButton<String>>(
              find.byType(AquaDropdownButton<String>).first,
            )
            .value,
        'B',
      );
      if (isHarvest) {
        expect(find.byType(TabBar), findsNothing);
        expect(
          find.byKey(const ValueKey('quick-record-harvest weight')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        return;
      }
      expect(find.widgetWithText(Tab, 'Harvest'), findsNothing);
      expect(find.text('Feeding Date *'), findsOneWidget);
      for (final section in [
        (tab: 'Treatment', title: 'Add Treatment Data'),
        (tab: 'Feeding Tray', title: 'Add Feeding Tray Data'),
        (tab: 'Sampling', title: 'Add Sampling Data'),
      ]) {
        final tab = find.widgetWithText(Tab, section.tab);
        await tester.ensureVisible(tab);
        await tester.tap(tab);
        await tester.pumpAndSettle();
        expect(find.text(section.title), findsOneWidget);
        expect(
          tester
              .widget<AquaDropdownButton<String>>(
                find.byType(AquaDropdownButton<String>).first,
              )
              .value,
          'B',
        );
      }
      final feedTab = find.widgetWithText(Tab, 'Feed');
      await tester.ensureVisible(feedTab);
      await tester.tap(feedTab);
      await tester.pumpAndSettle();
      expect(find.text('Add Feed Data'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('old pond records link opens the Quick Input feed editor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    appRouter.go('/farmer/pond/B/records');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith(
            (ref) async => const [
              PondSummary(
                id: 'B',
                name: 'Pond B',
                species: Species.vannamei,
                doc: 3,
                todayFeedKg: 0,
                latestCount: null,
                countAgeDays: null,
                estimatedBiomassKg: null,
                status: DataStatus.good,
              ),
            ],
          ),
          quickInputRepositoryProvider.overrideWithValue(
            QuickInputRepository(demo: true),
          ),
          appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        ],
        child: const AquaLedgerApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(QuickInputScreen), findsOneWidget);
    expect(find.text('Add Feed Data'), findsOneWidget);
    expect(find.text('Feeding Date *'), findsOneWidget);
    expect(find.text('Daily records'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(360, 640), const Size(390, 844)]) {
    testWidgets('feed form keeps Save visible at $size', (tester) async {
      await screen(tester, QuickInputKind.feed, size: size);
      expect(find.text('Add Feed Data'), findsOneWidget);
      expect(find.text('Blue Farm'), findsOneWidget);
      expect(find.text('Feeding Date *'), findsOneWidget);
      await addRecord(tester);
      expect(find.text('Save').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('feed Save records an actual feeding quantity', (tester) async {
    await screen(tester, QuickInputKind.feed);
    await addRecord(tester);
    await chooseRecordProduct(tester, 'Avanti · Feed 2');
    await tester.enterText(recordQuantity(), '15');
    await saveRecordForm(tester);
    expect(
      (await QuickInputRepository(
        demo: true,
      ).feedDay('A', DateTime.now())).total,
      15,
    );
    expect(recordOptions(), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  for (final initial in [QuickInputKind.feed, QuickInputKind.treatment]) {
    testWidgets(
      'tabs tap and swipe between records when opened at ${initial.name}',
      (tester) async {
        await screen(tester, initial);
        expect(find.text(initial.title), findsOneWidget);
        final tabs = find.byType(TabBar);
        final pondPicker = find.byType(AquaDropdownButton<String>).first;
        expect(
          tester.getRect(tabs).top,
          greaterThan(tester.getRect(pondPicker).bottom),
        );

        await tester.tap(find.text('Feed'));
        await tester.pumpAndSettle();
        expect(find.text('Add Feed Data'), findsOneWidget);
        expect(find.text('Feeding Date *'), findsOneWidget);
        expect(
          find.byType(TabBar),
          findsOneWidget,
          reason: 'The tabs must remain visible on Feed.',
        );
        expect(
          tester.widget<AquaDropdownButton<String>>(pondPicker).value,
          'A',
        );

        await tester.dragFrom(
          tester.getTopLeft(find.byType(TabBarView)) + const Offset(340, 10),
          const Offset(-330, 0),
        );
        await tester.pumpAndSettle();
        expect(find.text('Add Treatment Data'), findsOneWidget);
        expect(find.text('Treatment Date *'), findsOneWidget);
        expect(
          tester.widget<AquaDropdownButton<String>>(pondPicker).value,
          'A',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('saving Treatment keeps the Feed draft when swiping back', (
    tester,
  ) async {
    await screen(tester, QuickInputKind.feed);
    await addRecord(tester);
    await chooseRecordProduct(tester, 'Avanti · Feed 2');
    await tester.enterText(recordQuantity(), '4');
    await tester.tap(find.text('Treatment'));
    await tester.pumpAndSettle();
    await addRecord(tester, feed: false);
    await chooseRecordProduct(tester, 'Pond Mineral');
    await tester.enterText(recordQuantity(), '2');
    await saveRecordForm(tester, feed: false);
    expect(recordOptions(feed: false), findsWidgets);
    await tester.tap(find.text('Feed'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(recordQuantity()).controller!.text, '4');
    expect(tester.takeException(), isNull);
  });
  testWidgets('ponds preserve separate inline feed drafts', (tester) async {
    await screen(tester, QuickInputKind.feed);
    await addRecord(tester);
    await chooseRecordProduct(tester, 'Avanti · Feed 2');
    await tester.enterText(recordQuantity(), '4');
    final picker = find.byType(AquaDropdownButton<String>).first;
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Pond B').last);
    await tester.pumpAndSettle();
    expect(find.text('Feed 1'), findsOneWidget);
    expect(
      tester.widget<TextField>(recordQuantity()).controller!.text,
      isEmpty,
    );
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Pond A').last);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(recordQuantity()).controller!.text, '4');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'tray section appears when a feed is saved from the neighboring tab',
    (tester) async {
      await screen(tester, QuickInputKind.tray);
      expect(
        find.text(
          'Add feed data for this date. A check tray section will appear for each feed.',
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Feed').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Feed').first);
      await tester.pumpAndSettle();
      await addRecord(tester);
      await chooseRecordProduct(tester, 'Avanti · Feed 2');
      await tester.enterText(recordQuantity(), '4');
      await saveRecordForm(tester);
      await tester.ensureVisible(find.text('Feeding Tray').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Feeding Tray').first);
      await tester.pumpAndSettle();
      await selectTrayFeed(tester, 1);
      expect(find.text('Feed 1 Check Tray Observation'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tray save uses observation options and keeps the top pond chooser',
    (tester) async {
      await seedTrayDayFeeds(pondId: 'A');
      await seedTrayDayFeeds(pondId: 'B');
      await screen(tester, QuickInputKind.tray);
      await tester.tap(find.byType(AquaDropdownButton<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Pond B').last);
      await tester.pumpAndSettle();
      await selectTrayFeed(tester, 2);
      await tester.ensureVisible(trayTimeField(2));
      await tester.pumpAndSettle();
      await tester.tap(trayTimeField(2));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.30 hr').last);
      await tester.pumpAndSettle();
      for (var i = 1; i <= 2; i++) {
        final choice = find.byKey(ValueKey('feed-2-tray-$i-EMPTY'));
        await tester.scrollUntilVisible(
          choice,
          130,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        await tester.tap(choice);
      }
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final saved =
          await FeedingTrayRepository(
            QuickInputRepository(demo: true),
          ).observations(
            QuickPond(pondRow('B', trays: 2)),
            DateUtils.dateOnly(
              DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)),
            ),
          );
      expect(saved.single.feedNumber, 2);
      expect(saved.single.minutes, 90);
      expect(saved.single.readings, hasLength(2));
      await selectTrayFeed(tester, 1);
      expect(find.text('Feed 1 Check Tray Observation'), findsOneWidget);
      expect(find.text('Add Other Pond'), findsNothing);
      await selectTrayFeed(tester, 2);
      expect(find.text('Edit observation'), findsNothing);
      final menu = find.byKey(ValueKey('tray-menu-${saved.single.id}'));
      expect(menu, findsOneWidget);
      expect(
        find.byKey(const ValueKey('save-tray')).hitTestable(),
        findsOneWidget,
      );
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.text('Delete observation'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('edit-tray-${saved.single.id}')));
      await tester.pumpAndSettle();
      expect(find.text('Save changes'), findsOneWidget);
      expect(
        tester.widget<AquaDropdownFormField<int>>(trayTimeField(2)).onChanged,
        isNotNull,
      );
      await tester.tap(find.byType(AquaDropdownButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Pond A').last);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AquaDropdownButton<String>>(
              find.byType(AquaDropdownButton<String>).last,
            )
            .value,
        'A',
      );
    },
  );

  testWidgets('tray count follows pond and tick selects one value per tray', (
    tester,
  ) async {
    await seedTrayDayFeeds(pondId: 'A');
    await seedTrayDayFeeds(pondId: 'B');
    await screen(tester, QuickInputKind.tray);
    await tester.scrollUntilVisible(
      find.text('Feeding Tray 4'),
      160,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Feeding Tray 4'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('tray-1-EMPTY')),
      -160,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const ValueKey('tray-1-EMPTY')));
    await tester.pump();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tray-1-FEW')));
    await tester.pump();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    await tester.tap(find.byType(AquaDropdownButton<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Pond B').last);
    await tester.pumpAndSettle();
    await selectTrayFeed(tester, 1);
    final firstFeed = find.byKey(const ValueKey('tray-observation-feed-1'));
    expect(
      find.descendant(of: firstFeed, matching: find.text('Feeding Tray 2')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: firstFeed, matching: find.text('Feeding Tray 3')),
      findsNothing,
    );
    await tester.pump();
    await tester.ensureVisible(trayTimeField(1));
    await tester.pumpAndSettle();
    await tester.tap(trayTimeField(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 hr').last);
    await tester.pumpAndSettle();
    await selectTrayFeed(tester, 1);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text('Select a result for every feeding tray in Feed 1.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
