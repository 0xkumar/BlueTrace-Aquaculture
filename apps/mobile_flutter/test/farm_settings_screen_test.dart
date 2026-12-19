import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/farm_workspace.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/session_drafts.dart';
import 'package:aqualedger_mobile/features/farmer/farm_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Farms extends SeedRepository {
  _Farms(this.values) : super(demo: true);
  final List<FarmChoice> values;
  @override
  Future<List<FarmChoice>> farms() async => values;
}

class _Reset extends FarmResetRepository {
  _Reset() : super(InventoryRepository(demo: true));
  final requests = <String>[];
  final farms = <String>[];
  Future<String> Function()? performReset;
  bool previewFails = false;
  void Function(String, FarmChoice)? onReset;
  @override
  Future<FarmResetPreview> preview(FarmChoice farm) async {
    if (previewFails) {
      throw const FormatException('Only the farm owner can reset farm data.');
    }
    return FarmResetPreview({
      'name': farm.name,
      'ponds': 4,
      'cycles': 6,
      'products': 8,
      'purchases': 12,
      'pl_purchases': 2,
      'historical_ponds': 2,
    });
  }

  @override
  Future<String> reset({
    required FarmChoice farm,
    required String confirmation,
    required String request,
  }) async {
    requests.add(request);
    farms.add(farm.id);
    final replacement = performReset == null
        ? 'fresh-farm'
        : await performReset!();
    onReset?.call(replacement, farm);
    return replacement;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const farm = FarmChoice('farm', 'Coastal Farm');
  late _Reset reset;
  late ProviderContainer container;
  late GoRouter router;
  final boundary = GlobalKey();
  final name = find.byKey(const ValueKey('reset-farm-name'));
  final action = find.byKey(const ValueKey('reset-farm-data'));
  final confirm = find.byKey(const ValueKey('confirm-reset-farm'));

  setUpAll(() async {
    final font = FontLoader('Noto Sans');
    font.addFont(
      Future.value(
        ByteData.sublistView(
          await File('assets/fonts/NotoSans-Regular.ttf').readAsBytes(),
        ),
      ),
    );
    await font.load();
    final icons = FontLoader('MaterialIcons');
    icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    reset = _Reset();
  });
  Future<void> pump(
    WidgetTester t, {
    List<FarmChoice> farms = const [farm],
    double width = 390,
    double scale = 1,
  }) async {
    t.view.physicalSize = Size(width, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final farmValues = List<FarmChoice>.of(farms);
    reset.onReset = (id, old) {
      farmValues.removeWhere((farm) => farm.id == old.id);
      farmValues.add(FarmChoice(id, old.name));
    };
    container = ProviderContainer(
      overrides: [
        seedRepositoryProvider.overrideWithValue(_Farms(farmValues)),
        farmResetRepositoryProvider.overrideWithValue(reset),
      ],
    );
    router = GoRouter(
      initialLocation: '/reset',
      routes: [
        GoRoute(path: '/reset', builder: (_, _) => const FarmSettingsScreen()),
        GoRoute(
          path: '/farmer/home',
          builder: (_, _) => const Scaffold(body: Text('Fresh farm home')),
        ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(router.dispose);
    await t.pumpWidget(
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
    await t.pumpAndSettle();
  }

  Future<void> enterName(
    WidgetTester t, [
    String value = 'Coastal Farm',
  ]) async {
    await t.ensureVisible(name);
    await t.enterText(name, value);
    await t.pumpAndSettle();
  }

  Future<void> openConfirmation(WidgetTester t) async {
    await t.ensureVisible(action);
    await t.pumpAndSettle();
    await t.tap(action);
    await t.pumpAndSettle();
  }

  Future<void> capture(WidgetTester t, String filename) async {
    if (Platform.environment['BLUETRACE_CAPTURE_FARM_RESET'] != '1') return;
    await t.runAsync(() async {
      final picture =
          await (boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
      final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
      final directory = Directory('../../preview/farm-reset-redesign')
        ..createSync(recursive: true);
      await File(
        '${directory.path}/$filename.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      picture.dispose();
    });
  }

  testWidgets('exact name is required; cancellation preserves all data', (
    t,
  ) async {
    await pump(t);
    expect(find.textContaining('All ponds, stock, purchases'), findsOneWidget);
    expect(
      find.textContaining('Only the farm name, your account'),
      findsOneWidget,
    );
    expect(find.textContaining('6 cycles, 8 pack options'), findsNothing);
    await t.tap(find.byKey(const ValueKey('reset-farm-details')));
    await t.pumpAndSettle();
    expect(find.textContaining('6 cycles, 8 pack options'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('reset-farm-details')));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(action).onPressed, isNull);
    await enterName(t, 'coastal farm');
    expect(find.text('The farm name does not match.'), findsOneWidget);
    expect(t.widget<FilledButton>(action).onPressed, isNull);
    await enterName(t);
    await openConfirmation(t);
    expect(find.textContaining('permanently deleted'), findsOneWidget);
    expect(
      find.textContaining('Pond setup and current team access stay'),
      findsNothing,
    );
    await t.tap(find.text('Keep farm data'));
    await t.pumpAndSettle();
    expect(reset.requests, isEmpty);
    expect(t.widget<TextField>(name).controller!.text, farm.name);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'failed request retries with the same ID and fresh drafts work afterward',
    (t) async {
      reset.performReset = () async => throw StateError('Connection lost');
      await pump(t);
      final oldDrafts = container.read(sessionDraftStoreProvider);
      oldDrafts.write(
        'old',
        SessionDraftSnapshot(text: {'notes': 'Old farm'}, values: {}),
      );
      await enterName(t);
      await openConfirmation(t);
      await t.tap(confirm);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('reset-farm-error')), findsOneWidget);
      expect(find.textContaining('retry safely'), findsOneWidget);
      expect(t.widget<TextField>(name).controller!.text, farm.name);
      reset.performReset = null;
      await openConfirmation(t);
      await t.tap(confirm);
      await t.pumpAndSettle();
      expect(find.text('Fresh farm home'), findsOneWidget);
      expect(reset.requests, hasLength(2));
      expect(reset.requests.toSet(), hasLength(1));
      expect(oldDrafts.active, isFalse);
      final drafts = container.read(sessionDraftStoreProvider);
      expect(drafts.active, isTrue);
      expect(drafts.read('old'), isNull);
      drafts.write(
        'new',
        SessionDraftSnapshot(text: {'notes': 'Fresh farm'}, values: {}),
      );
      expect(drafts.read('new')!.text['notes'], 'Fresh farm');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('in-flight reset disables controls and blocks back navigation', (
    t,
  ) async {
    final pending = Completer<String>();
    reset.performReset = () => pending.future;
    await pump(t);
    await enterName(t);
    await openConfirmation(t);
    await t.tap(confirm);
    await t.pump();
    await t.pump(const Duration(milliseconds: 250));
    expect(t.widget<FilledButton>(action).onPressed, isNull);
    expect(t.widget<TextField>(name).enabled, isFalse);
    expect(t.widget<PopScope>(find.byType(PopScope).first).canPop, isFalse);
    expect(reset.requests, hasLength(1));
    pending.complete('fresh-farm');
    await t.pumpAndSettle();
    expect(find.text('Fresh farm home'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'reset targets the active farm and farm switching stays in Farm Settings',
    (t) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('bluetrace.active-farm.v1:demo', 'other');
      await pump(t, farms: [farm, const FarmChoice('other', 'Other Farm')]);
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      await enterName(t, 'Other Farm');
      await openConfirmation(t);
      await t.tap(confirm);
      await t.pumpAndSettle();
      expect(reset.farms, ['other']);
      expect(container.read(activeFarmProvider).value?.id, 'fresh-farm');
      expect(find.text('Fresh farm home'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('a reset response cannot replace a newer farm selection', (
    t,
  ) async {
    final pending = Completer<String>();
    reset.performReset = () => pending.future;
    await pump(t, farms: [farm, const FarmChoice('other', 'Other Farm')]);
    await enterName(t);
    await openConfirmation(t);
    await t.tap(confirm);
    await t.pump();
    await container.read(activeFarmProvider.notifier).select('other');
    pending.complete('fresh-farm');
    await t.pumpAndSettle();
    expect(reset.farms, [farm.id]);
    expect(container.read(activeFarmProvider).value?.id, 'other');
    expect(t.takeException(), isNull);
  });

  testWidgets('unavailable preview offers retry and never enables reset', (
    t,
  ) async {
    reset.previewFails = true;
    await pump(t);
    expect(action, findsNothing);
    expect(
      find.text('Only the farm owner can reset farm data.'),
      findsOneWidget,
    );
    reset.previewFails = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(action, findsOneWidget);
    expect(t.widget<FilledButton>(action).onPressed, isNull);
    expect(t.takeException(), isNull);
  });

  testWidgets('no owned farms has a clear empty state', (t) async {
    await pump(t, farms: []);
    expect(
      find.text('No owned farm is available for this account.'),
      findsOneWidget,
    );
    expect(action, findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('long farm names remain usable with enlarged text', (t) async {
    const longFarm = FarmChoice(
      'long-farm',
      'Coastal Aquaculture Farm with North and South Nursery Ponds',
    );
    await pump(t, farms: [longFarm], width: 320, scale: 1.5);
    await enterName(t, longFarm.name);
    await openConfirmation(t);
    expect(t.takeException(), isNull);
    await t.tap(confirm);
    await t.pumpAndSettle();
    expect(reset.farms, [longFarm.id]);
    expect(find.text('Fresh farm home'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final size in [(390.0, 1.0), (320.0, 1.5), (768.0, 1.0)]) {
    testWidgets(
      'full reset flow fits width ${size.$1} at text scale ${size.$2}',
      (t) async {
        await pump(t, width: size.$1, scale: size.$2);
        await capture(t, 'overview-${size.$1.toInt()}');
        await enterName(t);
        await capture(t, 'confirm-${size.$1.toInt()}');
        await openConfirmation(t);
        await capture(t, 'dialog-${size.$1.toInt()}');
        expect(t.takeException(), isNull);
        await t.tap(confirm);
        await t.pumpAndSettle();
        expect(find.text('Fresh farm home'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
}
