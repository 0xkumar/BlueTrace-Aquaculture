import 'dart:async';
import 'dart:convert';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/pond_cycles_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> crop(String id, String date, {String? closed}) => {
  'id': id,
  'pond_id': 'pond-a',
  'stocking_date': date,
  'closed_at': closed,
  'batch_month': '2026-05-01',
  'species': 'VANNAMEI',
  'hatchery_name': 'Blue Hatchery',
  'total_seed': 100000,
};

PondSummary pond({bool closed = false, bool unstocked = false}) => PondSummary(
  id: 'pond-a',
  name: 'Pond A',
  species: Species.vannamei,
  doc: unstocked ? 0 : 10,
  todayFeedKg: 0,
  latestCount: null,
  countAgeDays: null,
  estimatedBiomassKg: null,
  status: unstocked ? DataStatus.unstocked : DataStatus.missing,
  cycleClosed: closed,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final legacyLabel in [
    'Summer Crop 2026',
    'Winter Crop 2026',
    'Rainy Crop 2026',
    'Custom old crop',
  ]) {
    testWidgets('cycle card uses number and dates without $legacyLabel', (
      tester,
    ) async {
      final cycle = PondCycle.fromRow({
        ...crop('legacy', '2026-05-01'),
        'crop_name': legacyLabel,
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AquaTheme.light,
          home: Scaffold(
            body: PondCycleCard(pondId: 'pond-a', cycle: cycle, number: 1),
          ),
        ),
      );
      expect(find.text(legacyLabel), findsNothing);
      expect(find.text('Cycle 1'), findsOneWidget);
      expect(find.text('1 May 2026'), findsOneWidget);
      expect(find.text('May 2026 batch'), findsOneWidget);
      expect(cycle.cropName, legacyLabel);
      expect(tester.takeException(), isNull);
    });
  }

  test(
    'demo preserves separate cycles in the same batch for one pond',
    () async {
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.cyclesKey: [
          jsonEncode(crop('old', '2026-05-01', closed: '2026-06-30')),
          jsonEncode({...crop('other', '2026-08-01'), 'pond_id': 'pond-b'}),
          jsonEncode(crop('new', '2026-07-01')),
        ],
        QuickInputRepository.pondsKey: [
          jsonEncode({
            'id': 'pond-a',
            'stocking_date': '2026-07-01',
            'batch_month': '2026-07-01',
            'purchased_pl': 999,
          }),
        ],
      });
      final rows = await PondOverviewRepository(demo: true).cycles('pond-a');
      expect(rows.map((c) => c.id), ['new', 'old']);
      expect(rows.map((c) => c.batchMonth), [
        DateTime(2026, 5),
        DateTime(2026, 5),
      ]);
      expect(rows.map((c) => c.totalSeed), [100000, 100000]);
      expect(rows.first.isRunning, isTrue);
      expect(rows.last.isRunning, isFalse);
    },
  );

  test(
    'legacy demo crop is included once; unstocked pond has no cycles',
    () async {
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({
            'id': 'pond-a',
            'stocking_date': '2026-05-01',
            'closed_at': '2026-06-30',
            'purchased_pl': 90000,
            'bonus_pl': 10000,
          }),
          jsonEncode({'id': 'pond-b'}),
        ],
      });
      final repo = PondOverviewRepository(demo: true);
      final rows = await repo.cycles('pond-a');
      expect(rows, hasLength(1));
      expect(rows.single.totalSeed, 100000);
      expect(rows.single.batchMonth, isNull);
      expect(rows.single.isRunning, isFalse);
      expect(await repo.cycles('pond-b'), isEmpty);
    },
  );

  test('live cycles use authorized complete cycle metadata RPC', () async {
    final client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        expect(request.url.pathSegments.last, 'get_pond_cycles');
        expect(jsonDecode(request.body), {'p_pond': 'pond-a'});
        return http.Response(
          jsonEncode([
            {
              ...crop('new', '2026-07-01'),
              'cycle_number': 9,
              'harvest_date': null,
            },
            {
              ...crop('old', '2026-05-01', closed: '2026-06-30'),
              'cycle_number': 8,
              'harvest_date': '2026-06-29',
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    final rows = await PondOverviewRepository(
      demo: false,
      client: client,
    ).cycles('pond-a');
    expect(rows.map((cycle) => cycle.number), [9, 8]);
    expect(rows.last.harvestDate, DateTime(2026, 6, 29));
  });

  for (final state in ['running', 'closed', 'unstocked']) {
    testWidgets('$state pond cycle list remains accessible by its route', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final router = GoRouter(
        initialLocation: '/farmer/pond/pond-a',
        routes: [
          GoRoute(
            path: '/farmer/pond/pond-a',
            builder: (_, _) => const PondDetailScreen(pondId: 'pond-a'),
          ),
          GoRoute(
            path: '/farmer/pond/pond-a/cycles',
            builder: (_, _) => const PondCyclesScreen(pondId: 'pond-a'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondsProvider.overrideWith(
              (ref) async => [
                pond(
                  closed: state == 'closed',
                  unstocked: state == 'unstocked',
                ),
              ],
            ),
            quickPondsProvider.overrideWith(
              (ref) async => const [
                QuickPond({
                  'id': 'pond-a',
                  'name': 'Pond A',
                  'farm_id': 'farm',
                }),
              ],
            ),
            pondCyclesProvider('pond-a').overrideWith(
              (ref) async => [
                PondCycle.fromRow(crop('new', '2026-07-01')),
                PondCycle.fromRow(
                  crop('old', '2026-05-01', closed: '2026-06-30'),
                ),
              ],
            ),
          ],
          child: MaterialApp.router(
            theme: AquaTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pond Cycles'), findsNothing);
      router.push('/farmer/pond/pond-a/cycles');
      await tester.pumpAndSettle();
      expect(find.text('Pond A'), findsOneWidget);
      expect(find.text('Total cycles: 2'), findsOneWidget);
      expect(find.text('May 2026 batch'), findsNWidgets(2));
      expect(find.text('Running'), findsOneWidget);
      expect(find.text('Closed'), findsOneWidget);
      expect(find.text('Start date'), findsNWidgets(2));
      expect(find.text('Harvest date'), findsNWidgets(2));
      expect(find.text('Not recorded'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('pond-cycle-new'))).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey('pond-cycle-old'))).dy,
        ),
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Pond Overview'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('cycle list handles empty pond and retry after an error', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          quickPondsProvider.overrideWith(
            (ref) async => const [
              QuickPond({'id': 'pond-a', 'name': 'Pond A', 'farm_id': 'farm'}),
            ],
          ),
          pondCyclesProvider('pond-a').overrideWith((ref) async {
            if (++calls == 1) throw StateError('offline');
            return [];
          }),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const PondCyclesScreen(pondId: 'pond-a'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pond cycles unavailable'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No cycles yet'), findsOneWidget);
    expect(calls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'cycle list loads without summaries and updates its lightweight pond name',
    (tester) async {
      final names = Completer<List<QuickPond>>();
      var summaryLoads = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondsProvider.overrideWith((ref) async {
              summaryLoads++;
              return [pond()];
            }),
            quickPondsProvider.overrideWith((ref) => names.future),
            pondCyclesProvider('pond-a').overrideWith((ref) async => []),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const PondCyclesScreen(pondId: 'pond-a'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No cycles yet'), findsOneWidget);
      expect(find.text('This pond'), findsOneWidget);
      expect(summaryLoads, 0);

      names.complete(const [
        QuickPond({'id': 'pond-a', 'name': 'Pond A', 'farm_id': 'farm'}),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Pond A'), findsOneWidget);
      expect(find.text('This pond'), findsNothing);
      expect(find.text('No cycles yet'), findsOneWidget);
      expect(summaryLoads, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
