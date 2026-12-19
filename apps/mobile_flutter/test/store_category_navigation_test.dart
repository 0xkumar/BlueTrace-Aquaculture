import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/local_store_brands_repository.dart';
import 'package:aqualedger_mobile/core/data/local_treatment_products_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/session_drafts.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/core/widgets/session_draft.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show applicationCatalogProvider;
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_stock_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'store_overview_screen_test.dart' show stock, monthlyFixture;
import 'store_record_tabs_test.dart' show chooseStoreCategory;

const _farm = FarmChoice('farm', 'Bluewater Farm');
const _categories = [
  'Feed',
  'Probiotics',
  'Minerals',
  'Chemicals',
  'Supplements',
  'PL Purchase',
];
Finder _key(String key) => find.byKey(ValueKey(key));

Future<GlobalKey> _pump(
  WidgetTester tester, {
  List<InventoryItem>? items,
  double width = 390,
  double scale = 1,
  Widget home = const InventoryScreen(),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final boundary = GlobalKey();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        inventoryRepositoryProvider.overrideWithValue(
          InventoryRepository(demo: true),
        ),
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        seedFarmsProvider.overrideWith((ref) async => const [_farm]),
        inventoryStockProvider(
          'farm',
        ).overrideWith((ref) async => items ?? stock),
        storePlBalanceProvider('farm').overrideWith(
          (ref) async => const StorePlBalance(
            purchasedPl: 100000,
            bonusPl: 10000,
            remainingCost: '50000',
          ),
        ),
        storeMonthlyConsumptionProvider((
          farmId: 'farm',
          month: null,
        )).overrideWith((ref) async => monthlyFixture()),
        storeStockHistoryProvider('farm').overrideWith((ref) async => []),
        storeAccessProvider('farm').overrideWith(
          (ref) async => const StoreAccess(canAdd: true, canRemove: true),
        ),
        localStoreBrandsProvider.overrideWith((ref) async => []),
        localTreatmentProductsProvider.overrideWith((ref) async => []),
        applicationCatalogProvider.overrideWith((ref) async => []),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: SessionDraftScope(
          store: SessionDraftStore(),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AquaTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: home,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return boundary;
}

Future<void> _openCategory(WidgetTester tester, String category) async {
  final tile = _key('store-warehouse-category-$category');
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

void _expectCategory(String category) {
  for (final value in inventoryCategories) {
    expect(
      _key('warehouse-category-section-$value'),
      value == category ? findsOneWidget : findsNothing,
    );
  }
  expect(
    _key('warehouse-pl-stock'),
    category == 'PL Purchase' ? findsOneWidget : findsNothing,
  );
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
) async {
  final directory = Platform.environment['STORE_CATEGORY_CAPTURE_DIRECTORY'];
  if (directory == null) return;
  await tester.runAsync(() async {
    final image =
        await (boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(directory).create(recursive: true);
    await File('$directory/$name.png').writeAsBytes(png!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    if (Platform.environment['STORE_CATEGORY_CAPTURE_DIRECTORY'] == null) {
      return;
    }
    final font = FontLoader('Noto Sans');
    for (final path in [
      'assets/fonts/NotoSans-Regular.ttf',
      'assets/fonts/NotoSans-Bold.ttf',
    ]) {
      font.addFont(
        Future.value(ByteData.sublistView(await File(path).readAsBytes())),
      );
    }
    await font.load();
    final icons = FontLoader('MaterialIcons');
    icons.addFont(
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

  for (final category in _categories) {
    testWidgets(
      '$category tile filters stock and prefills its editable record',
      (tester) async {
        final boundary = await _pump(tester);
        final slug = category.toLowerCase().replaceAll(' ', '-');
        await _openCategory(tester, category);
        _expectCategory(category);
        final label = category == 'PL Purchase' ? 'PL' : category;
        expect(find.text('${_farm.name} · $label'), findsOneWidget);
        expect(find.text('$label stock value'), findsOneWidget);
        expect(find.widgetWithText(FilledButton, 'Add $label'), findsOneWidget);
        await _capture(tester, boundary, '$slug-stock');
        await tester.tap(_key('warehouse-add-record'));
        await tester.pumpAndSettle();
        expect(
          tester
              .state<FormFieldState<String>>(_key('store-category-$category'))
              .value,
          category,
        );
        await _capture(tester, boundary, '$slug-record');
        await chooseStoreCategory(
          tester,
          category == 'Minerals' ? 'Feed' : 'Minerals',
        );
        expect(
          _key(
            'store-category-${category == 'Minerals' ? 'Feed' : 'Minerals'}',
          ),
          findsOneWidget,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
        _expectCategory(category);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(_key('store-add-record'));
        await tester.pumpAndSettle();
        expect(
          tester
              .state<FormFieldState<String>>(_key('store-category-null'))
              .value,
          isNull,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'search, no matches and clear preserve the category and stock value',
    (tester) async {
      await _pump(tester);
      await _openCategory(tester, 'Feed');
      String? value() =>
          tester.widget<Text>(_key('warehouse-store-value')).data;
      expect(value(), '₹1,68,000');
      await tester.enterText(_key('inventory-search'), 'Probiotics');
      await tester.pumpAndSettle();
      expect(find.text('No products match your search.'), findsOneWidget);
      expect(_key('warehouse-pl-stock'), findsNothing);
      expect(value(), '₹1,68,000');
      await tester.tap(_key('warehouse-clear-filters'));
      await tester.pumpAndSettle();
      _expectCategory('Feed');
      expect(
        tester
            .widget<InventoryStockView>(find.byType(InventoryStockView))
            .category,
        'Feed',
      );
      await tester.enterText(_key('inventory-search'), 'CP');
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-c'), findsOneWidget);
      expect(_key('warehouse-product-a'), findsNothing);
      expect(value(), '₹1,68,000');
      await tester.tap(_key('warehouse-add-record'));
      await tester.pumpAndSettle();
      expect(_key('store-category-Feed'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(_key('inventory-search')).controller!.text,
        'CP',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'empty category still allows an automatically categorized addition',
    (tester) async {
      await _pump(
        tester,
        items: stock.where((item) => item.category != 'Minerals').toList(),
      );
      await _openCategory(tester, 'Minerals');
      _expectCategory('Minerals');
      expect(
        find.text('No products recorded in this category.'),
        findsOneWidget,
      );
      expect(tester.widget<Text>(_key('warehouse-store-value')).data, '₹0');
      await tester.tap(_key('warehouse-add-record'));
      await tester.pumpAndSettle();
      expect(_key('store-category-Minerals'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('out-of-stock switch cannot include other categories', (
    tester,
  ) async {
    final items = [
      ...stock,
      InventoryItem({
        ...stock.first.data,
        'id': 'zero-feed',
        'remaining': 0.0,
        'remaining_value': 0.0,
      }),
      InventoryItem({
        ...stock.last.data,
        'id': 'zero-other',
        'remaining': 0.0,
        'remaining_value': 0.0,
      }),
    ];
    await _pump(tester, items: items);
    await _openCategory(tester, 'Feed');
    expect(_key('warehouse-product-zero-feed'), findsNothing);
    await tester.tap(_key('warehouse-show-out-of-stock'));
    await tester.pumpAndSettle();
    expect(_key('warehouse-product-zero-feed'), findsOneWidget);
    expect(_key('warehouse-product-zero-other'), findsNothing);
    _expectCategory('Feed');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'direct Add and full warehouse search leave category unselected',
    (tester) async {
      final boundary = await _pump(tester);
      await tester.tap(_key('store-add-record'));
      await tester.pumpAndSettle();
      expect(_key('store-category-null'), findsOneWidget);
      await _capture(tester, boundary, 'direct-record');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('View Store'));
      await tester.pumpAndSettle();
      for (final category in inventoryCategories) {
        expect(
          find.byKey(
            ValueKey('warehouse-category-section-$category'),
            skipOffstage: false,
          ),
          findsOneWidget,
        );
      }
      expect(
        find.byKey(const ValueKey('warehouse-pl-stock'), skipOffstage: false),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(_key('warehouse-store-value')).data,
        '₹2,43,100',
      );
      await tester.enterText(_key('inventory-search'), 'Feed');
      await tester.pumpAndSettle();
      await tester.tap(_key('warehouse-add-record'));
      await tester.pumpAndSettle();
      expect(_key('store-category-null'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final category in ['Feed', 'PL Purchase']) {
    testWidgets(
      '$category stock and prefilled form fit a narrow phone with large text',
      (tester) async {
        final boundary = await _pump(tester, width: 320, scale: 1.5);
        await _openCategory(tester, category);
        _expectCategory(category);
        final slug = category.toLowerCase().replaceAll(' ', '-');
        await _capture(tester, boundary, '$slug-stock-large-text');
        await tester.tap(_key('warehouse-add-record'));
        await tester.pumpAndSettle();
        expect(_key('store-category-$category').hitTestable(), findsOneWidget);
        await _capture(tester, boundary, '$slug-record-large-text');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
