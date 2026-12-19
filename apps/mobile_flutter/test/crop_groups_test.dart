import 'dart:convert';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/crop_groups_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_organization_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_organization.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:shared_preferences/shared_preferences.dart';

PondSummary _pond(String id, String name) => PondSummary(
  id: id,
  name: name,
  species: Species.vannamei,
  doc: 20,
  todayFeedKg: 0,
  latestCount: null,
  countAgeDays: null,
  estimatedBiomassKg: null,
  status: DataStatus.good,
);
final _ponds = [_pond('p1', 'North Pond'), _pond('p2', 'South Pond')];
final _rows = [
  {
    'id': 'old',
    'pond_id': 'p1',
    'stocking_date': '2026-01-01',
    'closed_at': '2026-02-01',
  },
  {
    'id': 'summer-1',
    'pond_id': 'p1',
    'stocking_date': '2026-03-01',
    'crop_name': 'Summer Crop 2026',
    'closed_at': '2026-05-01',
  },
  {
    'id': 'winter-1',
    'pond_id': 'p1',
    'stocking_date': '2026-10-01',
    'crop_name': 'Winter Crop 2026',
  },
  {
    'id': 'summer-2',
    'pond_id': 'p2',
    'stocking_date': '2026-03-02',
    'crop_name': 'summer crop 2026',
  },
  {
    'id': 'private',
    'pond_id': 'inaccessible',
    'stocking_date': '2026-03-02',
    'crop_name': 'Private crop',
  },
];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'groups retain every historical cycle, exclude inaccessible ponds and keep yearly numbers',
    () {
      final groups = CropGroupsRepository.groupCycles(_rows, _ponds);
      expect(groups, hasLength(3));
      final summer = groups.singleWhere(
        (group) => group.id == 'crop:summer crop 2026',
      );
      expect(summer.pondCount, 2);
      expect(summer.cycles, hasLength(2));
      expect(
        summer.cycles.singleWhere((entry) => entry.pond.id == 'p1').number,
        2,
      );
      expect(groups.last.name, 'Unassigned');
      expect(
        groups
            .singleWhere((group) => group.id == 'crop:winter crop 2026')
            .cycles
            .single
            .number,
        3,
      );
      expect(summer.matches('south'), isTrue);
    },
  );

  test(
    'legacy stocked demo ponds enter Unassigned once and ready ponds are omitted',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode({
          'id': 'p1',
          'stocking_date': '2026-01-01',
          'closed_at': '2026-02-01',
        }),
        jsonEncode({'id': 'p2', 'stocking_date': null}),
      ]);
      final repo = CropGroupsRepository(demo: true);
      expect((await repo.groups(_ponds)).single.cycles, hasLength(1));
      await prefs.setStringList(QuickInputRepository.cyclesKey, [
        jsonEncode(_rows.first),
      ]);
      expect((await repo.groups(_ponds)).single.cycles, hasLength(1));
    },
  );

  testWidgets(
    'retired Crops filter supports the current All tab on narrow screens',
    (t) async {
      t.view.physicalSize = const Size(320, 780);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final router = GoRouter(
        initialLocation: '/farmer/ponds',
        routes: [
          GoRoute(
            path: '/farmer/ponds',
            builder: (_, _) => const FarmerPondsScreen(),
          ),
          GoRoute(
            path: '/farmer/pond/:id/cycles/:cycleId',
            builder: (_, state) => Scaffold(
              body: Text(
                'Saved history ${state.pathParameters['id']} ${state.pathParameters['cycleId']}',
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        QuickInputRepository.cyclesKey,
        _rows.map(jsonEncode).toList(),
      );
      await prefs.setString('aqualedger.your-ponds.filter.v1:demo', 'crops');
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            pondsProvider.overrideWith((ref) async => _ponds),
            pondOrganizationProvider.overrideWith(
              (ref) async => const PondOrganization.empty(),
            ),
            seedFarmsProvider.overrideWith((ref) async => const <FarmChoice>[]),
          ],
          child: MaterialApp.router(
            theme: AquaTheme.light,
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Running\u00a02'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('pond-list-filter')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('pond-filter-crops')), findsNothing);
      for (final value in ['preparation', 'starred']) {
        expect(find.byKey(ValueKey('pond-filter-$value')), findsWidgets);
      }
      expect(find.byKey(const ValueKey('pond-filter-blocks')), findsNothing);
      await t.tap(find.byKey(const ValueKey('pond-filter-close')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('pond-primary-tab-0')));
      await t.pumpAndSettle();
      expect(find.text('All\u00a02'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-p1')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-p2')), findsOneWidget);
      expect(
        (prefs.getStringList(QuickInputRepository.cyclesKey))!.length,
        _rows.length,
      );
      expect(t.takeException(), isNull);
    },
  );
}
