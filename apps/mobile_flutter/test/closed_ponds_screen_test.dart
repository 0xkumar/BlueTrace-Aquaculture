import 'dart:convert';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _active = PondSummary(
  id: 'active-a',
  name: 'Pond A',
  species: Species.vannamei,
  doc: 20,
  todayFeedKg: 8,
  latestCount: null,
  countAgeDays: null,
  estimatedBiomassKg: null,
  status: DataStatus.missing,
  cultureStartDate: null,
);

final _closed = PondSummary(
  id: 'closed-a',
  name: 'Pond A',
  species: Species.vannamei,
  doc: 90,
  todayFeedKg: 0,
  latestCount: null,
  countAgeDays: null,
  estimatedBiomassKg: null,
  status: DataStatus.missing,
  cycleClosed: true,
  cultureStartDate: DateTime(2026, 1, 3),
  closedAt: DateTime(2026, 4, 2),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('closed crops remain ready ponds with cycle history access', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      initialLocation: '/farmer/ponds',
      routes: [
        GoRoute(
          path: '/farmer/ponds',
          builder: (_, _) => const FarmerPondsScreen(),
        ),
        GoRoute(
          path: '/farmer/pond/:id/cycles',
          builder: (_, state) =>
              Scaffold(body: Text('History ${state.pathParameters['id']}')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith((ref) async => [_active, _closed]),
        ],
        child: MaterialApp.router(theme: AquaTheme.light, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Closed Ponds (1)'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('pond-primary-tab-0')));
    await tester.pumpAndSettle();
    expect(find.text('All\u00a02'), findsOneWidget);
    expect(find.text('Open Pond'), findsNWidgets(2));
    expect(find.text('+ Add feed'), findsNothing);
    expect(find.text('Pond A'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pond-filter-ready')).last);
    await tester.tap(find.byKey(const ValueKey('pond-filter-apply')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pond-card-active-a')), findsNothing);
    expect(find.byKey(const ValueKey('pond-card-closed-a')), findsOneWidget);
    expect(find.text('Open Pond'), findsOneWidget);
    expect(find.text('Start Cycle'), findsOneWidget);
    expect(find.textContaining('DOC'), findsNothing);
    expect(find.text('No preparation records yet.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pond-cycle-history-closed-a')));
    await tester.pumpAndSettle();
    expect(find.text('History closed-a'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    'a permanent pond name stays reserved after closing its cycle',
    () async {
      SharedPreferences.setMockInitialValues({
        SeedRepository.pondsKey: [
          jsonEncode({
            'id': 'old-cycle',
            'farm_id': 'farm-a',
            'name': 'Pond A',
            'status': 'CLOSED',
            'stocking_date': '2026-01-03',
            'closed_at': '2026-04-02T12:00:00Z',
          }),
        ],
      });
      final repository = DemoAppRepository();
      final boundary = PondBoundary(const [
        LatLng(16, 81),
        LatLng(16, 81.001),
        LatLng(16.001, 81.001),
        LatLng(16.001, 81),
      ]);
      Future<void> addPond(String farmId) => repository.createPond(
        name: 'Pond A',
        species: Species.vannamei,
        stockingDate: DateTime(2026, 5, 1),
        purchasedPl: 100000,
        bonusPl: 0,
        boundary: boundary,
        farmId: farmId,
      );

      await expectLater(addPond('farm-a'), throwsFormatException);
      await addPond('farm-b');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(SeedRepository.pondsKey), hasLength(2));
    },
  );
}
