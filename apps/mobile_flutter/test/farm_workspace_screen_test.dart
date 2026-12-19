import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/farm_workspace.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/widgets/farm_page_scope.dart';
import 'package:aqualedger_mobile/features/farmer/farm_workspace_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'multiple_farms_test.dart' show seedTwoFarms;

class _Farms extends SeedRepository {
  @override
  Future<List<FarmChoice>> farms() async => const [
    FarmChoice('farm-a', 'Coastal Farm', location: 'North Coast'),
    FarmChoice(
      'farm-b',
      'River Farm',
      role: 'WORKER',
      permission: 'READ',
      location: 'River Valley',
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(seedTwoFarms);
  setUpAll(() async {
    final font = FontLoader('Noto Sans')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  late ProviderContainer container;
  late GoRouter router;
  final boundary = GlobalKey();
  Future<void> pump(
    WidgetTester tester, {
    double width = 390,
    double scale = 1,
    bool fakeRoles = true,
  }) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    container = ProviderContainer(
      overrides: [
        if (fakeRoles) seedRepositoryProvider.overrideWithValue(_Farms()),
      ],
    );
    router = GoRouter(
      initialLocation: '/farmer/farm-settings',
      routes: [
        GoRoute(
          path: '/farmer/farm-settings',
          builder: (_, _) => const FarmWorkspaceScreen(),
        ),
        GoRoute(
          path: '/farmer/create-farm',
          builder: (_, _) => const FarmCreateScreen(),
        ),
        GoRoute(
          path: '/farmer/home',
          builder: (_, _) => Consumer(
            builder: (_, ref, _) => Scaffold(
              body: Text(
                'Home: ${ref.watch(activeFarmProvider).asData?.value?.name}',
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: boundary,
          child: MaterialApp.router(
            theme: AquaTheme.light,
            routerConfig: router,
            debugShowCheckedModeBanner: false,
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
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (Platform.environment['BLUETRACE_CAPTURE_MULTIPLE_FARMS'] != '1') return;
    await tester.runAsync(() async {
      final picture =
          await (boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
      final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('../../preview/multiple-farms')
        ..createSync(recursive: true);
      await File(
        '${dir.path}/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      picture.dispose();
    });
  }

  testWidgets(
    'Switch Farm is in Settings and changes to the selected worker workspace',
    (tester) async {
      await pump(tester);
      expect(find.text('Switch Farm'), findsOneWidget);
      expect(find.byKey(const ValueKey('open-reset-farm')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('switch-farm-farm-b')));
      await tester.pumpAndSettle();
      expect(find.text('Home: River Farm'), findsOneWidget);
      expect(container.read(activeFarmProvider).value?.role, 'WORKER');
      router.go('/farmer/farm-settings');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('open-reset-farm')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Create Farm saves a new empty farm and selects it', (
    tester,
  ) async {
    await pump(tester, fakeRoles: false);
    await tester.ensureVisible(find.text('Create Farm'));
    await tester.tap(find.text('Create Farm'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('new-farm-name')),
      'East Coast Farm',
    );
    await tester.enterText(
      find.byKey(const ValueKey('new-farm-location')),
      'East Coast',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('create-farm')));
    await capture(tester, 'create-farm');
    await tester.tap(find.byKey(const ValueKey('create-farm')));
    await tester.pumpAndSettle();
    expect(
      find.text('Home: East Coast Farm'),
      findsOneWidget,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data)
          .join(' | '),
    );
    expect((await SeedRepository(demo: true).farms()).length, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a pond link from another farm is blocked until that farm is selected',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AquaTheme.light,
            home: FarmPageScope(
              uri: Uri.parse('/farmer/pond/pond-b/history'),
              child: const Text('Farm B records'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Farm B records'), findsNothing);
      expect(find.text('Pond unavailable'), findsOneWidget);
      await container.read(activeFarmProvider.notifier).select('farm-b');
      await tester.pumpAndSettle();
      expect(find.text('Farm B records'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [(390.0, 1.0), (320.0, 1.5), (768.0, 1.0)]) {
    testWidgets('Farm Settings fits width ${size.$1} with scale ${size.$2}', (
      tester,
    ) async {
      await pump(tester, width: size.$1, scale: size.$2);
      await capture(tester, 'settings-${size.$1.toInt()}');
      await tester.ensureVisible(find.byKey(const ValueKey('open-reset-farm')));
      expect(tester.takeException(), isNull);
    });
  }
}
