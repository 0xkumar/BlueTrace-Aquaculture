import 'package:aqualedger_mobile/features/farmer/quick_cycle_screen.dart';
import 'dart:convert';
import 'dart:async';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_edit_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_sharing_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/pond_edit_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_sharing_screen.dart';
import 'package:aqualedger_mobile/features/farmer/shared_pond_design.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'pond_overview_screen_test.dart' as overview;

Map<String, dynamic> sharedFixture() => {
  'share_code': 'a1b2c3',
  'pond': {
    'id': 'shared-pond',
    'name': 'Shared Pond A',
    'species': 'VANNAMEI',
    'doc': 30,
    'purchased_pl': 100000,
    'bonus_pl': 0,
    'check_tray_count': 2,
    'area_square_meters': 4000,
    'today_feed_kg': 20,
    'latest_count': 100,
  },
  'cycle': {
    'id': 'shared-crop',
    'stocking_date': '2026-10-01',
    'total_seed': 100000,
  },
  'archive': {
    'cycle': {
      'id': 'shared-crop',
      'stocking_date': '2026-10-01',
      'total_seed': 100000,
      'total_feed_kg': 500,
    },
    'feeds': [
      {'feed_date': '2026-10-30', 'session_number': 1, 'quantity_kg': 20},
    ],
    'trays': [
      {
        'feeding_date': '2026-10-10',
        'feed_number': 1,
        'check_after_minutes': 60,
        'readings': ['EMPTY', 'FEW', 'LOT', 'EMPTY'],
      },
    ],
  },
};

class TestSharingRepository extends PondSharingRepository {
  TestSharingRepository() : super(demo: true);
  SharedPondCycle? shared = SharedPondCycle.fromJson(sharedFixture());
  final searches = <String>[];
  int loads = 0;
  Completer<SharedPondCycle?>? pending;
  final visibilityWrites = <bool>[];
  PondCycleSharing sharing = const PondCycleSharing(
    cropId: 'shared-crop',
    code: 'a1b2c3',
  );
  @override
  Future<PondCycleSharing?> settings(String pondId) async => sharing;
  @override
  Future<PondCycleSharing> setVisibility(String pondId, bool shared) async {
    visibilityWrites.add(shared);
    sharing = PondCycleSharing(
      cropId: 'shared-crop',
      code: shared ? 'a1b2c3' : null,
    );
    return sharing;
  }

  @override
  Future<SharedPondCycle?> search(String code) async {
    searches.add(code);
    return code == 'a1b2c3' ? shared : null;
  }

  @override
  Future<SharedPondCycle?> load(String code) async {
    loads++;
    return pending == null ? shared : await pending!.future;
  }
}

class _OwnerEditRepository extends PondEditRepository {
  _OwnerEditRepository() : super(demo: true);
  @override
  Future<PondEditContext> context(String pondId) async =>
      PondEditContext.fromJson({
        'pond': {
          'id': pondId,
          'farm_id': 'overview-farm',
          'name': 'Pond A1',
          'area': 1.0,
          'area_unit': 'acre',
          'depth': 5.0,
          'depth_unit': 'feet',
        },
        'cycle': {
          'id': 'owner-crop',
          'total_seed': 100000,
          'stocking_date': '2026-10-01',
          'batch_month': '2026-10-01',
          'check_tray_count': 4,
          'hatchery_name': 'Coastal Hatchery',
          'species': 'VANNAMEI',
        },
        'can_edit_stocking': true,
      });
}

Future<void> selectSharedRecord(
  WidgetTester tester,
  SharedPondRecord record,
) async {
  final recordsTab = find.byKey(const ValueKey('shared-tab-2'));
  if (recordsTab.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      recordsTab,
      150,
      scrollable: find
          .descendant(
            of: find.byType(SharedPondScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
  }
  await tester.ensureVisible(recordsTab);
  await tester.tap(find.byKey(const ValueKey('shared-tab-2')));
  await tester.pumpAndSettle();
  final picker = find.byKey(const ValueKey('shared-record-type'));
  if (picker.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      picker,
      150,
      scrollable: find
          .descendant(
            of: find.byType(SharedPondScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
  }
  await Scrollable.ensureVisible(tester.element(picker), alignment: .3);
  await tester.pumpAndSettle();
  await tester.tap(picker);
  await tester.pumpAndSettle();
  final option = find.text(record.label).last;
  await tester.ensureVisible(option);
  await tester.tap(option);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'owner overview menu opens both editors and retains the shared ID in pond identity',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = TestSharingRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondsProvider.overrideWith((_) async => [overview.overviewPond()]),
            pondInsightsProvider(
              overview.overviewPondId,
            ).overrideWith((_) async => overview.overviewInsights()),
            pondCropFeedBreakdownProvider(
              overview.overviewPondId,
            ).overrideWith((_) async => null),
            seedFarmsProvider.overrideWith(
              (_) async => const [FarmChoice('overview-farm', 'Owner Farm')],
            ),
            pondSharingRepositoryProvider.overrideWithValue(repository),
            pondEditRepositoryProvider.overrideWithValue(
              _OwnerEditRepository(),
            ),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const PondDetailScreen(pondId: overview.overviewPondId),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pond-share-code')), findsOneWidget);
      expect(find.text('ID a1b2c3'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pond-overview-header')),
          matching: find.text('ID a1b2c3'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('pond-overview-menu')));
      await tester.pumpAndSettle();
      for (final option in ['Edit Cycle', 'Edit Pond', 'Viewing access']) {
        expect(find.text(option), findsOneWidget);
      }
      await tester.tap(find.text('Edit Cycle'));
      await tester.pumpAndSettle();
      expect(find.byType(QuickCycleScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('cycle-total-seed')), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pond-overview-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit Pond'));
      await tester.pumpAndSettle();
      expect(find.byType(EditPondScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('edit-pond-area')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'owner can revoke sharing and Selected users remains unavailable',
    (tester) async {
      final repository = TestSharingRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondSharingRepositoryProvider.overrideWithValue(repository),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const PondSharingScreen(pondId: 'owner-pond'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('a1b2c3'), findsOneWidget);
      expect(
        tester
            .widget<ListTile>(find.widgetWithText(ListTile, 'Selected users'))
            .enabled,
        isFalse,
      );
      await tester.tap(find.text('Private'));
      await tester.pumpAndSettle();
      expect(repository.visibilityWrites, [false]);
      expect(find.text('a1b2c3'), findsNothing);
      await tester.tap(find.text('Everyone on BlueTrace'));
      await tester.pumpAndSettle();
      expect(repository.visibilityWrites, [false, true]);
      expect(find.text('a1b2c3'), findsOneWidget);
    },
  );

  test(
    'shared RPC repository uses exact code and handles throttling without a data parse',
    () async {
      final calls = <String>[];
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          calls.add(request.url.pathSegments.last);
          final body = jsonDecode(request.body) as Map;
          expect(body, {'p_code': 'a1b2c3'});
          return http.Response(
            jsonEncode(
              calls.length == 1 ? sharedFixture() : {'error': 'RATE_LIMITED'},
            ),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = PondSharingRepository(demo: false, client: client);
      expect(await repo.search('partial'), isNull);
      expect(calls, isEmpty);
      expect((await repo.search('a1b2c3'))!.archive.history.financials, isNull);
      await expectLater(repo.load('a1b2c3'), throwsA(isA<FormatException>()));
      expect(calls, ['search_shared_pond_cycle', 'get_shared_pond_cycle']);
    },
  );

  testWidgets(
    'exact shared ID works with no owned ponds and exposes only Open pond',
    (tester) async {
      final repo = TestSharingRepository();
      final router = GoRouter(
        initialLocation: '/farmer/ponds',
        routes: [
          GoRoute(
            path: '/farmer/ponds',
            builder: (_, _) => const FarmerPondsScreen(),
          ),
          GoRoute(
            path: '/farmer/shared-cycle/:code',
            builder: (_, state) =>
                SharedPondScreen(code: state.pathParameters['code']!),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondSharingRepositoryProvider.overrideWithValue(repo),
            pondsProvider.overrideWith((_) async => []),
            seedFarmsProvider.overrideWith((_) async => <FarmChoice>[]),
          ],
          child: MaterialApp.router(
            theme: AquaTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pond-primary-tab-0')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('pond-search')),
        'A1B2C3',
      );
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pumpAndSettle();
      expect(repo.searches, ['a1b2c3']);
      expect(find.text('Shared Pond A'), findsOneWidget);
      expect(find.text('View only'), findsOneWidget);
      expect(find.text('+ Add feed'), findsNothing);
      expect(
        find.byKey(const ValueKey('pond-cycle-history-shared-pond')),
        findsNothing,
      );
      await tester.tap(find.text('Open Pond'));
      await tester.pumpAndSettle();
      expect(find.text('View only · Shared by pond owner'), findsOneWidget);
      expect(find.byIcon(Icons.more_vert), findsNothing);
      expect(find.text('Pond Economics'), findsNothing);
      expect(find.text('1,00,000'), findsOneWidget);
      repo.shared = null;
      await tester.tap(find.byTooltip('Refresh shared cycle'));
      await tester.pumpAndSettle();
      expect(find.text('Shared cycle unavailable'), findsOneWidget);
      expect(find.text('Shared Pond A'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  Future<ScrollController> openScrolledSharedWater(
    WidgetTester tester,
    TestSharingRepository repo,
  ) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = sharedFixture();
    (fixture['archive'] as Map)['water_reports'] = [
      {
        'report_date': '2026-10-30',
        'ph': 8,
        'salinity': 15,
        'carbonates': 10,
        'bicarbonates': 120,
        'total_alkalinity': 130,
        'calcium': 40,
        'magnesium': 80,
        'total_hardness': 429.32,
        'potassium': 20,
        'sodium': 200,
        'total_ammonia': 0.1,
        'un_ionised_ammonia': 0.0123,
        'nitrites': 0.2,
      },
    ];
    repo.shared = SharedPondCycle.fromJson(fixture);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [pondSharingRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const SharedPondScreen(code: 'a1b2c3'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await selectSharedRecord(tester, SharedPondRecord.water);
    final list = find.byKey(const PageStorageKey('shared-pond-a1b2c3'));
    final controller = tester.widget<CustomScrollView>(list).controller!;
    expect(controller.position.maxScrollExtent, greaterThan(180));
    controller.jumpTo(180);
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('public pond stays still beyond the old refresh interval', (
    tester,
  ) async {
    final repo = TestSharingRepository();
    final scroll = await openScrolledSharedWater(tester, repo);
    expect(repo.loads, 1);
    await tester.pump(const Duration(minutes: 3));
    await tester.pumpAndSettle();
    expect(repo.loads, 1);
    expect(scroll.offset, closeTo(180, 0.01));
    expect(
      tester
          .widget<AquaDropdownButton<SharedPondRecord>>(
            find.byKey(const ValueKey('shared-record-type')),
          )
          .value,
      SharedPondRecord.water,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('manual refresh keeps records, selected tab and scroll mounted', (
    tester,
  ) async {
    final repo = TestSharingRepository();
    final scroll = await openScrolledSharedWater(tester, repo);
    final list = find.byKey(const PageStorageKey('shared-pond-a1b2c3'));
    final element = tester.element(list);
    repo.pending = Completer<SharedPondCycle?>();
    await tester.tap(find.byTooltip('Refresh shared cycle'));
    await tester.pump();
    expect(repo.loads, 2);
    expect(tester.element(list), same(element));
    expect(scroll.offset, closeTo(180, 0.01));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is IconButton &&
                  widget.tooltip == 'Refresh shared cycle',
            ),
          )
          .onPressed,
      isNull,
    );
    final updated = sharedFixture();
    updated['archive'] = {
      ...repo.shared!.archiveData!,
      'water_reports': [
        {
          ...Map<String, dynamic>.from(
            (repo.shared!.archiveData!['water_reports'] as List).single as Map,
          ),
          'ph': 8.4,
        },
      ],
    };
    repo.pending!.complete(SharedPondCycle.fromJson(updated));
    await tester.pumpAndSettle();
    expect(tester.element(list), same(element));
    expect(scroll.offset, closeTo(180, 0.01));
    expect(find.text('8.4'), findsOneWidget);
    expect(
      tester
          .widget<AquaDropdownButton<SharedPondRecord>>(
            find.byKey(const ValueKey('shared-record-type')),
          )
          .value,
      SharedPondRecord.water,
    );
    expect(tester.takeException(), isNull);
  });

  for (final failure in [false, true]) {
    testWidgets(
      'resume checks access without blinking and hides records after ${failure ? 'an error' : 'revocation'}',
      (tester) async {
        final repo = TestSharingRepository();
        final scroll = await openScrolledSharedWater(tester, repo);
        repo.pending = Completer<SharedPondCycle?>();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(repo.loads, 2);
        expect(
          find.byKey(const PageStorageKey('shared-pond-a1b2c3')),
          findsOneWidget,
        );
        expect(scroll.offset, closeTo(180, 0.01));
        expect(find.byType(CircularProgressIndicator), findsNothing);
        if (failure) {
          repo.pending!.completeError(StateError('offline'));
        } else {
          repo.pending!.complete(null);
        }
        await tester.pumpAndSettle();
        expect(find.text('Shared cycle unavailable'), findsOneWidget);
        expect(
          find.byKey(const PageStorageKey('shared-pond-a1b2c3')),
          findsNothing,
        );
        expect(find.text('Shared Pond A'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'shared tray history retains all four old readings after a change to two trays',
    (tester) async {
      final repo = TestSharingRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [pondSharingRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const SharedPondScreen(code: 'a1b2c3'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await selectSharedRecord(tester, SharedPondRecord.trays);
      expect(find.text('Tray 4'), findsWidgets);
      expect(find.text('Edit'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
