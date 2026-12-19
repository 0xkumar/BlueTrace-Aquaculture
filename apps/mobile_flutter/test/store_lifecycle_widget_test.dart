import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/features/farmer/farm_settings_screen.dart';
import 'package:aqualedger_mobile/features/farmer/store_purchase_management_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'record_form_test_support.dart';
import 'store_purchase_package_form_test.dart' show enter, field, save;
import 'store_record_tabs_test.dart';
import 'store_repeat_purchase_form_test.dart'
    show chooseMode, chooseExisting, seedRepeatProduct;

class _Seed extends SeedRepository {
  _Seed() : super(demo: true);
  @override
  Future<List<FarmChoice>> farms() async {
    final prefs = await SharedPreferences.getInstance();
    return [
      FarmChoice(
        prefs.getString(FarmResetRepository.activeDemoFarmKey) ?? 'farm',
        'Farm A',
      ),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final family in ['Noto Sans', 'Discussion Sans', 'Manrope']) {
      final font = FontLoader(family);
      final path = family == 'Manrope'
          ? 'assets/fonts/Manrope-Variable.ttf'
          : 'assets/fonts/NotoSans-Regular.ttf';
      font.addFont(
        Future.value(ByteData.sublistView(await File(path).readAsBytes())),
      );
      await font.load();
    }
    final icons = FontLoader('MaterialIcons');
    icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  setUp(seedRecordPond);
  Future<void> pump(
    WidgetTester t,
    Widget screen,
    InventoryRepository repo, {
    double width = 390,
    double scale = 1,
    GlobalKey? boundary,
  }) async {
    t.view.physicalSize = Size(width, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final router = GoRouter(
      initialLocation: '/test',
      routes: [
        GoRoute(path: '/test', builder: (_, _) => screen),
        GoRoute(
          path: '/farmer/home',
          builder: (_, _) => const Scaffold(body: Text('Fresh farm home')),
        ),
        GoRoute(
          path: '/farmer/farm-settings',
          builder: (_, _) => const FarmSettingsScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          inventoryRepositoryProvider.overrideWithValue(repo),
          seedRepositoryProvider.overrideWithValue(_Seed()),
          appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        ],
        child: RepaintBoundary(
          key: boundary,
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
    await t.pumpAndSettle();
  }

  StorePurchaseManagementScreen manage() => const StorePurchaseManagementScreen(
    farm: FarmChoice('farm', 'Farm A'),
    receiptId: 'receipt',
    name: 'XYZ',
    unit: 'kg',
  );

  testWidgets(
    'existing purchase permits a new pack and requires its price again',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await seedRepeatProduct(
        repo,
        'Probiotics',
        name: 'XYZ',
        weight: 1,
        request: 'receipt',
      );
      await pumpStoreManage(t, repo, category: 'Probiotics');
      await chooseMode(t, 'Probiotics', true);
      await chooseExisting(t, 'Probiotics');
      await enter(t, 'weight', '2');
      await revealStore(t, field('price'));
      expect(storeInputText(t, field('price')), isEmpty);
      await enter(t, 'quantity', '10');
      await enter(t, 'price', '200');
      await save(t);
      final stock = await repo.stock('farm');
      expect(stock, hasLength(2));
      expect(stock.singleWhere((p) => p.packageWeight == 1).remaining, 10);
      expect(stock.singleWhere((p) => p.packageWeight == 2).remaining, 20);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'editing unused purchase corrects its original pack size and stock',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await seedRepeatProduct(
        repo,
        'Probiotics',
        name: 'XYZ',
        weight: 1,
        request: 'receipt',
      );
      final original = (await repo.editHistory('farm')).single;
      await pumpStoreManage(
        t,
        repo,
        category: 'Probiotics',
        editingEntry: original,
      );
      await enter(t, 'weight', '2');
      await enter(t, 'price', '100');
      final submit = find.widgetWithText(FilledButton, 'Save changes');
      await revealStore(t, submit);
      await t.tap(submit);
      await t.pumpAndSettle();
      final receipt = (await repo.stockHistory('farm')).single;
      expect(receipt.packageWeight, 2);
      expect(receipt.quantity, 20);
      expect(receipt.totalPrice, 1000);
      expect(t.takeException(), isNull);
    },
  );

  for (final size in [(390.0, 1.0), (320.0, 1.5)]) {
    testWidgets('owner can block and restore a purchase at ${size.$1}', (
      t,
    ) async {
      final repo = InventoryRepository(demo: true);
      await seedRepeatProduct(
        repo,
        'Probiotics',
        name: 'XYZ',
        request: 'receipt',
      );
      await pump(t, manage(), repo, width: size.$1, scale: size.$2);
      final button = find.byKey(const ValueKey('purchase-block-stock'));
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(TextButton, 'Block stock'));
      await t.pumpAndSettle();
      expect((await repo.stock('farm')).single.available, 0);
      expect(find.textContaining('Blocked from new use'), findsOneWidget);
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(TextButton, 'Restore stock'));
      await t.pumpAndSettle();
      expect((await repo.stock('farm')).single.available, 10);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
    'reset requires the exact farm name and then opens fresh farm home',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await seedRepeatProduct(
        repo,
        'Probiotics',
        name: 'XYZ',
        request: 'receipt',
      );
      await pump(t, const FarmSettingsScreen(), repo);
      final button = find.byKey(const ValueKey('reset-farm-data'));
      await t.ensureVisible(button);
      expect(t.widget<FilledButton>(button).onPressed, isNull);
      await t.enterText(
        find.byKey(const ValueKey('reset-farm-name')),
        'Farm A',
      );
      await t.pumpAndSettle();
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('confirm-reset-farm')));
      await t.pumpAndSettle();
      expect(find.text('Fresh farm home'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      final farm = prefs.getString(FarmResetRepository.activeDemoFarmKey)!;
      expect(await repo.stock(farm), isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  Future<void> protectPurchase(InventoryRepository repo) async {
    final item = (await repo.stock('farm')).single;
    await repo.treatment(
      request: 'treatment',
      pond: testRecordPond(),
      date: DateTime.now(),
      item: item,
      quantity: 2,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(QuickInputRepository.cyclesKey, [
      jsonEncode({
        'id': 'closed-cycle',
        'pond_id': 'pond',
        'stocking_date': seedDate(testRecordPond().stockingDate!),
        'closed_at': DateTime.now().toIso8601String(),
      }),
    ]);
  }

  testWidgets(
    'closed usage explains protection and offers stock blocking on a narrow phone',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await seedRepeatProduct(
        repo,
        'Probiotics',
        name: 'XYZ',
        weight: 1,
        request: 'receipt',
      );
      await t.runAsync(() => protectPurchase(repo));
      await pump(t, manage(), repo, width: 320, scale: 1.5);
      expect(find.textContaining('Closed cycle'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('purchase-delete-after-review')),
        findsNothing,
      );
      await t.scrollUntilVisible(find.text('Reset farm data for testing'), 250);
      await t.pumpAndSettle();
      expect(find.text('Reset farm data for testing'), findsOneWidget);
      final button = find.byKey(const ValueKey('purchase-block-stock'));
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(TextButton, 'Block stock'));
      await t.pumpAndSettle();
      expect((await repo.stock('farm')).single.available, 0);
      expect((await repo.stock('farm')).single.remaining, 8);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a mistaken stock removal can be reviewed and reversed to release the purchase',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await seedRepeatProduct(
        repo,
        'Probiotics',
        name: 'XYZ',
        weight: 1,
        request: 'receipt',
      );
      final item = (await repo.stock('farm')).single;
      await repo.removeStock(
        farmId: 'farm',
        productId: item.id,
        quantity: 2,
        unit: 'kg',
        request: 'removal',
      );
      await pump(t, manage(), repo, width: 320, scale: 1.5);
      final reverse = find.widgetWithText(TextButton, 'Review reversal');
      await t.scrollUntilVisible(reverse, 250);
      await t.pumpAndSettle();
      await t.tap(reverse);
      await t.pumpAndSettle();
      expect(
        find.textContaining('including any other purchase'),
        findsOneWidget,
      );
      await t.tap(find.widgetWithText(TextButton, 'Reverse removal'));
      await t.pumpAndSettle();
      expect((await repo.stock('farm')).single.remaining, 10);
      expect(
        find.byKey(const ValueKey('purchase-delete-after-review')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('render lifecycle states at phone sizes', (t) async {
    if (Platform.environment['BLUETRACE_CAPTURE_STORE_LIFECYCLE'] != '1') {
      return;
    }
    for (final size in [(390.0, 1.0), (320.0, 1.5)]) {
      final repo = InventoryRepository(demo: true);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(InventoryRepository.demoKey);
      await seedRepeatProduct(
        repo,
        'Probiotics',
        name: 'XYZ',
        request: 'receipt',
      );
      for (final screen in [
        ('purchase', manage()),
        ('reset', const FarmSettingsScreen()),
      ]) {
        final boundary = GlobalKey();
        await pump(
          t,
          screen.$2,
          repo,
          width: size.$1,
          scale: size.$2,
          boundary: boundary,
        );
        expect(t.takeException(), isNull);
        await t.runAsync(() async {
          final picture =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await picture.toByteData(
            format: ui.ImageByteFormat.png,
          );
          final directory = Directory(
            '../../preview/store-lifecycle-implemented',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/${screen.$1}-${size.$1.toInt()}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          picture.dispose();
        });
      }
      await t.runAsync(() => protectPurchase(repo));
      final boundary = GlobalKey();
      await pump(
        t,
        manage(),
        repo,
        width: size.$1,
        scale: size.$2,
        boundary: boundary,
      );
      expect(t.takeException(), isNull);
      await t.runAsync(() async {
        final picture =
            await (boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '../../preview/store-lifecycle-implemented/protected-${size.$1.toInt()}.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        picture.dispose();
      });
    }
  });
}
