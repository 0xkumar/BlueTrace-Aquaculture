import 'dart:convert';
import 'package:latlong2/latlong.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/features/farmer/add_pond_screen.dart';
import 'package:aqualedger_mobile/core/domain/pond_measurements.dart';
import 'package:aqualedger_mobile/features/auth/auth_screens.dart';
import 'package:aqualedger_mobile/features/farmer/compact_record_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('area truncates without rounding or floating point loss', () {
    for (final (text, expected) in [
      ('0.65', 0.65),
      ('0.345556', 0.34),
      ('0.349999', 0.34),
      ('0.29', 0.29),
      ('1.999999', 1.99),
      ('2', 2.0),
    ]) {
      expect(PondMeasurements.parseArea(text), expected);
    }
    for (final invalid in ['', '0', '0.009', '-1', 'NaN', 'Infinity', '1e3']) {
      expect(() => PondMeasurements.parseArea(invalid), throwsFormatException);
    }
  });

  test(
    'manual pond saves hectares and meters and loads in dashboard',
    () async {
      final repository = QuickInputRepository(demo: true);
      await repository.createPond(
        id: 'manual',
        farmId: 'farm',
        name: 'South Pond',
        area: 0.65999,
        areaUnit: 'hectare',
        depth: 1.5,
        depthUnit: 'meters',
      );
      final pond = (await repository.ponds()).single;
      expect(pond.data['area'], 0.65);
      expect(pond.data['area_square_meters'], 6500);
      expect(pond.data['depth_meters'], 1.5);
      expect(pond.data['boundary_geojson'], isNull);
      expect(pond.active, false);
      final dashboard = (await DemoAppRepository().farmerPonds()).single;
      expect(dashboard.areaSquareMeters, 6500);
      expect(dashboard.boundary, isNull);
    },
  );

  test('live pond RPC sends entered units with truncated area', () async {
    Map<String, dynamic>? payload;
    final client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/rpc/create_pond_with_initial_costs')) {
          payload = jsonDecode(request.body)['p_pond'];
          return http.Response(
            '"pond-id"',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    await QuickInputRepository(demo: false, client: client).createPond(
      id: 'pond-id',
      farmId: 'farm',
      name: 'North Pond',
      area: 0.345556,
      depth: 5,
    );
    expect(payload!['area'], 0.34);
    expect(payload!['area_unit'], 'acre');
    expect(payload!['depth'], 5);
    expect(payload!['depth_unit'], 'feet');
    expect(payload!.containsKey('boundary_geojson'), false);
  });

  testWidgets('pond unit selectors work at narrow width and enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          seedFarmsProvider.overrideWith(
            (ref) async => const [FarmChoice('farm', 'Blue Farm')],
          ),
          quickInputRepositoryProvider.overrideWithValue(
            QuickInputRepository(demo: true),
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: const AddPondScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Acres'), findsOneWidget);
    expect(find.text('Feet'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('pond-name')),
      'Unit Pond',
    );
    await tester.enterText(find.byKey(const ValueKey('pond-area')), '0.65');
    await tester.enterText(find.byKey(const ValueKey('pond-depth')), '1.5');
    tester.testTextInput.hide();
    await tester.tap(find.byKey(const ValueKey('pond-area-unit')));
    await tester.pumpAndSettle();
    for (final label in ['Acres', 'Hectares']) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.text(label).last,
      );
      expect(
        paragraph.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: label.length),
        ),
        hasLength(1),
        reason: '$label must remain on one horizontal line in the unit menu.',
      );
    }
    await tester.tap(find.text('Hectares').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pond-depth-unit')));
    await tester.pumpAndSettle();
    for (final label in ['Feet', 'Meters']) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.text(label).last,
      );
      expect(
        paragraph.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: label.length),
        ),
        hasLength(1),
        reason: '$label must remain on one horizontal line in the unit menu.',
      );
    }
    await tester.tap(find.text('Meters').last);
    await tester.pumpAndSettle();
    final draw = find.byKey(const ValueKey('draw-pond'));
    await tester.ensureVisible(draw);
    await tester.tap(draw);
    Navigator.of(tester.element(find.byType(AddPondScreen))).pop(
      PondBoundary(const [
        LatLng(16, 81),
        LatLng(16, 81.001),
        LatLng(16.001, 81.001),
      ]),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('create-pond')));
    await tester.pumpAndSettle();
    expect(find.text('Pond Created Successfully'), findsOneWidget);
    final saved = (await QuickInputRepository(demo: true).ponds()).single;
    expect(saved.data['area_square_meters'], 6500);
    expect(saved.data['depth_meters'], 1.5);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Create Farm uses compact fields and saves the three details', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      initialLocation: '/setup',
      routes: [
        GoRoute(
          path: '/setup',
          builder: (_, _) => const FarmerOnboardingScreen(),
        ),
        GoRoute(
          path: '/farmer/home',
          builder: (_, _) => const Scaffold(body: Text('Farm ready')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(theme: AquaTheme.light, routerConfig: router),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('create-farm')));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter the farm name, farm location and admin name.'),
      findsOneWidget,
    );
    ScaffoldMessenger.of(
      tester.element(find.byKey(const ValueKey('create-farm'))),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    for (final (key, text) in [
      ('farm-name', 'Blue Farm'),
      ('farm-location', 'Nellore'),
      ('farm-admin-name', 'Kumar'),
    ]) {
      final field = find.byKey(ValueKey(key));
      expect(
        tester.widget<TextField>(field).style,
        CompactRecordControls.value,
      );
      await tester.enterText(field, text);
    }
    tester.testTextInput.hide();
    await tester.tap(find.byKey(const ValueKey('create-farm')));
    await tester.pumpAndSettle();
    expect(find.text('Farm ready'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('aqualedger.demo.farm.v1'), 'Blue Farm');
    expect(prefs.getString('aqualedger.demo.farm-location.v1'), 'Nellore');
    expect(prefs.getString('aqualedger.demo.farmer-name.v1'), 'Kumar');
    expect(tester.takeException(), isNull);
  });
}
