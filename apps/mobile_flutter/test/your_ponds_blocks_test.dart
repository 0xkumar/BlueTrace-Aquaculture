import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_organization_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_list_preferences.dart';
import 'package:aqualedger_mobile/core/data/pond_sharing_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_organization.dart';
import 'package:aqualedger_mobile/core/domain/pond_list_sort.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/pond_activity_screen.dart';
import 'package:aqualedger_mobile/features/farmer/create_pond_block_screen.dart';
import 'package:aqualedger_mobile/features/farmer/edit_pond_blocks_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

PondSummary _pond(
  String id,
  String name, {
  bool running = true,
  bool closed = false,
  int? doc,
  int preparation = 0,
  String farm = 'farm',
}) => PondSummary(
  id: id,
  name: name,
  farmId: farm,
  species: Species.vannamei,
  doc: doc ?? (running ? 30 : 0),
  cycleClosed: closed,
  preparationRecordCount: preparation,
  preparationCostRupees: preparation > 0 ? 150 : 0,
  purchasedPl: running ? 100000 : 0,
  todayFeedKg: 8,
  latestCount: null,
  countAgeDays: null,
  estimatedBiomassKg: null,
  status: running ? DataStatus.good : DataStatus.unstocked,
);

final _ponds = [_pond('one', 'North pond'), _pond('two', 'South pond')];

class _SharingRepository extends PondSharingRepository {
  _SharingRepository() : super(demo: true);

  int searches = 0;

  SharedPondCycle? shared = SharedPondCycle.fromJson({
    'share_code': 'a1b2c3',
    'pond': {
      'id': 'public-pond',
      'name': 'Public pond',
      'species': 'VANNAMEI',
      'doc': 30,
      'purchased_pl': 100000,
    },
    'cycle': {'id': 'public-cycle', 'stocking_date': '2026-10-01'},
  });

  @override
  Future<SharedPondCycle?> search(String code) async {
    searches++;
    return code == 'a1b2c3' ? shared : null;
  }

  @override
  Future<SharedPondCycle?> load(String code) async => search(code);
}

class _ReloadableOrganization extends PondOrganizationRepository {
  _ReloadableOrganization() : super(demo: true);
  bool fail = false;
  PondOrganization? current;

  @override
  Future<PondOrganization> load() async {
    if (fail) throw StateError('offline');
    return current ?? await super.load();
  }
}

Future<GoRouter> _pumpPonds(
  WidgetTester tester, {
  required PondOrganizationRepository organization,
  List<PondSummary>? ponds,
  Future<List<PondSummary>> Function()? pondsLoader,
  PondSharingRepository? sharing,
  GlobalKey? capture,
  double height = 1100,
  double width = 390,
  double scale = 1,
  String initialLocation = '/farmer/ponds',
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/farmer/ponds',
        builder: (_, _) => const FarmerPondsScreen(),
      ),
      GoRoute(
        path: '/farmer/edit-blocks',
        builder: (_, _) => const EditPondBlocksScreen(),
      ),
      GoRoute(
        path: '/farmer/blocks/:id',
        builder: (_, state) => FarmerPondsScreen.block(
          blockId: state.pathParameters['id']!,
          blockName: state.extra as String?,
        ),
      ),
      GoRoute(
        path: '/farmer/pond/:id',
        builder: (_, state) => Scaffold(
          body: Text('Pond destination ${state.pathParameters['id']}'),
        ),
      ),
      GoRoute(
        path: '/farmer/pond/:id/cycles',
        builder: (_, state) => Scaffold(
          body: Text('History destination ${state.pathParameters['id']}'),
        ),
      ),
      GoRoute(
        path: '/farmer/quick-input/feed',
        builder: (_, state) => Scaffold(
          body: Text('Feed destination ${state.uri.queryParameters['pond']}'),
        ),
      ),
      GoRoute(
        path: '/farmer/quick-input/start-cycle',
        builder: (_, state) => Scaffold(
          body: Text('Start destination ${state.uri.queryParameters['pond']}'),
        ),
      ),
      GoRoute(
        path: '/farmer/add-pond',
        builder: (_, _) => const Scaffold(body: Text('Add pond destination')),
      ),
      GoRoute(
        path: '/farmer/shared-cycle/:code',
        builder: (_, state) => Scaffold(
          body: Text('Shared destination ${state.pathParameters['code']}'),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pondsProvider.overrideWith(
          (_) async => pondsLoader != null ? pondsLoader() : ponds ?? _ponds,
        ),
        seedFarmsProvider.overrideWith(
          (_) async => const [FarmChoice('farm', 'Blue Farm')],
        ),
        pondOrganizationRepositoryProvider.overrideWithValue(organization),
        if (sharing != null)
          pondSharingRepositoryProvider.overrideWithValue(sharing),
      ],
      child: RepaintBoundary(
        key: capture,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Future<void> _selectFilter(WidgetTester tester, String filter) async {
  const labels = {
    'running': 'Running',
    'preparation': 'Preparation',
    'all': 'All',
    'ready': 'Ready',
    'starred': 'Starred',
    'blocks': 'Blocks',
  };
  final visible = find.textContaining(RegExp('^${labels[filter]}\u00a0'));
  if (visible.evaluate().isNotEmpty) {
    await tester.tap(visible.first);
    await tester.pumpAndSettle();
    return;
  }
  await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(ValueKey('pond-filter-$filter')).last);
  await tester.tap(find.byKey(ValueKey('pond-filter-$filter')).last);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const ValueKey('pond-filter-apply')));
  await tester.tap(find.byKey(const ValueKey('pond-filter-apply')));
  await tester.pumpAndSettle();
}

Future<void> _dismissSuccess(WidgetTester tester, String title) async {
  final dialog = find.byKey(const ValueKey('block-success-dialog'));
  expect(dialog, findsOneWidget);
  expect(find.text(title), findsOneWidget);
  final center = tester.getCenter(dialog);
  expect(center.dx, closeTo(tester.view.physicalSize.width / 2, 1));
  expect(center.dy, closeTo(tester.view.physicalSize.height / 2, 24));
  await tester.tap(find.byKey(const ValueKey('block-success-done')));
  await tester.pumpAndSettle();
  expect(dialog, findsNothing);
}

Future<void> _loadCaptureFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    final fonts = FontLoader('Noto Sans');
    for (final weight in ['Regular', 'Bold']) {
      fonts.addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
            ).readAsBytes(),
          ),
        ),
      );
    }
    await fonts.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ).readAsBytes(),
          ),
        ),
      );
    await icons.load();
  });
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  expect(tester.takeException(), isNull);
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory(
      Platform.environment['BLUETRACE_POND_CAPTURE_DIR'] ??
          '../../preview/pond-blocks-implemented',
    )..createSync(recursive: true);
    await File(
      '${directory.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  testWidgets(
    'existing three menu options retain their style and Pond Activity opens for the selected farm',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await _pumpPonds(
        tester,
        organization: PondOrganizationRepository(demo: true),
      );
      await tester.tap(find.byKey(const ValueKey('your-ponds-menu')));
      await tester.pumpAndSettle();
      final styles = [
        for (final label in [
          'Create Pond',
          'Create Block',
          'Edit Block',
          'Pond Activity',
        ])
          DefaultTextStyle.of(tester.element(find.text(label))).style,
      ];
      expect(styles.every((style) => style == styles.first), isTrue);
      await tester.tap(find.text('Pond Activity'));
      await tester.pumpAndSettle();
      final screen = tester.widget<PondActivityScreen>(
        find.byType(PondActivityScreen),
      );
      expect(screen.farmId, 'farm');
      expect(screen.farmName, 'Blue Farm');
      expect(find.text('No Pond Activity yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'aqualedger.your-ponds.filter.v1:demo': 'all',
      SeedRepository.pondsKey: [
        for (final pond in _ponds) jsonEncode({'id': pond.id}),
      ],
    }),
  );

  testWidgets(
    'Fresh list opens All with All Running Starred as equal compact tabs',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await _pumpPonds(
        tester,
        organization: PondOrganizationRepository(demo: true),
        ponds: [
          _pond('one', 'Running pond'),
          _pond('two', 'Preparing pond', running: false, preparation: 1),
          _pond('three', 'Ready pond', running: false),
        ],
      );
      final sizes = [
        for (var i = 0; i < 3; i++)
          tester.getSize(find.byKey(ValueKey('pond-primary-tab-$i'))),
      ];
      expect(sizes.map((s) => s.height).toSet(), {32.0});
      expect(sizes[0].width, closeTo(sizes[1].width, .01));
      expect(sizes[1].width, closeTo(sizes[2].width, .01));
      expect(find.text('All\u00a03'), findsOneWidget);
      expect(find.text('Running\u00a01'), findsOneWidget);
      expect(find.text('Starred\u00a00'), findsOneWidget);
      expect(
        tester
            .widget<Material>(find.byKey(const ValueKey('pond-primary-tab-0')))
            .color,
        AquaColors.brand,
      );
      for (final id in ['one', 'two', 'three']) {
        expect(find.byKey(ValueKey('pond-card-$id')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('pond-list-sort')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final states in [
    (false, false),
    (false, true),
    (true, false),
    (true, true),
  ]) {
    for (final width in [320.0, 390.0]) {
      testWidgets(
        'Default tabs stay All Running Starred with preparation=${states.$1}, ready=${states.$2} at $width',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          final capture = GlobalKey();
          await _pumpPonds(
            tester,
            organization: PondOrganizationRepository(demo: true),
            width: width,
            capture: capture,
            ponds: [
              _pond('one', 'Running pond'),
              if (states.$1)
                _pond('two', 'Preparing pond', running: false, preparation: 1),
              if (states.$2) _pond('three', 'Ready pond', running: false),
            ],
          );
          String tab(int index) => tester
              .widget<Text>(
                find.descendant(
                  of: find.byKey(ValueKey('pond-primary-tab-$index')),
                  matching: find.byType(Text),
                ),
              )
              .data!;
          expect(tab(0), startsWith('All\u00a0'));
          expect(tab(1), 'Running\u00a01');
          expect(tab(2), 'Starred\u00a00');
          for (var index = 0; index < 3; index++) {
            expect(
              tester
                  .getSize(find.byKey(ValueKey('pond-primary-tab-$index')))
                  .height,
              32,
            );
          }
          expect(tester.takeException(), isNull);
          if (Platform.environment['BLUETRACE_CAPTURE_UNIFIED_PONDS'] == '1') {
            await _loadCaptureFonts(tester);
            await tester.pumpAndSettle();
            await _capture(
              tester,
              capture,
              'defaults-preparation-${states.$1}-ready-${states.$2}-${width.toInt()}',
            );
          }
        },
      );
    }
  }

  testWidgets(
    'All to Preparation replaces only Starred and survives tabs refresh search and reopening',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      var source = [
        _pond('one', 'Running pond'),
        _pond('two', 'Preparing pond', running: false, preparation: 1),
        _pond('three', 'Ready pond', running: false),
      ];
      final organization = PondOrganizationRepository(demo: true);
      await _pumpPonds(
        tester,
        organization: organization,
        pondsLoader: () async => source,
      );
      expect(find.text('All\u00a03'), findsOneWidget);
      await _selectFilter(tester, 'preparation');
      expect(find.text('All\u00a03'), findsOneWidget);
      expect(find.text('Running\u00a01'), findsOneWidget);
      expect(find.text('Preparation\u00a01'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-two')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-one')), findsNothing);
      expect(find.byKey(const ValueKey('pond-card-three')), findsNothing);
      expect(
        tester
            .widget<Material>(find.byKey(const ValueKey('pond-primary-tab-2')))
            .color,
        AquaColors.brand,
      );
      await _selectFilter(tester, 'all');
      expect(find.text('Preparation\u00a01'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-three')), findsOneWidget);
      await _selectFilter(tester, 'running');
      expect(find.text('Preparation\u00a01'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-one')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
      await _selectFilter(tester, 'preparation');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(FarmerPondsScreen)),
      );
      source = [source.first, source.last];
      container.invalidate(pondsProvider);
      await tester.pumpAndSettle();
      expect(find.text('Preparation\u00a00'), findsOneWidget);
      expect(find.text('All\u00a02'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-three')), findsNothing);
      source = [
        source.first,
        _pond('two', 'Preparing pond', running: false, preparation: 1),
        source.last,
      ];
      container.invalidate(pondsProvider);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('pond-search')),
        'Preparing',
      );
      await tester.pumpAndSettle();
      expect(find.text('Preparation\u00a01'), findsOneWidget);
      expect(find.text('All\u00a01'), findsOneWidget);
      expect(find.text('Running\u00a00'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await _pumpPonds(tester, organization: organization, ponds: source);
      expect(find.text('Preparation\u00a01'), findsOneWidget);
      expect(find.text('All\u00a03'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-two')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-one')), findsNothing);
      expect(
        await PondListPreferences().loadPrimaryLayout(),
        'all,running,preparation',
      );
      expect(await PondListPreferences().loadTabSlot(), 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'All stays available through the filter and restores as an explicit selection',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final source = [
        _pond('one', 'Running pond'),
        _pond('two', 'Preparing pond', running: false, preparation: 1),
        _pond('three', 'Ready pond', running: false),
      ];
      await _pumpPonds(
        tester,
        organization: PondOrganizationRepository(demo: true),
        ponds: source,
      );
      await _selectFilter(tester, 'all');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pond-primary-tab-0')),
          matching: find.text('All\u00a03'),
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await _pumpPonds(
        tester,
        organization: PondOrganizationRepository(demo: true),
        ponds: source,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pond-primary-tab-0')),
          matching: find.text('All\u00a03'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pond-filter-reset')));
      await tester.tap(find.byKey(const ValueKey('pond-filter-apply')));
      await tester.pumpAndSettle();
      expect(find.text('All\u00a03'), findsOneWidget);
      expect(find.text('Running\u00a01'), findsOneWidget);
      expect(find.text('Starred\u00a00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'All and Running can be chosen from the sheet without replacing saved Ready',
    (tester) async {
      final organization = PondOrganizationRepository(demo: true);
      final source = [
        _pond('one', 'Running pond'),
        _pond('two', 'Ready pond', running: false),
      ];
      await _pumpPonds(tester, organization: organization, ponds: source);
      await _selectFilter(tester, 'ready');
      for (final fixed in ['all', 'running']) {
        await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
        await tester.pumpAndSettle();
        for (final view in [
          'all',
          'running',
          'starred',
          'preparation',
          'ready',
        ]) {
          expect(find.byKey(ValueKey('pond-filter-$view')), findsOneWidget);
        }
        await tester.tap(find.byKey(ValueKey('pond-filter-$fixed')));
        await tester.ensureVisible(
          find.byKey(const ValueKey('pond-filter-apply')),
        );
        await tester.tap(find.byKey(const ValueKey('pond-filter-apply')));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        await _pumpPonds(tester, organization: organization, ponds: source);
        expect(find.text('All\u00a02'), findsOneWidget);
        expect(find.text('Running\u00a01'), findsOneWidget);
        expect(find.text('Ready\u00a01'), findsOneWidget);
        final selected = fixed == 'all' ? 0 : 1;
        expect(
          tester
              .widget<Material>(
                find.byKey(ValueKey('pond-primary-tab-$selected')),
              )
              .color,
          AquaColors.brand,
        );
        expect(
          await PondListPreferences().loadPrimaryLayout(),
          'all,running,ready',
        );
        expect(await PondListPreferences().loadFilter(), fixed);
        expect(find.byKey(const ValueKey('pond-card-one')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('pond-card-two')),
          fixed == 'all' ? findsOneWidget : findsNothing,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  for (final saved in ['all', 'running', 'preparation', 'ready', 'starred']) {
    testWidgets('Legacy saved $saved maps to its fixed or third slot', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'aqualedger.your-ponds.filter.v1:demo': saved,
        'aqualedger.your-ponds.tab-slot.v1:demo': '1',
        'aqualedger.your-ponds.primary-layout.v1:demo':
            'running,preparation,ready',
      });
      await _pumpPonds(
        tester,
        organization: PondOrganizationRepository(demo: true),
        ponds: [
          _pond('one', 'Running pond'),
          _pond('two', 'Preparing pond', running: false, preparation: 1),
          _pond('three', 'Ready pond', running: false),
        ],
      );
      expect(find.text('All\u00a03'), findsOneWidget);
      expect(find.text('Running\u00a01'), findsOneWidget);
      final slot = saved == 'all'
          ? 0
          : saved == 'running'
          ? 1
          : 2;
      expect(
        tester
            .widget<Material>(find.byKey(ValueKey('pond-primary-tab-$slot')))
            .color,
        AquaColors.brand,
      );
      final third = saved == 'preparation'
          ? 'Preparation\u00a01'
          : saved == 'ready'
          ? 'Ready\u00a01'
          : 'Starred\u00a00';
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pond-primary-tab-2')),
          matching: find.text(third),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Starred restores only the third tab from every view and includes all states',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        SeedRepository.pondsKey: [
          for (final id in ['one', 'two', 'three']) jsonEncode({'id': id}),
        ],
      });
      final organization = PondOrganizationRepository(demo: true);
      for (final id in ['one', 'two', 'three']) {
        await organization.setStarred(pondId: id, starred: true);
      }
      await _pumpPonds(
        tester,
        organization: organization,
        ponds: [
          _pond('one', 'Running pond'),
          _pond('two', 'Preparing pond', running: false, preparation: 1),
          _pond('three', 'Ready pond', running: false),
        ],
      );
      for (final view in ['all', 'running', 'preparation', 'ready']) {
        await _selectFilter(tester, view);
        await _selectFilter(tester, 'starred');
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('pond-primary-tab-2')),
            matching: find.text('Starred\u00a03'),
          ),
          findsOneWidget,
        );
        for (final id in ['one', 'two', 'three']) {
          expect(find.byKey(ValueKey('pond-card-$id')), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await _pumpPonds(tester, organization: organization);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pond-primary-tab-2')),
          matching: find.text('Starred\u00a02'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('Filter cancellation discards drafts and Reset restores All', (
    tester,
  ) async {
    await _pumpPonds(
      tester,
      organization: PondOrganizationRepository(demo: true),
      ponds: [
        _pond('one', 'Running pond'),
        _pond('two', 'Preparing pond', running: false, preparation: 1),
      ],
    );
    await _selectFilter(tester, 'preparation');
    await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pond-filter-ready')));
    await tester.tap(find.byKey(const ValueKey('pond-filter-close')));
    await tester.pumpAndSettle();
    expect(find.text('Preparation\u00a01'), findsOneWidget);
    expect(await PondListPreferences().loadFilter(), 'preparation');
    await _selectFilter(tester, 'ready');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('pond-primary-tab-2')),
        matching: find.text('Ready\u00a00'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pond-filter-reset')));
    await tester.tap(find.byKey(const ValueKey('pond-filter-apply')));
    await tester.pumpAndSettle();
    expect(find.text('Ready\u00a00'), findsOneWidget);
    expect(find.text('All\u00a02'), findsOneWidget);
    expect(find.text('Running\u00a01'), findsOneWidget);
    expect(await PondListPreferences().loadFilter(), 'all');
    expect(
      await PondListPreferences().loadPrimaryLayout(),
      'all,running,ready',
    );
    expect(await PondListPreferences().loadSort(), 'doc');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Specific block stays in selected tab and stale or empty blocks disappear',
    (tester) async {
      final organization = _ReloadableOrganization()
        ..current = const PondOrganization(
          blocks: [
            PondBlock(id: 'east', name: 'East Block', pondIds: {'one'}),
            PondBlock(id: 'empty', name: 'Empty Block'),
            PondBlock(
              id: 'gone',
              name: 'Gone Block',
              pondIds: {'deleted-pond'},
            ),
          ],
        );
      await _pumpPonds(tester, organization: organization);
      await _selectFilter(tester, 'running');
      await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pond-filter-blocks')));
      await tester.pumpAndSettle();
      final selector = find.byType(DropdownButtonFormField<String>);
      await tester.tap(selector);
      await tester.pumpAndSettle();
      expect(find.text('Empty Block'), findsNothing);
      expect(find.text('Gone Block'), findsNothing);
      await tester.tap(find.text('East Block').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pond-filter-apply')));
      await tester.pumpAndSettle();
      expect(find.text('East Block\u00a01'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-one')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
      expect(await PondListPreferences().loadBlock(), 'east');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await _pumpPonds(tester, organization: organization);
      expect(find.text('East Block\u00a01'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
      organization.current = const PondOrganization.empty();
      ProviderScope.containerOf(
        tester.element(find.byType(FarmerPondsScreen)),
      ).invalidate(pondOrganizationProvider);
      await tester.pumpAndSettle();
      expect(find.text('Blocks\u00a00'), findsOneWidget);
      expect(find.text('No blocks yet'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pond-filter-blocks')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Capture native approved tabs, unified filter and secondary views',
    (tester) async {
      await _loadCaptureFonts(tester);
      for (final width in [390.0, 320.0]) {
        SharedPreferences.setMockInitialValues({
          SeedRepository.pondsKey: [
            for (final id in ['one', 'two', 'three']) jsonEncode({'id': id}),
          ],
        });
        final organization = PondOrganizationRepository(demo: true);
        await organization.createBlock(
          name: 'East Block',
          pondIds: {'one', 'two'},
        );
        await organization.setStarred(pondId: 'one', starred: true);
        await organization.setStarred(pondId: 'two', starred: true);
        final key = GlobalKey();
        await _pumpPonds(
          tester,
          organization: organization,
          capture: key,
          width: width,
          height: 900,
          ponds: [
            _pond('one', 'Pond A1'),
            _pond('two', 'Pond A2', running: false, preparation: 1),
            _pond('three', 'Pond A3', running: false),
          ],
        );
        await _capture(tester, key, 'all-${width.toInt()}');
        await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
        await tester.pumpAndSettle();
        await _capture(tester, key, 'filter-${width.toInt()}');
        await tester.tap(find.byKey(const ValueKey('pond-filter-close')));
        await tester.pumpAndSettle();
        await _selectFilter(tester, 'preparation');
        await _capture(tester, key, 'preparation-${width.toInt()}');
        await _selectFilter(tester, 'starred');
        await _capture(tester, key, 'preparation-to-starred-${width.toInt()}');
        await _selectFilter(tester, 'ready');
        await _capture(tester, key, 'ready-${width.toInt()}');
        await _selectFilter(tester, 'blocks');
        await _capture(tester, key, 'blocks-${width.toInt()}');
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
    skip: Platform.environment['BLUETRACE_CAPTURE_UNIFIED_PONDS'] != '1',
  );

  testWidgets(
    'Preparation filter excludes Ready; neutral Start Cycle and warm Open Pond route correctly',
    (tester) async {
      final router = await _pumpPonds(
        tester,
        organization: PondOrganizationRepository(demo: true),
        ponds: [
          _pond('one', 'Running pond'),
          _pond('two', 'Preparation pond', running: false, preparation: 1),
          _pond('three', 'Ready pond', running: false),
        ],
      );
      await _selectFilter(tester, 'running');
      final runningOpen = tester.widget<FilledButton>(
        find.byKey(const ValueKey('pond-open-running-one')),
      );
      expect(runningOpen.style!.backgroundColor!.resolve({}), AquaColors.brand);
      expect(runningOpen.style!.foregroundColor!.resolve({}), Colors.white);
      await _selectFilter(tester, 'preparation');
      expect(find.byKey(const ValueKey('pond-card-two')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-three')), findsNothing);
      expect(find.text('Pond Preparation'), findsOneWidget);
      final open = find.byKey(const ValueKey('pond-open-preparation-two'));
      final start = find.byKey(const ValueKey('pond-start-cycle-two'));
      expect(tester.getTopLeft(start).dx, lessThan(tester.getTopLeft(open).dx));
      final openButton = tester.widget<FilledButton>(open);
      expect(
        openButton.style!.backgroundColor!.resolve({}),
        const Color(0xFFFFF0C2),
      );
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.text('Pond destination two'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      await _selectFilter(tester, 'ready');
      expect(find.byKey(const ValueKey('pond-card-three')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
      final readyOpen = tester.widget<FilledButton>(
        find.byKey(const ValueKey('pond-open-preparation-three')),
      );
      expect(
        readyOpen.style!.backgroundColor!.resolve({}),
        const Color(0xFFFFF0C2),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'capture actual Running Preparation and Ready ponds',
    (tester) async {
      await _loadCaptureFonts(tester);
      for (final width in [390.0, 320.0]) {
        final key = GlobalKey();
        await _pumpPonds(
          tester,
          organization: PondOrganizationRepository(demo: true),
          width: width,
          height: 1100,
          capture: key,
          ponds: [
            _pond('one', 'Pond A1', running: true),
            _pond('two', 'Pond A2', running: false, preparation: 1),
            _pond('three', 'Pond A3', running: false),
          ],
        );
        expect(find.text('Pond Preparation'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('pond-open-preparation-two')),
          findsOneWidget,
        );
        await _capture(tester, key, 'three-pond-states-${width.toInt()}');
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
    skip: Platform.environment['BLUETRACE_CAPTURE_PREPARATION'] != '1',
  );

  List<String> pondOrder(WidgetTester tester) => tester
      .widgetList(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey &&
              (w.key as ValueKey).value.toString().startsWith('pond-card-'),
        ),
      )
      .map((w) => (w.key as ValueKey).value.toString())
      .toList();
  Future<void> selectSort(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pond-list-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('pond-sort-$name')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pond-filter-apply')));
    await tester.pumpAndSettle();
  }

  Future<void> expectSort(
    WidgetTester tester,
    PondListSort value, {
    bool? enabled,
  }) async {
    await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButtonFormField<PondListSort>>(
            find.byType(DropdownButtonFormField<PondListSort>),
          )
          .initialValue,
      value,
    );
    if (enabled != null) {
      final dropdown = tester.widget<DropdownButtonFormField<PondListSort>>(
        find.byType(DropdownButtonFormField<PondListSort>),
      );
      expect(dropdown.onChanged != null, enabled);
    }
    await tester.tap(find.byKey(const ValueKey('pond-filter-close')));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'All always sorts Running by DOC and A-Z then Preparation then Ready despite saved Name',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'aqualedger.your-ponds.sort.v1:demo': 'pondName',
      });
      final capture = GlobalKey();
      await _pumpPonds(
        tester,
        organization: PondOrganizationRepository(demo: true),
        height: 2200,
        capture: capture,
        ponds: [
          _pond('ready', 'Pond 0', running: false),
          _pond('low', 'Pond 1', doc: 0),
          _pond('prep', 'Pond 99', running: false, preparation: 1),
          _pond('tie-ten', 'Pond 10', doc: 50),
          _pond('high', 'Pond 5', doc: 80),
          _pond('tie-two', 'Pond 2', doc: 50),
        ],
      );
      expect(pondOrder(tester), [
        'pond-card-high',
        'pond-card-tie-ten',
        'pond-card-tie-two',
        'pond-card-low',
        'pond-card-prep',
        'pond-card-ready',
      ]);
      await expectSort(tester, PondListSort.doc, enabled: false);
      expect(await PondListPreferences().loadSort(), 'pondName');
      if (Platform.environment['BLUETRACE_CAPTURE_ALL_FIXED_SORT'] == '1') {
        await _loadCaptureFonts(tester);
        await tester.pumpAndSettle();
        await _capture(tester, capture, 'all-fixed-order-saved-name');
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Running name sort survives All fixed ordering reopening and refresh',
    (tester) async {
      final source = [
        _pond('ten', 'Pond 10', doc: 80, farm: 'second-farm'),
        _pond('one', 'Pond 1', running: false),
        _pond('two', 'pond 2', doc: 30),
      ];
      final organization = PondOrganizationRepository(demo: true);
      await _pumpPonds(tester, organization: organization, ponds: source);
      await expectSort(tester, PondListSort.doc, enabled: false);
      expect(pondOrder(tester), [
        'pond-card-ten',
        'pond-card-two',
        'pond-card-one',
      ]);
      await _selectFilter(tester, 'running');
      await selectSort(tester, 'pondName');
      await expectSort(tester, PondListSort.pondName, enabled: true);
      expect(pondOrder(tester), ['pond-card-two', 'pond-card-ten']);
      await _selectFilter(tester, 'all');
      await expectSort(tester, PondListSort.doc, enabled: false);
      expect(pondOrder(tester), [
        'pond-card-ten',
        'pond-card-two',
        'pond-card-one',
      ]);
      expect(await PondListPreferences().loadSort(), 'pondName');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await _pumpPonds(
        tester,
        organization: organization,
        ponds: source.reversed.toList(),
      );
      await expectSort(tester, PondListSort.doc, enabled: false);
      expect(pondOrder(tester), [
        'pond-card-ten',
        'pond-card-two',
        'pond-card-one',
      ]);
      await _selectFilter(tester, 'running');
      await expectSort(tester, PondListSort.pondName, enabled: true);
      expect(pondOrder(tester), ['pond-card-two', 'pond-card-ten']);
      await selectSort(tester, 'doc');
      await expectSort(tester, PondListSort.doc, enabled: true);
      expect(pondOrder(tester), ['pond-card-ten', 'pond-card-two']);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await _pumpPonds(tester, organization: organization, ponds: source);
      await expectSort(tester, PondListSort.doc, enabled: true);
      expect(pondOrder(tester), ['pond-card-ten', 'pond-card-two']);
      expect(source.first.id, 'ten');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Filter draft switches All fixed DOC and Running saved Name without changing preferences',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'aqualedger.your-ponds.sort.v1:demo': 'pondName',
      });
      await _pumpPonds(
        tester,
        organization: PondOrganizationRepository(demo: true),
      );
      await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
      await tester.pumpAndSettle();
      DropdownButtonFormField<PondListSort> dropdown() =>
          tester.widget<DropdownButtonFormField<PondListSort>>(
            find.byType(DropdownButtonFormField<PondListSort>),
          );
      expect(dropdown().initialValue, PondListSort.doc);
      expect(dropdown().onChanged, isNull);
      await tester.tap(find.byKey(const ValueKey('pond-filter-running')));
      await tester.pumpAndSettle();
      expect(dropdown().initialValue, PondListSort.pondName);
      expect(dropdown().onChanged, isNotNull);
      await tester.tap(find.byKey(const ValueKey('pond-filter-all')));
      await tester.pumpAndSettle();
      expect(dropdown().initialValue, PondListSort.doc);
      expect(dropdown().onChanged, isNull);
      await tester.tap(find.byKey(const ValueKey('pond-filter-close')));
      await tester.pumpAndSettle();
      expect(await PondListPreferences().loadSort(), 'pondName');
      expect(find.text('All\u00a02'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [(390.0, 1.0), (320.0, 1.5), (320.0, 2.0)]) {
    testWidgets('Unified filter stays compact on the right and fits at $size', (
      tester,
    ) async {
      await _pumpPonds(
        tester,
        organization: PondOrganizationRepository(demo: true),
        width: size.$1,
        scale: size.$2,
        ponds: size.$2 == 2 ? <PondSummary>[] : null,
      );
      final filter = find.byKey(const ValueKey('pond-list-filter'));
      expect(tester.getSize(filter), const Size(28, 28));
      expect(tester.getTopRight(filter).dx, closeTo(size.$1 - 16, 1));
      await expectSort(tester, PondListSort.doc, enabled: false);
      await _selectFilter(tester, 'running');
      await selectSort(tester, 'pondName');
      await expectSort(tester, PondListSort.pondName);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'capture actual saved pond sorting',
    (tester) async {
      await _loadCaptureFonts(tester);
      for (final size in [(390.0, 1.0), (320.0, 1.5)]) {
        SharedPreferences.setMockInitialValues({});
        final key = GlobalKey();
        await _pumpPonds(
          tester,
          organization: PondOrganizationRepository(demo: true),
          capture: key,
          height: 900,
          width: size.$1,
          scale: size.$2,
          ponds: [
            _pond('two', 'Pond 2', doc: 30),
            _pond('ten', 'Pond 10', doc: 80),
            _pond('one', 'Pond 1', doc: 55),
          ],
        );
        await _capture(tester, key, 'sort-initial-${size.$1.toInt()}');
        await selectSort(tester, 'doc');
        await _capture(tester, key, 'sort-doc-${size.$1.toInt()}');
        await tester.tap(find.byKey(const ValueKey('pond-list-sort')));
        await tester.pumpAndSettle();
        await _capture(tester, key, 'sort-options-${size.$1.toInt()}');
        await tester.tap(find.byKey(const ValueKey('pond-sort-pondName')).last);
        await tester.pumpAndSettle();
        await _capture(tester, key, 'sort-name-${size.$1.toInt()}');
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
    skip: Platform.environment['BLUETRACE_CAPTURE_SORT_EMPTY'] != '1',
  );

  testWidgets(
    'all six selected filters survive closing and reopening the app',
    (tester) async {
      final organization = PondOrganizationRepository(demo: true);
      final block = await organization.createBlock(
        name: 'Block A',
        pondIds: {'one'},
      );
      await organization.setStarred(pondId: 'one', starred: true);
      final ponds = [
        _pond('one', 'North pond'),
        _pond('two', 'South pond', running: false),
      ];
      await _pumpPonds(tester, organization: organization, ponds: ponds);
      for (final value in {
        'all': '2 ponds',
        'blocks': '2 groups',
        'running': '1 pond',
        'preparation': '0 ponds',
        'ready': '1 pond',
        'starred': '1 pond',
      }.entries) {
        await _selectFilter(tester, value.key);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        final router = await _pumpPonds(
          tester,
          organization: PondOrganizationRepository(demo: true),
          ponds: ponds,
        );
        expect(
          tester
              .widget<Semantics>(
                find.byKey(const ValueKey('pond-result-count')),
              )
              .properties
              .value,
          value.value,
        );
        if (value.key == 'blocks') {
          expect(
            find.byKey(ValueKey('pond-block-${block.id}')),
            findsOneWidget,
          );
        } else if (value.key == 'ready') {
          expect(find.byKey(const ValueKey('pond-card-two')), findsOneWidget);
          expect(find.byKey(const ValueKey('pond-card-one')), findsNothing);
        } else if (value.key == 'running') {
          expect(find.byKey(const ValueKey('pond-card-one')), findsOneWidget);
          expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
          router.push('/farmer/blocks/${block.id}');
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(const ValueKey('block-filter-ready')),
          );
          await tester.tap(find.byKey(const ValueKey('block-filter-ready')));
          await tester.pumpAndSettle();
          router.pop();
          await tester.pumpAndSettle();
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
          await _pumpPonds(tester, organization: organization, ponds: ponds);
          expect(find.byKey(const ValueKey('pond-card-one')), findsOneWidget);
          expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
        }
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('creating a block confirms success and keeps the chosen filter', (
    tester,
  ) async {
    final organization = PondOrganizationRepository(demo: true);
    await _pumpPonds(
      tester,
      organization: organization,
      width: 360,
      height: 780,
      scale: 1.3,
    );
    await _selectFilter(tester, 'running');
    await tester.tap(find.byKey(const ValueKey('your-ponds-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create Block'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('create-block-name')),
      'New block',
    );
    await tester.tap(find.byKey(const ValueKey('block-pond-one')));
    await tester.tap(find.byKey(const ValueKey('create-block-save')));
    await tester.pumpAndSettle();
    expect((await organization.load()).blocks.single.name, 'New block');
    await _dismissSuccess(tester, 'Block created');
    final filter = find.byKey(const ValueKey('pond-primary-tab-1'));
    expect(
      find.descendant(of: filter, matching: find.text('Running\u00a02')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await _pumpPonds(tester, organization: organization);
    expect(
      find.descendant(of: filter, matching: find.text('Running\u00a02')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('block-success-dialog')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('one compact result count follows search and status filters', (
    tester,
  ) async {
    await _pumpPonds(
      tester,
      organization: PondOrganizationRepository(demo: true),
      ponds: [
        _pond('one', 'North running'),
        _pond('two', 'North ready', running: false),
        _pond('three', 'South ready', running: false),
      ],
    );
    String count() => tester
        .widget<Semantics>(find.byKey(const ValueKey('pond-result-count')))
        .properties
        .value!;
    expect(count(), '3 ponds');
    expect(find.textContaining(RegExp(r'^\d+ ponds?$')), findsNothing);
    final filter = find.byKey(const ValueKey('pond-list-filter'));
    expect(
      find.descendant(of: filter, matching: find.byType(InputDecorator)),
      findsNothing,
    );
    expect(tester.getSize(filter).width, lessThan(200));
    expect(find.byIcon(Icons.filter_list_rounded), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('pond-search')), 'North');
    await tester.pumpAndSettle();
    expect(count(), '2 ponds');
    await _selectFilter(tester, 'running');
    expect(count(), '1 pond');
    expect(find.byKey(const ValueKey('pond-card-one')), findsOneWidget);
    expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
    await _selectFilter(tester, 'ready');
    expect(count(), '1 pond');
    expect(find.byKey(const ValueKey('pond-card-two')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('pond-search')),
      'no matching pond',
    );
    await tester.pumpAndSettle();
    expect(count(), '0 ponds');
    await tester.enterText(find.byKey(const ValueKey('pond-search')), '');
    await tester.pumpAndSettle();
    expect(count(), '2 ponds');
    await _selectFilter(tester, 'all');
    expect(count(), '3 ponds');
    expect(find.textContaining(RegExp(r'^\d+ ponds?$')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Blocks counts matching groups by block name or pond name', (
    tester,
  ) async {
    final organization = PondOrganizationRepository(demo: true);
    await organization.createBlock(name: 'Block A', pondIds: {'one'});
    await organization.createBlock(name: 'Block B', pondIds: {'two'});
    await _pumpPonds(tester, organization: organization);
    await _selectFilter(tester, 'blocks');
    String count() => tester
        .widget<Semantics>(find.byKey(const ValueKey('pond-result-count')))
        .properties
        .value!;
    expect(count(), '2 groups');
    await tester.enterText(find.byKey(const ValueKey('pond-search')), 'North');
    await tester.pumpAndSettle();
    expect(count(), '1 group');
    expect(find.text('Block A'), findsOneWidget);
    expect(find.text('Block B'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('pond-search')),
      'Block B',
    );
    await tester.pumpAndSettle();
    expect(count(), '1 group');
    expect(find.widgetWithText(ListTile, 'Block B'), findsOneWidget);
    expect(find.byType(ExpansionTile), findsNothing);
    expect(find.text('Block A'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('pond-search')),
      'no matching block',
    );
    await tester.pumpAndSettle();
    expect(count(), '0 groups');
    await tester.enterText(find.byKey(const ValueKey('pond-search')), '');
    await tester.pumpAndSettle();
    expect(count(), '2 groups');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'block page scopes tabs and search and restores the Blocks list',
    (tester) async {
      final organization = PondOrganizationRepository(demo: true);
      final block = await organization.createBlock(
        name: 'Block A',
        pondIds: {'one', 'two'},
      );
      final sharing = _SharingRepository();
      await _pumpPonds(
        tester,
        organization: organization,
        sharing: sharing,
        ponds: [
          _pond('one', 'North pond'),
          _pond('two', 'South pond', running: false),
          _pond('outside', 'Outside pond'),
        ],
      );
      await _selectFilter(tester, 'blocks');
      await tester.enterText(
        find.byKey(const ValueKey('pond-search')),
        'North',
      );
      await tester.pumpAndSettle();
      expect(find.byType(ExpansionTile), findsNothing);
      expect(find.byKey(const ValueKey('pond-card-one')), findsNothing);
      await tester.tap(find.byKey(ValueKey('pond-block-${block.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pond-block-screen')), findsOneWidget);
      expect(find.text('Block A'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-list-filter')), findsNothing);
      expect(find.text('Home'), findsNothing);
      String count() => tester
          .widget<Text>(find.byKey(const ValueKey('block-pond-result-count')))
          .data!;
      expect(count(), '2 ponds');
      expect(find.textContaining(RegExp(r'^\d+ ponds?$')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-outside')), findsNothing);
      await tester.ensureVisible(
        find.byKey(const ValueKey('block-filter-running')),
      );
      await tester.tap(find.byKey(const ValueKey('block-filter-running')));
      await tester.pumpAndSettle();
      expect(count(), '1 pond');
      expect(find.byKey(const ValueKey('pond-card-one')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
      await tester.ensureVisible(
        find.byKey(const ValueKey('block-filter-ready')),
      );
      await tester.tap(find.byKey(const ValueKey('block-filter-ready')));
      await tester.pumpAndSettle();
      expect(count(), '1 pond');
      expect(find.byKey(const ValueKey('pond-card-two')), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('block-pond-search')),
        'North',
      );
      await tester.pumpAndSettle();
      expect(count(), '0 ponds');
      expect(find.text('No matching ponds'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('block-filter-all')),
      );
      await tester.tap(find.byKey(const ValueKey('block-filter-all')));
      await tester.pumpAndSettle();
      expect(count(), '1 pond');
      await tester.enterText(
        find.byKey(const ValueKey('block-pond-search')),
        'A1B2C3',
      );
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pumpAndSettle();
      expect(count(), '0 ponds');
      expect(sharing.searches, 0);
      expect(find.text('Public pond'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('pond-block-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pond-block-screen')), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('pond-search')))
            .controller!
            .text,
        'North',
      );
      expect(find.byKey(ValueKey('pond-block-${block.id}')), findsOneWidget);
      expect(
        tester
            .widget<Semantics>(find.byKey(const ValueKey('pond-result-count')))
            .properties
            .value,
        '1 group',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'block pond actions and stars preserve the block page on return',
    (tester) async {
      final organization = PondOrganizationRepository(demo: true);
      final block = await organization.createBlock(
        name: 'Block A',
        pondIds: {'one', 'two'},
      );
      final router = await _pumpPonds(
        tester,
        organization: organization,
        ponds: [
          _pond('one', 'North pond'),
          _pond('two', 'South pond', running: false),
        ],
      );
      await _selectFilter(tester, 'blocks');
      await tester.tap(find.byKey(ValueKey('pond-block-${block.id}')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('block-filter-running')),
      );
      await tester.tap(find.byKey(const ValueKey('block-filter-running')));
      await tester.enterText(
        find.byKey(const ValueKey('block-pond-search')),
        'North',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pond-star-one')));
      await tester.pumpAndSettle();
      expect((await organization.load()).starredPondIds, {'one'});
      expect(
        tester
            .widget<IconButton>(find.byKey(const ValueKey('pond-star-one')))
            .tooltip,
        'Unstar pond',
      );
      for (final action in {
        '+ Add feed': 'Feed destination one',
        'Open Pond': 'Pond destination one',
        'Cycle History': 'History destination one',
      }.entries) {
        await tester.tap(find.text(action.key));
        await tester.pumpAndSettle();
        expect(find.text(action.value), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('pond-block-screen')), findsOneWidget);
        expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 1);
        expect(
          tester
              .widget<TextField>(
                find.byKey(const ValueKey('block-pond-search')),
              )
              .controller!
              .text,
          'North',
        );
      }
      await tester.enterText(
        find.byKey(const ValueKey('block-pond-search')),
        '',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('block-filter-ready')),
      );
      await tester.tap(find.byKey(const ValueKey('block-filter-ready')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start Cycle'));
      await tester.pumpAndSettle();
      expect(find.text('Start destination two'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 3);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _selectFilter(tester, 'starred');
      expect(find.byKey(const ValueKey('pond-card-one')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'block refresh handles DOC zero, closed crops, errors and removal',
    (tester) async {
      final organization = _ReloadableOrganization();
      final block = await organization.createBlock(
        name: 'Block A',
        pondIds: {'one', 'two'},
      );
      var failPonds = false;
      await _pumpPonds(
        tester,
        organization: organization,
        pondsLoader: () async {
          if (failPonds) throw StateError('offline');
          return [
            _pond('one', 'Newly stocked', doc: 0),
            _pond('two', 'Closed pond', closed: true),
          ];
        },
        initialLocation: '/farmer/blocks/${block.id}',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('block-filter-running')),
      );
      await tester.tap(find.byKey(const ValueKey('block-filter-running')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pond-card-one')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
      await tester.ensureVisible(
        find.byKey(const ValueKey('block-filter-ready')),
      );
      await tester.tap(find.byKey(const ValueKey('block-filter-ready')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pond-card-two')), findsOneWidget);
      expect(find.text('Start Cycle'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TabBar)),
      );
      for (final organizationFailure in [true, false]) {
        organization.fail = organizationFailure;
        failPonds = !organizationFailure;
        container.invalidate(
          organizationFailure ? pondOrganizationProvider : pondsProvider,
        );
        await tester.pumpAndSettle();
        expect(find.text('Could not load this block'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('block-pond-result-count')),
          findsNothing,
        );
        organization.fail = false;
        failPonds = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('pond-card-two')), findsOneWidget);
      }
      organization.current = PondOrganization(
        blocks: [
          PondBlock(id: block.id, name: 'Renamed block', pondIds: {'one'}),
        ],
      );
      final refresh = tester
          .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
          .show();
      await tester.pumpAndSettle();
      await refresh;
      expect(find.text('Renamed block'), findsOneWidget);
      expect(find.text('No ready ponds'), findsOneWidget);
      expect(find.text('0 ponds'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('block-filter-all')),
      );
      await tester.tap(find.byKey(const ValueKey('block-filter-all')));
      await tester.pumpAndSettle();
      expect(find.text('1 pond'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
      organization.current = const PondOrganization.empty();
      container.invalidate(pondOrganizationProvider);
      await tester.pumpAndSettle();
      expect(find.text('Block unavailable'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-one')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty block supports every tab and Back after a direct open', (
    tester,
  ) async {
    final organization = PondOrganizationRepository(demo: true);
    final block = await organization.createBlock(
      name: 'Empty block',
      pondIds: {},
    );
    await _pumpPonds(
      tester,
      organization: organization,
      initialLocation: '/farmer/blocks/${block.id}',
    );
    for (final tab in ['all', 'running', 'ready']) {
      await tester.ensureVisible(find.byKey(ValueKey('block-filter-$tab')));
      await tester.tap(find.byKey(ValueKey('block-filter-$tab')));
      await tester.pumpAndSettle();
      expect(find.text('0 ponds'), findsOneWidget);
      expect(find.text('No ponds in this block yet'), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('pond-block-back')));
    await tester.pumpAndSettle();
    expect(find.text('Your Ponds'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'large block remains searchable on a small screen with keyboard',
    (tester) async {
      final ponds = [
        for (var i = 1; i <= 50; i++) _pond('$i', 'Pond $i', running: i.isOdd),
      ];
      await (await SharedPreferences.getInstance()).setStringList(
        SeedRepository.pondsKey,
        [
          for (final pond in ponds) jsonEncode({'id': pond.id}),
        ],
      );
      final organization = PondOrganizationRepository(demo: true);
      final block = await organization.createBlock(
        name: 'A long block name for the north side of our farm',
        pondIds: {for (final pond in ponds) pond.id},
      );
      final router = await _pumpPonds(
        tester,
        organization: organization,
        ponds: ponds,
        width: 360,
        height: 780,
        scale: 1.3,
        initialLocation: '/farmer/blocks/${block.id}',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('block-filter-ready')),
      );
      await tester.tap(find.byKey(const ValueKey('block-filter-ready')));
      await tester.pumpAndSettle();
      expect(find.text('25 ponds'), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.enterText(
        find.byKey(const ValueKey('block-pond-search')),
        'Pond 50',
      );
      await tester.pumpAndSettle();
      expect(find.text('1 pond'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-50')), findsOneWidget);
      await tester.ensureVisible(find.text('Start Cycle'));
      await tester.tap(find.text('Start Cycle'));
      await tester.pumpAndSettle();
      expect(find.text('Start destination 50'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('1 pond'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Starred count matches searched own and accessible public ponds',
    (tester) async {
      final sharing = _SharingRepository();
      final organization = PondOrganizationRepository(
        demo: true,
        sharingRepository: sharing,
      );
      await organization.setStarred(pondId: 'one', starred: true);
      await organization.setStarred(sharedCode: 'a1b2c3', starred: true);
      await _pumpPonds(tester, organization: organization, sharing: sharing);
      await _selectFilter(tester, 'starred');
      String count() => tester
          .widget<Semantics>(find.byKey(const ValueKey('pond-result-count')))
          .properties
          .value!;
      expect(count(), '2 ponds');
      expect(find.text('2 ponds'), findsNothing);
      for (final query in ['North', 'Public', 'A1B2C3']) {
        await tester.enterText(
          find.byKey(const ValueKey('pond-search')),
          query,
        );
        await tester.pumpAndSettle();
        expect(count(), '1 pond');
      }
      await tester.enterText(
        find.byKey(const ValueKey('pond-search')),
        'no matching pond',
      );
      await tester.pumpAndSettle();
      expect(count(), '0 ponds');
      await tester.enterText(find.byKey(const ValueKey('pond-search')), '');
      await tester.pumpAndSettle();
      sharing.shared = null;
      ProviderScope.containerOf(
        tester.element(find.byType(FarmerPondsScreen)),
      ).invalidate(starredSharedPondProvider('a1b2c3'));
      await tester.pumpAndSettle();
      expect(count(), '1 pond');
      expect(find.text('Public pond'), findsNothing);
      expect(
        find.byKey(const ValueKey('starred-shared-unavailable-a1b2c3')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'block tabs swipe both ways and preserve search and matching counts',
    (tester) async {
      final organization = PondOrganizationRepository(demo: true);
      final block = await organization.createBlock(
        name: 'Block A',
        pondIds: {'one', 'two'},
      );
      await _pumpPonds(
        tester,
        organization: organization,
        ponds: [
          _pond('one', 'North pond'),
          _pond('two', 'South pond', running: false),
          _pond('outside', 'Outside pond'),
        ],
        initialLocation: '/farmer/blocks/${block.id}',
      );
      final tabs = find.byKey(const ValueKey('block-pond-tabs'));
      int index() =>
          tester.widget<TabBar>(find.byType(TabBar)).controller!.index;
      Future<void> swipe(double x) async {
        await tester.drag(tabs, Offset(x, 0));
        await tester.pumpAndSettle();
      }

      expect(index(), 0);
      expect(find.text('2 ponds'), findsOneWidget);
      await swipe(-300);
      expect(index(), 1);
      expect(find.text('1 pond'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-one')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
      await swipe(-300);
      expect(index(), 2);
      expect(find.text('0 ponds'), findsOneWidget);
      await swipe(-300);
      expect(index(), 3);
      expect(find.byKey(const ValueKey('pond-card-two')), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('block-pond-search')),
        'North',
      );
      await tester.pumpAndSettle();
      expect(find.text('0 ponds'), findsOneWidget);
      await swipe(300);
      expect(index(), 2);
      expect(find.text('0 ponds'), findsOneWidget);
      await swipe(300);
      expect(index(), 1);
      expect(find.text('1 pond'), findsOneWidget);
      await swipe(300);
      expect(index(), 0);
      expect(find.text('1 pond'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-outside')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Edit Block searches blocks and saves name and membership in place',
    (tester) async {
      await (await SharedPreferences.getInstance()).setStringList(
        SeedRepository.pondsKey,
        [
          for (final id in ['one', 'two', 'three']) jsonEncode({'id': id}),
        ],
      );
      final organization = PondOrganizationRepository(demo: true);
      final a = await organization.createBlock(
        name: 'Block A',
        pondIds: {'one'},
      );
      final b = await organization.createBlock(
        name: 'Block B',
        pondIds: {'two'},
      );
      await _pumpPonds(
        tester,
        organization: organization,
        ponds: [..._ponds, _pond('three', 'East pond')],
      );
      await _selectFilter(tester, 'blocks');
      await tester.tap(find.byKey(const ValueKey('your-ponds-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit Block'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('edit-blocks-screen')), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('edit-block-search')),
        'a',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('edit-block-${a.id}')), findsOneWidget);
      expect(find.byKey(ValueKey('edit-block-${b.id}')), findsNothing);
      await tester.tap(find.byKey(ValueKey('edit-block-${a.id}')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('block-pond-one')),
            )
            .value,
        isTrue,
      );
      expect(
        tester
            .widget<ListTile>(find.byKey(const ValueKey('block-pond-two')))
            .enabled,
        isFalse,
      );
      await tester.enterText(
        find.byKey(const ValueKey('create-block-name')),
        'Block B',
      );
      await tester.tap(find.byKey(const ValueKey('create-block-save')));
      await tester.pumpAndSettle();
      expect(
        find.text('A block with this name already exists.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('block-success-dialog')), findsNothing);
      expect((await organization.load()).blocks.first.name, 'Block A');
      await tester.enterText(
        find.byKey(const ValueKey('create-block-name')),
        '  Renamed   block  ',
      );
      await tester.tap(find.byKey(const ValueKey('block-pond-one')));
      await tester.tap(find.byKey(const ValueKey('block-pond-three')));
      await tester.tap(find.byKey(const ValueKey('create-block-save')));
      await tester.pumpAndSettle();
      expect(find.byType(CreatePondBlockScreen), findsNothing);
      await _dismissSuccess(tester, 'Block updated');
      expect(find.text('Renamed block'), findsOneWidget);
      final reloaded = await PondOrganizationRepository(demo: true).load();
      expect(reloaded.blocks.first.id, a.id);
      expect(reloaded.blocks.first.pondIds, {'three'});
      expect(reloaded.blocks.last.pondIds, {'two'});
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('pond-block-${a.id}')));
      await tester.pumpAndSettle();
      expect(find.text('Renamed block'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-three')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-one')), findsNothing);
      expect(find.text('1 pond'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Edit Block handles empty search, cancellation and load retry', (
    tester,
  ) async {
    final organization = _ReloadableOrganization();
    final a = await organization.createBlock(name: 'Block A', pondIds: {'one'});
    await _pumpPonds(
      tester,
      organization: organization,
      initialLocation: '/farmer/edit-blocks',
    );
    await tester.enterText(
      find.byKey(const ValueKey('edit-block-search')),
      'missing',
    );
    await tester.pumpAndSettle();
    expect(find.text('No matching blocks'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('edit-block-search')), '');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('edit-block-${a.id}')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('create-block-name')),
      'Unsaved',
    );
    await tester.tap(find.byKey(const ValueKey('block-pond-one')));
    await tester.tap(find.byKey(const ValueKey('create-block-back')));
    await tester.pumpAndSettle();
    expect((await organization.load()).blocks.single.name, 'Block A');
    expect((await organization.load()).blocks.single.pondIds, {'one'});
    expect(find.byKey(const ValueKey('block-success-dialog')), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(EditPondBlocksScreen)),
    );
    organization.fail = true;
    container.invalidate(pondOrganizationProvider);
    await tester.pumpAndSettle();
    expect(find.text('Could not load blocks'), findsOneWidget);
    organization.fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Block A'), findsOneWidget);
    organization.current = const PondOrganization.empty();
    container.invalidate(pondOrganizationProvider);
    await tester.pumpAndSettle();
    expect(find.text('No blocks yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Your Ponds menu offers four matching text-only actions', (
    tester,
  ) async {
    await _pumpPonds(
      tester,
      organization: PondOrganizationRepository(demo: true),
    );
    await tester.tap(find.byKey(const ValueKey('your-ponds-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Create Pond'), findsOneWidget);
    expect(find.text('Create Block'), findsOneWidget);
    expect(find.text('Edit Block'), findsOneWidget);
    for (final label in [
      'Create Pond',
      'Create Block',
      'Edit Block',
      'Pond Activity',
    ]) {
      final item = find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
      );
      expect(item, findsOneWidget);
      expect(
        find.descendant(of: item, matching: find.byType(Icon)),
        findsNothing,
      );
    }
    await tester.tap(find.text('Create Pond'));
    await tester.pumpAndSettle();
    expect(find.text('Add pond destination'), findsOneWidget);
  });

  testWidgets('Primary tabs remain available and empty Blocks is omitted', (
    tester,
  ) async {
    await _pumpPonds(
      tester,
      organization: PondOrganizationRepository(demo: true),
      ponds: [],
    );
    for (var i = 0; i < 3; i++) {
      expect(find.byKey(ValueKey('pond-primary-tab-$i')), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
    await tester.pumpAndSettle();
    for (final view in ['all', 'running', 'starred', 'preparation', 'ready']) {
      expect(find.byKey(ValueKey('pond-filter-$view')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('pond-filter-blocks')), findsNothing);
    expect(find.byKey(const ValueKey('pond-list-sort')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Create Block saves its name and only the selected ponds', (
    tester,
  ) async {
    final organization = PondOrganizationRepository(demo: true);
    await _pumpPonds(tester, organization: organization);
    await tester.tap(find.byKey(const ValueKey('your-ponds-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create Block'));
    await tester.pumpAndSettle();
    expect(find.byType(CreatePondBlockScreen), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('create-block-name')),
      '  Block A  ',
    );
    await tester.tap(find.byKey(const ValueKey('block-pond-one')));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('create-block-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('create-block-name')), findsNothing);
    await _dismissSuccess(tester, 'Block created');
    final saved = await organization.load();
    expect(saved.blocks, hasLength(1));
    expect(saved.blocks.single.name, 'Block A');
    expect(saved.blocks.single.pondIds, {'one'});
    final reloaded = await PondOrganizationRepository(demo: true).load();
    expect(reloaded.blocks.single.name, 'Block A');
    expect(reloaded.blocks.single.pondIds, {'one'});
    await _selectFilter(tester, 'blocks');
    final block = find.byKey(ValueKey('pond-block-${saved.blocks.single.id}'));
    expect(block, findsOneWidget);
    await tester.tap(block);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pond-card-one')), findsOneWidget);
    expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
    expect(find.byKey(const ValueKey('pond-block-screen')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pond-block-back')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('pond-search')),
      'South pond',
    );
    await tester.pumpAndSettle();
    expect(block, findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('pond-search')),
      'Block A',
    );
    await tester.pumpAndSettle();
    expect(block, findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('pond-search')),
      'North pond',
    );
    await tester.pumpAndSettle();
    expect(block, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('own pond stars persist and the Starred filter can remove them', (
    tester,
  ) async {
    final organization = PondOrganizationRepository(demo: true);
    await _pumpPonds(tester, organization: organization);
    final star = find.byKey(const ValueKey('pond-star-one'));
    expect(tester.widget<IconButton>(star).tooltip, 'Star pond');
    await tester.tap(star);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(star).tooltip, 'Unstar pond');
    expect((await organization.load()).starredPondIds, {'one'});
    expect(
      (await PondOrganizationRepository(demo: true).load()).starredPondIds,
      {'one'},
    );
    await _selectFilter(tester, 'starred');
    expect(find.byKey(const ValueKey('pond-card-one')), findsOneWidget);
    expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
    await tester.tap(star);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pond-card-one')), findsNothing);
    expect((await organization.load()).starredPondIds, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'public stars open shared ponds and remain removable after access is revoked',
    (tester) async {
      final sharing = _SharingRepository();
      final organization = PondOrganizationRepository(
        demo: true,
        sharingRepository: sharing,
      );
      final router = await _pumpPonds(
        tester,
        organization: organization,
        sharing: sharing,
        ponds: [],
      );
      await tester.enterText(
        find.byKey(const ValueKey('pond-search')),
        'A1B2C3',
      );
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pumpAndSettle();
      expect(find.text('Public pond'), findsOneWidget);
      expect(
        tester
            .widget<Semantics>(find.byKey(const ValueKey('pond-result-count')))
            .properties
            .value,
        '1 pond',
      );
      await tester.tap(find.byKey(const ValueKey('pond-star-a1b2c3')));
      await tester.pumpAndSettle();
      expect((await organization.load()).starredSharedCodes, {'a1b2c3'});
      await tester.enterText(find.byKey(const ValueKey('pond-search')), '');
      await tester.pumpAndSettle();
      await _selectFilter(tester, 'starred');
      expect(find.text('Public pond'), findsOneWidget);
      await tester.tap(find.text('Open Pond'));
      await tester.pumpAndSettle();
      expect(find.text('Shared destination a1b2c3'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Public pond'), findsOneWidget);
      sharing.shared = null;
      final container = ProviderScope.containerOf(
        tester.element(find.byType(FarmerPondsScreen)),
      );
      container.invalidate(starredSharedPondProvider('a1b2c3'));
      await tester.pumpAndSettle();
      expect(find.text('Public pond'), findsNothing);
      expect(
        tester
            .widget<Semantics>(find.byKey(const ValueKey('pond-result-count')))
            .properties
            .value,
        '0 ponds',
      );
      await tester.tap(find.byKey(const ValueKey('pond-star-a1b2c3')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pond-star-a1b2c3')), findsNothing);
      expect((await organization.load()).starredSharedCodes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Starred shows owned pond load errors while public bookmarks stay usable',
    (tester) async {
      final sharing = _SharingRepository();
      final organization = PondOrganizationRepository(
        demo: true,
        sharingRepository: sharing,
      );
      await organization.setStarred(pondId: 'one', starred: true);
      await organization.setStarred(sharedCode: 'a1b2c3', starred: true);
      var fail = true;
      await _pumpPonds(
        tester,
        organization: organization,
        sharing: sharing,
        pondsLoader: () async {
          if (fail) throw StateError('offline');
          return _ponds;
        },
      );
      await _selectFilter(tester, 'starred');
      expect(find.text('Could not load your ponds'), findsOneWidget);
      expect(find.text('No starred ponds yet'), findsNothing);
      expect(find.text('Public pond'), findsOneWidget);
      expect(find.text('Open Pond'), findsOneWidget);
      fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Could not load your ponds'), findsNothing);
      expect(find.byKey(const ValueKey('pond-card-one')), findsOneWidget);
      expect(find.text('Public pond'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Unassigned follows named blocks and scopes its tabs and search',
    (tester) async {
      final organization = PondOrganizationRepository(demo: true);
      final ponds = [
        _pond('one', 'North pond'),
        _pond('two', 'South pond'),
        _pond('three', 'West pond'),
        _pond('four', 'Ready pond', running: false),
        _pond('five', 'Closed pond', closed: true),
      ];
      SharedPreferences.setMockInitialValues({
        SeedRepository.pondsKey: [
          for (final p in ponds) jsonEncode({'id': p.id}),
        ],
      });
      final a = await organization.createBlock(
        name: 'Block A',
        pondIds: {'one'},
      );
      final b = await organization.createBlock(
        name: 'Block B',
        pondIds: {'two'},
      );
      final router = await _pumpPonds(
        tester,
        organization: organization,
        ponds: ponds,
      );
      await _selectFilter(tester, 'blocks');
      final unassigned = find.byKey(const ValueKey('pond-block-unassigned'));
      expect(unassigned, findsOneWidget);
      expect(
        tester
            .widget<Semantics>(find.byKey(const ValueKey('pond-result-count')))
            .properties
            .value,
        '3 groups',
      );
      expect(
        find.descendant(of: unassigned, matching: find.text('3 ponds')),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(unassigned).dy,
        greaterThan(
          tester.getBottomLeft(find.byKey(ValueKey('pond-block-${b.id}'))).dy,
        ),
      );
      expect((await organization.load()).blocks.map((b) => b.id), [a.id, b.id]);
      await tester.tap(unassigned);
      await tester.pumpAndSettle();
      expect(find.text('Unassigned'), findsOneWidget);
      expect(find.text('3 ponds'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-one')), findsNothing);
      expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
      await tester.ensureVisible(
        find.byKey(const ValueKey('block-filter-running')),
      );
      await tester.tap(find.byKey(const ValueKey('block-filter-running')));
      await tester.pumpAndSettle();
      expect(find.text('1 pond'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-three')), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('block-filter-ready')),
      );
      await tester.tap(find.byKey(const ValueKey('block-filter-ready')));
      await tester.pumpAndSettle();
      expect(find.text('2 ponds'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('block-pond-search')),
        'Closed',
      );
      await tester.pumpAndSettle();
      expect(find.text('1 pond'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-five')), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-four')), findsNothing);
      router.pop();
      await tester.pumpAndSettle();
      for (final query in ['Unassigned', 'West']) {
        await tester.enterText(
          find.byKey(const ValueKey('pond-search')),
          query,
        );
        await tester.pumpAndSettle();
        expect(unassigned, findsOneWidget);
        expect(
          tester
              .widget<Semantics>(
                find.byKey(const ValueKey('pond-result-count')),
              )
              .properties
              .value,
          '1 group',
        );
        expect(find.byKey(ValueKey('pond-block-${a.id}')), findsNothing);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Unassigned membership follows block edits and disappears when every pond is assigned',
    (tester) async {
      final organization = PondOrganizationRepository(demo: true);
      final block = await organization.createBlock(
        name: 'Block A',
        pondIds: {'one'},
      );
      final router = await _pumpPonds(tester, organization: organization);
      await _selectFilter(tester, 'blocks');
      await tester.tap(find.byKey(const ValueKey('pond-block-unassigned')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pond-card-two')), findsOneWidget);
      await organization.updateBlock(
        blockId: block.id,
        name: block.name,
        pondIds: {'one', 'two'},
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(FarmerPondsScreen).last),
      );
      container.invalidate(pondOrganizationProvider);
      await tester.pumpAndSettle();
      expect(find.text('No unassigned ponds'), findsOneWidget);
      expect(find.byKey(const ValueKey('pond-card-two')), findsNothing);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pond-block-unassigned')), findsNothing);
      expect(
        tester
            .widget<Semantics>(find.byKey(const ValueKey('pond-result-count')))
            .properties
            .value,
        '1 group',
      );
      expect((await organization.load()).blocks.single.pondIds, {'one', 'two'});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'capture actual Your Ponds blocks, filters, form, and stars',
    (tester) async {
      await _loadCaptureFonts(tester);
      final organization = PondOrganizationRepository(demo: true);
      final capturePonds = [
        _pond('one', 'North pond'),
        _pond('two', 'South pond', running: false),
        _pond('east', 'East pond'),
        _pond('west', 'West pond'),
        _pond('nursery', 'Nursery pond', running: false),
        _pond('six', 'Pond 6'),
      ];
      await (await SharedPreferences.getInstance()).setStringList(
        SeedRepository.pondsKey,
        [
          for (final pond in capturePonds) jsonEncode({'id': pond.id}),
        ],
      );
      final block = await organization.createBlock(
        name: 'Block B',
        pondIds: {'six'},
      );
      await organization.setStarred(pondId: 'one', starred: true);
      final capture = GlobalKey();
      await _pumpPonds(
        tester,
        organization: organization,
        ponds: capturePonds,
        capture: capture,
        height: 844,
      );
      await _capture(tester, capture, 'your-ponds');
      await tester.enterText(
        find.byKey(const ValueKey('pond-search')),
        'North',
      );
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'search-north');
      await tester.enterText(find.byKey(const ValueKey('pond-search')), '');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'filters');
      await tester.tap(find.byKey(const ValueKey('pond-filter-all')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('your-ponds-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create Block'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('create-block-name')),
        'Block A',
      );
      await tester.tap(find.byKey(const ValueKey('block-pond-one')));
      await tester.tap(find.byKey(const ValueKey('block-pond-east')));
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'create-block');
      await tester.ensureVisible(find.byKey(const ValueKey('block-pond-six')));
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'create-block-assigned');
      await tester.tap(find.byKey(const ValueKey('create-block-back')));
      await tester.pumpAndSettle();
      final detailBlock = await organization.createBlock(
        name: 'Block A',
        pondIds: {'one', 'two', 'east', 'nursery'},
      );
      ProviderScope.containerOf(
        tester.element(find.byType(FarmerPondsScreen)),
      ).invalidate(pondOrganizationProvider);
      await tester.pumpAndSettle();
      await _selectFilter(tester, 'blocks');
      await _capture(tester, capture, 'blocks');
      await tester.tap(find.byKey(const ValueKey('pond-block-unassigned')));
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'unassigned-ponds');
      await tester.tap(find.byKey(const ValueKey('pond-block-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('pond-block-${block.id}')), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('pond-block-${detailBlock.id}')));
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'block-all');
      await tester.ensureVisible(
        find.byKey(const ValueKey('block-filter-running')),
      );
      await tester.tap(find.byKey(const ValueKey('block-filter-running')));
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'block-running');
      await tester.ensureVisible(
        find.byKey(const ValueKey('block-filter-ready')),
      );
      await tester.tap(find.byKey(const ValueKey('block-filter-ready')));
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'block-ready');
      await tester.enterText(
        find.byKey(const ValueKey('block-pond-search')),
        'Nursery',
      );
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'block-search');
      await tester.tap(find.byKey(const ValueKey('pond-block-back')));
      await tester.pumpAndSettle();
      await _selectFilter(tester, 'starred');
      await _capture(tester, capture, 'starred');
      await tester.tap(find.byKey(const ValueKey('your-ponds-menu')));
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'pond-menu');
      await tester.tap(find.text('Edit Block'));
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'edit-block-list');
      await tester.enterText(
        find.byKey(const ValueKey('edit-block-search')),
        'Block A',
      );
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'edit-block-search');
      await tester.tap(find.byKey(ValueKey('edit-block-${detailBlock.id}')));
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'edit-block-form');
      await tester.enterText(
        find.byKey(const ValueKey('create-block-name')),
        'North block',
      );
      await tester.tap(find.byKey(const ValueKey('block-pond-east')));
      await tester.tap(find.byKey(const ValueKey('block-pond-west')));
      await tester.tap(find.byKey(const ValueKey('create-block-save')));
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'block-updated-dialog');
      await _dismissSuccess(tester, 'Block updated');
      await tester.enterText(
        find.byKey(const ValueKey('edit-block-search')),
        '',
      );
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'edit-block-saved');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('your-ponds-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create Block'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('create-block-name')),
        'Block C',
      );
      await tester.tap(find.byKey(const ValueKey('block-pond-east')));
      await tester.tap(find.byKey(const ValueKey('create-block-save')));
      await tester.pumpAndSettle();
      await _capture(tester, capture, 'block-created-dialog');
      await _dismissSuccess(tester, 'Block created');
    },
    skip: Platform.environment['BLUETRACE_CAPTURE_POND_BLOCKS'] != '1',
  );
}
