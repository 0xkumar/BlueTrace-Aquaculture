// Shared synthetic fixtures for tests and native captures of real app widgets.
import 'dart:convert';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/nursery_shifting_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/core/widgets/page_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

const selectedSourcePond = 'selected-nursery';
const selectedDestinationPond = 'selected-ready';
const selectedFarmerNameKey = 'aqualedger.demo.farmer-name.v1';
const selectedPondLongName =
    'Sri Lakshmi Narasimha Coastal Aquaculture Nursery Number One';

String selectedDay(DateTime value) => value.toIso8601String().substring(0, 10);

Future<void> seedSelectedPondUi({
  bool longNames = false,
  bool savedTransfer = true,
}) async {
  final today = DateUtils.dateOnly(DateTime.now());
  final stocked = today.subtract(const Duration(days: 40));
  final boundary = PondBoundary(const [
    LatLng(16.8, 80.6),
    LatLng(16.801, 80.6),
    LatLng(16.801, 80.601),
    LatLng(16.8, 80.601),
  ]);
  Map<String, dynamic> pond(String id, String name, {bool active = false}) => {
    'id': id,
    'farm_id': 'demo-farm',
    'farms': {'name': 'Coastal Farm'},
    'name': name,
    'species': 'VANNAMEI',
    'stocking_date': selectedDay(stocked),
    'purchased_pl': active ? 200000 : 100000,
    'bonus_pl': active ? 50000 : 0,
    'current_crop_id': '$id-cycle',
    'status': active ? 'ACTIVE' : 'CLOSED',
    'closed_at': active
        ? null
        : today.subtract(const Duration(days: 4)).toIso8601String(),
    'check_tray_count': 4,
    'registration_kind': 'SAME_DAY',
    'previous_feed_kg': 0,
    'boundary_geojson': boundary.toGeoJson(),
    'area_square_meters': boundary.areaSquareMeters,
    'location_updated_at': today.toIso8601String(),
    'total_pl_price_rupees': active ? 95000 : 0,
    'transportation_other_expenses_rupees': 0,
    'batch_month': selectedDay(DateTime(stocked.year, stocked.month)),
  };
  SharedPreferences.setMockInitialValues({
    selectedFarmerNameKey: longNames
        ? 'Sri Venkata Lakshmi Narasimha Rao from Coastal Aquaculture Farm'
        : 'Ravi Kumar',
    SeedRepository.farmKey: longNames
        ? 'Sri Venkata Lakshmi Narasimha Coastal Aquaculture Farm'
        : 'Coastal Farm',
    QuickInputRepository.pondsKey: [
      jsonEncode(
        pond(
          selectedSourcePond,
          longNames ? selectedPondLongName : 'Nursery 1',
          active: true,
        ),
      ),
      jsonEncode(pond(selectedDestinationPond, 'Pond 3')),
      jsonEncode(pond('selected-earlier-transfer', 'Pond 2')),
    ],
    QuickInputRepository.feedKey: [
      for (final (daysAgo, quantity) in [(5, 1500), (1, 45), (0, 40)])
        jsonEncode({
          'id': 'selected-feed-$daysAgo',
          'pond_id': selectedSourcePond,
          'feed_date': selectedDay(today.subtract(Duration(days: daysAgo))),
          'session_number': 1,
          'quantity_kg': quantity,
          'unit_price_snapshot': 75,
          'cost_snapshot': quantity * 75,
        }),
    ],
    'aqualedger.demo.applications.v1': [
      jsonEncode({
        'id': 'selected-treatment',
        'pond_id': selectedSourcePond,
        'treatment_date': selectedDay(today.subtract(const Duration(days: 5))),
        'application_date': today.toIso8601String(),
        'display_name': 'Mineral supplement',
        'quantity': 20,
        'unit': 'kg',
        'amount': 8500,
      }),
    ],
  });
  if (savedTransfer) {
    await NurseryShiftingRepository(demo: true).saveShift(
      NurseryShiftRequest(
        requestId: 'selected-saved-transfer',
        sourcePondId: selectedSourcePond,
        destinationPondId: 'selected-earlier-transfer',
        shiftDate: today.subtract(const Duration(days: 2)),
        shiftedPl: 50000,
      ),
    );
  }
  final prefs = await SharedPreferences.getInstance();
  await prefs.setStringList(
    QuickInputRepository.pondsKey,
    prefs.getStringList(QuickInputRepository.pondsKey)!.map((encoded) {
      final row = jsonDecode(encoded) as Map<String, dynamic>;
      row.putIfAbsent('location_updated_at', () => today.toIso8601String());
      return jsonEncode(row);
    }).toList(),
  );
}

/// Derives operational estimates using the existing demo repository. The
/// optional known costs are fixture-only recorded amounts, never app defaults.
class SelectedPondUiRepository extends DemoAppRepository {
  SelectedPondUiRepository({this.recordedFinancials = true});

  final bool recordedFinancials;

  @override
  Future<PondInsightsData> pondInsights(String pondId) async {
    final data = await super.pondInsights(pondId);
    if (!recordedFinancials) return data;
    final prefs = await SharedPreferences.getInstance();
    final records = (prefs.getStringList(QuickInputRepository.feedKey) ?? [])
        .map((row) => jsonDecode(row) as Map<String, dynamic>)
        .where((row) => row['pond_id'] == pondId);
    var feedCost = records.fold<double>(
      0,
      (sum, row) => sum + (row['cost_snapshot'] as num).toDouble(),
    );
    var treatmentCost =
        (prefs.getStringList('aqualedger.demo.applications.v1') ?? [])
            .map((row) => jsonDecode(row) as Map<String, dynamic>)
            .where((row) => row['pond_id'] == pondId)
            .fold<double>(
              0,
              (sum, row) => sum + (row['amount'] as num).toDouble(),
            );
    final pond = (prefs.getStringList(QuickInputRepository.pondsKey) ?? [])
        .map((row) => jsonDecode(row) as Map<String, dynamic>)
        .singleWhere((row) => row['id'] == pondId);
    var stockingCost = (pond['total_pl_price_rupees'] as num).toDouble();
    for (final encoded
        in prefs.getStringList(NurseryShiftingRepository.demoKey) ?? []) {
      final row = jsonDecode(encoded) as Map<String, dynamic>;
      final sign = row['source_pond_id'] == pondId
          ? -1
          : row['destination_pond_id'] == pondId
          ? 1
          : 0;
      feedCost += sign * (row['feed_cost_rupees'] as num? ?? 0).toDouble();
      treatmentCost +=
          sign * (row['application_cost_rupees'] as num? ?? 0).toDouble();
      stockingCost += sign * (row['pl_cost_rupees'] as num? ?? 0).toDouble();
    }
    return PondInsightsData(
      calculatedAt: data.calculatedAt,
      averageDailyFeedKg: data.averageDailyFeedKg,
      estimatedBiomassKg: data.estimatedBiomassKg,
      estimatedPopulation: data.estimatedPopulation,
      averageBodyWeightG: data.averageBodyWeightG,
      feedPercent: data.feedPercent,
      feedWindowDays: data.feedWindowDays,
      estimatedSurvivalPercent: data.estimatedSurvivalPercent,
      dailyGrowthG: data.dailyGrowthG,
      weeklyGrowthG: data.weeklyGrowthG,
      fcr: data.fcr,
      feedCost: feedCost,
      applicationCost: treatmentCost,
      otherExpenses: stockingCost,
      totalExpenditure: feedCost + treatmentCost + stockingCost,
      estimatedStockValue: data.estimatedStockValue,
      ruleVersion: data.ruleVersion,
      totalFeedKg: data.totalFeedKg,
      totalFeedComplete: data.totalFeedComplete,
      totalStockedPl: data.totalStockedPl,
      availablePl: data.availablePl,
      shiftedPl: data.shiftedPl,
      estimateMethod: data.estimateMethod,
      countSampleDate: data.countSampleDate,
      estimateBasisDate: data.estimateBasisDate,
      feedDate: data.feedDate,
      fcrBasisDate: data.fcrBasisDate,
      fcrFrozen: data.fcrFrozen,
    );
  }
}

Future<GoRouter> pumpSelectedPondPage(
  WidgetTester tester, {
  required Widget screen,
  required String path,
  double width = 390,
  double textScale = 1,
  GlobalKey? captureBoundary,
  bool recordedFinancials = true,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: path,
    routes: [
      GoRoute(
        path: path,
        builder: (context, state) => PageNavigation(path: path, child: screen),
      ),
      GoRoute(
        path: '/farmer/team',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('Team route opened'))),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('Login route opened'))),
      ),
      GoRoute(
        path: '/farmer/home',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('Home route opened'))),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appRepositoryProvider.overrideWith(
          (ref) =>
              SelectedPondUiRepository(recordedFinancials: recordedFinancials),
        ),
        quickInputRepositoryProvider.overrideWith(
          (ref) => QuickInputRepository(demo: true),
        ),
        nurseryShiftingRepositoryProvider.overrideWith(
          (ref) => NurseryShiftingRepository(demo: true),
        ),
        seedRepositoryProvider.overrideWith(
          (ref) => SeedRepository(demo: true),
        ),
      ],
      child: RepaintBoundary(
        key: captureBoundary,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Future<void> selectExistingNurseryPond(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('shift-existing-pond')));
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining('Pond 3').last);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const ValueKey('shift-shrimp-size')));
  await tester.enterText(find.byKey(const ValueKey('shift-shrimp-size')), '1');
  await tester.ensureVisible(find.byKey(const ValueKey('shift-total-weight')));
  await tester.enterText(
    find.byKey(const ValueKey('shift-total-weight')),
    '100',
  );
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}
