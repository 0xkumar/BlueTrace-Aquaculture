import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'dart:convert';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/quick_cycle_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final boundary = PondBoundary(const [
  LatLng(16, 81),
  LatLng(16, 81.001),
  LatLng(16.001, 81.001),
  LatLng(16.001, 81),
]);
Map<String, dynamic> emptyPond(String id) => {
  'id': id,
  'farm_id': 'farm',
  'name': 'Pond $id',
  'species': 'VANNAMEI',
  'status': 'ACTIVE',
  'purchased_pl': 0,
  'bonus_pl': 0,
  'stocking_date': null,
  'check_tray_count': 0,
  'boundary_geojson': boundary.toGeoJson(),
  'area_square_meters': boundary.areaSquareMeters,
  'location_updated_at': DateTime.now().toIso8601String(),
};

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'aqualedger.demo.farm.v1': 'Blue Farm',
    }),
  );

  Future<GoRouter> pumpFlow(
    WidgetTester tester,
    String initial, {
    bool withStore = true,
  }) async {
    if (withStore) {
      await StorePlRepository(demo: true).save(
        StorePlRecord(
          removing: false,
          farmId: 'farm',
          date: DateTime(2020),
          purchasedPl: 100000,
          bonusPl: 0,
          eachPrice: '0.2',
          totalPrice: '20000',
          transportationCharges: '0',
        ),
        'cycle-stock',
      );
    }
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: '/farmer/ponds-ready',
          builder: (_, _) => const FarmerPondsScreen(),
        ),
        GoRoute(
          path: '/farmer/add-pond',
          builder: (_, _) => const AddPondScreen(),
        ),
        GoRoute(
          path: '/farmer/ponds',
          builder: (_, _) =>
              const Scaffold(body: Text('Pond list destination')),
        ),
        GoRoute(
          path: '/farmer/quick-input/start-cycle',
          builder: (_, state) =>
              QuickCycleScreen(pondId: state.uri.queryParameters['pond']),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          quickInputRepositoryProvider.overrideWithValue(
            QuickInputRepository(demo: true),
          ),
          appRepositoryProvider.overrideWithValue(DemoAppRepository()),
          seedFarmsProvider.overrideWith(
            (ref) async => const [FarmChoice('farm', 'Blue Farm')],
          ),
          hatcheriesProvider.overrideWith(
            (ref) async => const [
              HatcherySummary(
                id: 'h',
                companyName: 'Test Hatchery',
                location: '',
                mobile: '',
                rating: 0,
                availability: {Species.vannamei: true},
                updatedLabel: '',
              ),
            ],
          ),
        ],
        child: MaterialApp.router(theme: AquaTheme.light, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> fillCycle(WidgetTester tester) async {
    await tester.enterText(
      find.byKey(const ValueKey('cycle-total-seed')),
      '24000',
    );
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    final trays = find.byType(AquaDropdownFormField<int>);
    await tester.scrollUntilVisible(
      trays,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    final trayControl = tester.widget<AquaDropdownButton<int>>(
      find.descendant(
        of: trays,
        matching: find.byType(AquaDropdownButton<int>),
      ),
    );
    expect(trayControl.items.map((item) => item.value), [1, 2, 3, 4]);
    await tester.tap(trays);
    await tester.pumpAndSettle();
    await tester.tap(find.text('3').last);
    await tester.pumpAndSettle();
    final hatchery = find.byWidgetPredicate(
      (w) =>
          w is AquaDropdownFormField<String> &&
          (w.key as ValueKey?)?.value.toString().startsWith('hatchery-') ==
              true,
    );
    await tester.scrollUntilVisible(
      hatchery,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(hatchery);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test Hatchery').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('start-cycle')));
    await tester.pumpAndSettle();
  }

  for (final delay in [0, 1, 2]) {
    testWidgets('previous-feed field follows registration delay $delay', (
      tester,
    ) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({
            ...emptyPond('A'),
            'planned_stocking_date': today
                .subtract(Duration(days: delay))
                .toIso8601String(),
          }),
        ],
      });
      await pumpFlow(tester, '/farmer/quick-input/start-cycle?pond=A');
      final field = find.byKey(const ValueKey('cycle-previous-feed'));
      expect(field, delay >= 2 ? findsOneWidget : findsNothing);
      await fillCycle(tester);
      if (delay >= 2) {
        expect(
          find.text('Enter total feed used in kg. Enter 0 if none.'),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          field,
          -150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(field, '0');
        tester.testTextInput.hide();
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('start-cycle')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const ValueKey('start-cycle')));
        await tester.pumpAndSettle();
      }
      expect(find.text('New cycle created Successfully'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      final cycle =
          jsonDecode(
                prefs.getStringList(QuickInputRepository.cyclesKey)!.single,
              )
              as Map<String, dynamic>;
      expect(cycle['previous_feed_kg'], delay >= 2 ? 0 : null);
      expect(cycle['from_store'], isTrue);
      expect(cycle['crop_name'], isNull);
      expect(
        (await StorePlRepository(demo: true).balance('farm')).totalPl,
        76000,
      );
    });
  }

  testWidgets(
    'Store PL is required and insufficient stock leaves the pond ready',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [jsonEncode(emptyPond('A'))],
        'aqualedger.demo.farm.v1': 'Blue Farm',
      });
      await pumpFlow(
        tester,
        '/farmer/quick-input/start-cycle?pond=A',
        withStore: false,
      );
      await fillCycle(tester);
      expect(find.text('New cycle created Successfully'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getStringList(QuickInputRepository.cyclesKey) ?? [],
        isEmpty,
      );
      expect(
        (await QuickInputRepository(demo: true).ponds()).single.active,
        isFalse,
      );
      expect((await StorePlRepository(demo: true).balance('farm')).totalPl, 0);
      expect(tester.takeException(), isNull);
    },
  );

  for (final next in [true, false]) {
    testWidgets('pond saves without a cycle; popup navigation $next', (
      tester,
    ) async {
      final router = await pumpFlow(tester, '/farmer/add-pond');
      expect(find.text('Blue Farm'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(4));
      expect(find.text('Total seed'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('create-pond')));
      await tester.pumpAndSettle();
      expect(
        find.text('Choose a farm and enter the pond name.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('pond-name')),
        'North Pond',
      );
      await tester.tap(find.byKey(const ValueKey('create-pond')));
      await tester.pumpAndSettle();
      expect(find.text('Draw and confirm the pond boundary.'), findsOneWidget);
      final draw = find.byKey(const ValueKey('draw-pond'));
      await tester.ensureVisible(draw);
      await tester.tap(draw);
      // Return a confirmed outline; map gestures have dedicated widget tests.
      Navigator.of(tester.element(find.byType(AddPondScreen))).pop(boundary);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('create-pond')));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid pond size.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('pond-area')),
        '0.345556',
      );
      await tester.enterText(find.byKey(const ValueKey('pond-depth')), '5');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('create-pond')));
      await tester.pumpAndSettle();
      expect(find.text('Pond Created Successfully'), findsOneWidget);
      expect(
        find.text(
          'The pond you created is saved. Create a cycle for shrimp farming.',
        ),
        findsOneWidget,
      );
      final repo = QuickInputRepository(demo: true);
      final saved = (await repo.ponds()).single;
      expect(saved.stocked, isFalse);
      expect(saved.data['area'], 0.34);
      expect(
        PondBoundary.locationFromRow(saved.data)!.sameOutline(boundary),
        isTrue,
      );
      expect(saved.data['depth_meters'], closeTo(1.524, 0.00001));
      expect(saved.data['boundary_geojson'], isNull);
      expect(saved.data['planned_total_seed'], isNull);
      expect(await SeedRepository(demo: true).stocks(saved.id), isEmpty);
      await tester.tap(find.text(next ? 'Create Cycle' : 'Back to Pond List'));
      await tester.pumpAndSettle();
      if (next) {
        expect(
          router.routeInformationProvider.value.uri.queryParameters['pond'],
          saved.id,
        );
        expect(find.text('North Pond'), findsOneWidget);
        expect(find.text('Blue Farm'), findsOneWidget);
        expect(find.text('Select Crop'), findsNothing);
        expect(
          find.text('Based on the Crop, Pond Cycles will be Grouped.'),
          findsNothing,
        );
        expect(find.text('Pond name'), findsNothing);
      } else {
        expect(find.text('Pond list destination'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('saved pond list opens the separate cycle page for that pond', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [jsonEncode(emptyPond('A'))],
      'aqualedger.demo.farm.v1': 'Blue Farm',
    });
    await pumpFlow(tester, '/farmer/ponds-ready');
    await tester.tap(find.byKey(const ValueKey('pond-primary-tab-0')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Start Cycle'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Start Cycle'));
    await tester.pumpAndSettle();
    expect(find.text('Pond A'), findsOneWidget);
    expect(find.text('Blue Farm'), findsOneWidget);
    expect(find.byKey(const ValueKey('cycle-total-seed')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final otherStatus in ['none', 'empty', 'active', 'multiple']) {
    testWidgets('another cycle button availability: $otherStatus', (
      tester,
    ) async {
      final rows = [emptyPond('A')];
      if (otherStatus != 'none') {
        rows.add({
          ...emptyPond('B'),
          if (otherStatus == 'active') ...{
            'purchased_pl': 1000,
            'stocking_date': seedDate(DateTime.now()),
          },
        });
      }
      if (otherStatus == 'multiple') rows.add(emptyPond('C'));
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: rows.map(jsonEncode).toList(),
        'aqualedger.demo.farm.v1': 'Blue Farm',
      });
      await pumpFlow(tester, '/farmer/quick-input/start-cycle?pond=A');
      await tester.scrollUntilVisible(
        find.byType(AquaDropdownFormField<int>),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byType(AquaDropdownFormField<int>), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byType(AquaDropdownFormField<Species>),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byType(AquaDropdownFormField<Species>), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('cycle-total-seed')),
        -120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Total PL Price (Rupees)'), findsNothing);
      await fillCycle(tester);
      expect(find.text('New cycle created Successfully'), findsOneWidget);
      final another = otherStatus == 'empty' || otherStatus == 'multiple';
      expect(
        find.text('Create Another Pond Cycle'),
        another ? findsOneWidget : findsNothing,
      );
      final repo = QuickInputRepository(demo: true);
      final started = (await repo.ponds()).first;
      expect(started.active, isTrue);
      expect(started.trayCount, 3);
      expect(
        started.data['batch_month'],
        seedDate(DateTime(DateTime.now().year, DateTime.now().month)),
      );
      expect((await SeedRepository(demo: true).stocks('A')), hasLength(1));
      await tester.tap(
        find.text(another ? 'Create Another Pond Cycle' : 'Back to Pond List'),
      );
      await tester.pumpAndSettle();
      if (otherStatus == 'empty') {
        expect(find.text('Pond B'), findsOneWidget);
        expect(find.byKey(const ValueKey('cycle-total-seed')), findsOneWidget);
      } else if (otherStatus == 'multiple') {
        expect(find.text('Pond B'), findsOneWidget);
        expect(find.text('Pond C'), findsOneWidget);
        expect(find.text('Pond A'), findsNothing);
        await tester.tap(find.text('Pond C'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('cycle-total-seed')), findsOneWidget);
      } else {
        expect(find.text('Pond list destination'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  test(
    'repeated crops keep one pond, preserve history, and use safe retries',
    () async {
      final today = DateUtils.dateOnly(DateTime.now());
      final oldStart = today.subtract(const Duration(days: 100));
      final oldClose = today.subtract(const Duration(days: 10));
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({
            ...emptyPond('A'),
            'status': 'CLOSED',
            'stocking_date': seedDate(oldStart),
            'closed_at': oldClose.toIso8601String(),
            'purchased_pl': 12000,
          }),
        ],
        QuickInputRepository.feedKey: [
          jsonEncode({
            'pond_id': 'A',
            'feed_date': seedDate(oldStart),
            'session_number': 1,
            'quantity_kg': 20,
            'cost_snapshot': 100,
          }),
        ],
      });
      final repo = QuickInputRepository(demo: true);
      final pond = (await repo.ponds()).single;
      Future<void> start({int total = 30000}) => repo.createCycle(
        pond,
        requestId: 'new-cycle',
        totalSeed: total,
        stockingDate: today,
        batchMonth: DateTime(today.year, today.month),
        trays: 3,
        hatchery: 'New Hatchery',
        species: Species.vannamei,
      );
      await start();
      await start();
      await expectLater(start(total: 30001), throwsFormatException);
      expect(await repo.ponds(), hasLength(1));
      final history = await DemoAppRepository().pondHistory('A');
      expect(history.cropCycles, hasLength(2));
      expect(history.cropCycles.first.closedAt, isNotNull);
      expect(history.feedEntries, hasLength(1));
      expect((await DemoAppRepository().farmerPonds()).single.todayFeedKg, 0);
      await expectLater(
        repo.createCycle(
          (await repo.ponds()).single,
          requestId: 'extra-cycle',
          totalSeed: 40000,
          stockingDate: today,
          batchMonth: today,
          trays: 4,
          hatchery: 'Other Hatchery',
          species: Species.vannamei,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'live cycle RPC sends six fields and never recreates the pond',
    () async {
      final calls = <http.Request>[];
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          calls.add(request);
          return http.Response(
            jsonEncode('crop-id'),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final today = DateUtils.dateOnly(DateTime.now());
      await QuickInputRepository(demo: false, client: client).createCycle(
        QuickPond(emptyPond('A')),
        requestId: 'cycle-id',
        totalSeed: 20000,
        stockingDate: today,
        batchMonth: today,
        trays: 5,
        hatchery: 'Test Hatchery',
        species: Species.vannamei,
      );
      expect(calls.single.url.path, '/rest/v1/rpc/create_pond_cycle');
      expect(jsonDecode(calls.single.body), {
        'p_pond_id': 'A',
        'p_request_id': 'cycle-id',
        'p_total_seed': 20000,
        'p_stocking_date': seedDate(today),
        'p_batch_month': seedDate(DateTime(today.year, today.month)),
        'p_check_trays': 5,
        'p_hatchery': 'Test Hatchery',
        'p_species': 'VANNAMEI',
        'p_previous_feed_kg': null,
      });
    },
  );
}
