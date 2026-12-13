import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/local_treatment_products_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_edit_entry.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/compact_record_controls.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show applicationCatalogProvider;
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'store_record_tabs_test.dart' show chooseStoreCategory;

Finder _field(String id) => find.byKey(ValueKey('inventory-$id'));
Finder _input(String id) =>
    find.descendant(of: _field(id), matching: find.byType(TextField));

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      160,
      scrollable: find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .last,
    );
  } else {
    await tester.ensureVisible(finder);
  }
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String id, String text) async {
  await _reveal(tester, _field(id));
  await tester.enterText(_field(id), text);
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String prefix, String value) async {
  final dropdown = find.byWidgetPredicate(
    (widget) =>
        widget is AquaDropdownFormField &&
        (widget.key as ValueKey?)?.value.toString().startsWith(prefix) == true,
  );
  await _reveal(tester, dropdown);
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(
    find
        .text(
          value == 'L'
              ? 'Liters'
              : value == 'kg'
              ? 'Kgs'
              : value,
        )
        .last,
  );
  await tester.pumpAndSettle();
}

Future<String> _text(WidgetTester tester, String id) async {
  await _reveal(tester, _field(id));
  return tester.widget<TextFormField>(_field(id)).controller!.text;
}

Future<void> _pump(
  WidgetTester tester,
  InventoryRepository repository, {
  String category = 'Feed',
  double width = 390,
  double scale = 1,
  GlobalKey? boundary,
  StoreEditEntry? editingEntry,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        inventoryRepositoryProvider.overrideWithValue(repository),
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        applicationCatalogProvider.overrideWith((ref) async => []),
        localTreatmentProductsProvider.overrideWith((ref) async => []),
        storeAccessProvider('farm').overrideWith(
          (ref) async => const StoreAccess(canAdd: true, canRemove: true),
        ),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => InventoryManageItemScreen(
                      farm: const FarmChoice('farm', 'Blue Farm'),
                      initialCategory: category,
                      editingEntry: editingEntry,
                    ),
                  ),
                ),
                child: const Text('Open Store'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open Store'));
  await tester.pumpAndSettle();
  if (editingEntry == null) await chooseStoreCategory(tester, category);
}

Future<void> _save(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, 'Add To Store'));
  await tester.pumpAndSettle();
  expect(find.byType(InventoryManageItemScreen), findsNothing);
  expect(tester.takeException(), isNull);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final category in [
    'Feed',
    'Probiotics',
    'Minerals',
    'Chemicals',
    'Supplements',
    'Other',
  ]) {
    testWidgets(
      '$category has the requested copy and keyboard-first system back',
      (tester) async {
        await _pump(
          tester,
          InventoryRepository(demo: true),
          category: category,
        );
        expect(
          find.textContaining('Select the feed number and bag weight'),
          findsNothing,
        );
        expect(
          find.textContaining('Enter your product name, quantity'),
          findsNothing,
        );
        await _reveal(tester, _field('quantity'));
        expect(
          find.text(
            category == 'Feed'
                ? 'Number of Feed Bags Purchased'
                : 'Total Number of Packages Purchased',
          ),
          findsOneWidget,
        );
        await tester.showKeyboard(_input('quantity'));
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(InventoryManageItemScreen), findsOneWidget);
        expect(tester.testTextInput.isVisible, isFalse);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Open Store'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('store iOS edge swipe dismisses keyboard before returning', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await _pump(tester, InventoryRepository(demo: true));
    await _reveal(tester, _field('quantity'));
    await tester.showKeyboard(_input('quantity'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(2, 300), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.byType(InventoryManageItemScreen), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.timedDragFrom(
      const Offset(2, 300),
      const Offset(350, 0),
      const Duration(milliseconds: 400),
    );
    await tester.pumpAndSettle();
    debugDefaultTargetPlatformOverride = null;
    expect(find.text('Open Store'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final category in ['Probiotics', 'Minerals']) {
    testWidgets(
      '$category saves liters with exact cost and no kilogram conversion',
      (tester) async {
        final repository = InventoryRepository(demo: true);
        await _pump(tester, repository, category: category);
        await _enter(tester, 'name', 'Liquid pond balance');
        await _enter(tester, 'quantity', '2.5');
        await _choose(tester, 'Enter in-', 'L');
        await _choose(tester, 'Product Package Type-', 'Bottle');
        await _enter(tester, 'weight', '1');
        await _enter(tester, 'price', '120.25');
        expect(await _text(tester, 'total-price'), '300.63');
        await _save(tester);
        final item = (await repository.stock('farm')).single;
        expect(item.unit, 'L');
        expect(item.remaining, 2.5);
        expect(item.packageWeight, 1);
        final row = (await repository.stockHistory('farm')).single;
        expect(row.purchaseQuantity, 2.5);
        expect(row.purchaseUnit, 'L');
        expect(row.totalPrice, 300.63);
        expect(row.previousQuantity, 0);
        expect(row.quantityAfter, 2.5);
      },
    );
  }

  testWidgets('Feed multiplies bag count by price and converts bags to stock', (
    tester,
  ) async {
    final repository = InventoryRepository(demo: true);
    await _pump(tester, repository);
    await _choose(tester, 'store-brand-', 'Avanthi');
    await _choose(tester, 'Feed number-', '2');
    await _enter(tester, 'quantity', '100');
    await _choose(tester, 'Weight of one bag (kg)-', '25');
    await _enter(tester, 'price', '1750');
    expect(await _text(tester, 'total-price'), '175000.00');

    await _enter(tester, 'quantity', '62.5');
    expect(await _text(tester, 'total-price'), '109375.00');
    await _enter(tester, 'quantity', '2.5');
    expect(await _text(tester, 'total-price'), '4375.00');
    await _enter(tester, 'price', '1750.05');
    expect(await _text(tester, 'total-price'), '4375.13');
    await _choose(tester, 'Weight of one bag (kg)-', '10');
    expect(await _text(tester, 'total-price'), isEmpty);
    await _choose(tester, 'Weight of one bag (kg)-', '25');
    await _enter(tester, 'price', '1750.05');
    expect(await _text(tester, 'total-price'), '4375.13');
    expect(tester.widget<TextField>(_input('total-price')).readOnly, isTrue);
    await _save(tester);

    final purchase = (await repository.stockHistory('farm')).single;
    expect(purchase.purchaseQuantity, 2.5);
    expect(purchase.purchaseUnit, 'bags');
    expect(purchase.quantity, 62.5);
    expect(purchase.totalPrice, 4375.13);
  });

  for (final example in [
    (
      category: 'Probiotics',
      unit: 'kg',
      label: 'Price of One Bottle',
      quantity: '4',
      weight: '0.5',
      rate: '200',
      total: '800.00',
      stock: 2.0,
      stockUnit: 'kg',
    ),
    (
      category: 'Minerals',
      unit: 'kg',
      label: 'Price of One Bottle',
      quantity: '3',
      weight: '25',
      rate: '300',
      total: '900.00',
      stock: 75.0,
      stockUnit: 'kg',
    ),
    (
      category: 'Chemicals',
      unit: 'L',
      label: 'Price of One Bottle',
      quantity: '2.5',
      weight: '1',
      rate: '120.25',
      total: '300.63',
      stock: 2.5,
      stockUnit: 'L',
    ),
    (
      category: 'Supplements',
      unit: 'kg',
      label: 'Price of One Bottle',
      quantity: '1.25',
      weight: '1',
      rate: '80.50',
      total: '100.63',
      stock: 1.25,
      stockUnit: 'kg',
    ),
  ]) {
    testWidgets(
      '${example.category} multiplies the entered unit price separately from stock conversion',
      (tester) async {
        final repository = InventoryRepository(demo: true);
        await _pump(tester, repository, category: example.category);
        await _enter(tester, 'name', 'Test ${example.category}');
        await _enter(tester, 'quantity', example.quantity);
        await _choose(tester, 'Enter in-', example.unit);
        await _choose(tester, 'Product Package Type-', 'Bottle');
        if (example.weight.isNotEmpty) {
          await _enter(tester, 'weight', example.weight);
        }
        await _enter(tester, 'price', example.rate);
        expect(find.text(example.label), findsOneWidget);
        expect(await _text(tester, 'total-price'), example.total);
        expect(
          tester.widget<TextField>(_input('total-price')).readOnly,
          isTrue,
        );
        await _save(tester);

        final purchase = (await repository.stockHistory('farm')).single;
        expect(purchase.purchaseQuantity, example.stock);
        expect(purchase.purchaseUnit, example.unit);
        expect(purchase.quantity, example.stock);
        expect(purchase.unit, example.stockUnit);
        expect(purchase.totalPrice, double.parse(example.total));
        final stock = (await repository.stock('farm')).single;
        expect(stock.remaining, example.stock);
        expect(stock.unit, example.stockUnit);
      },
    );
  }

  testWidgets(
    'package weight changes require reconfirming the per-package price',
    (tester) async {
      final repository = InventoryRepository(demo: true);
      await _pump(tester, repository, category: 'Probiotics');
      await _enter(tester, 'name', 'Kilogram probiotic');
      await _choose(tester, 'Product Package Type-', 'Bottle');
      await _choose(tester, 'Enter in-', 'kg');
      await _enter(tester, 'quantity', '2.5');
      await _enter(tester, 'weight', '0.5');
      await _enter(tester, 'price', '400');
      expect(find.text('Price of One Bottle'), findsOneWidget);
      expect(await _text(tester, 'total-price'), '1000.00');
      await _enter(tester, 'weight', '1');
      expect(await _text(tester, 'total-price'), isEmpty);
      await _enter(tester, 'price', '400');
      await _enter(tester, 'quantity', '3');
      expect(await _text(tester, 'total-price'), '1200.00');
      await _save(tester);
      final purchase = (await repository.stockHistory('farm')).single;
      expect(purchase.quantity, 3);
      expect(purchase.totalPrice, 1200);
    },
  );

  testWidgets('Other uses package count and a calculated purchase total', (
    tester,
  ) async {
    final repository = InventoryRepository(demo: true);
    await _pump(tester, repository, category: 'Other');
    await _enter(tester, 'name', 'Other packaged item');
    await _choose(tester, 'Product Package Type-', 'Packet');
    await _choose(tester, 'Enter in-', 'kg');
    await _enter(tester, 'weight', '0.5');
    await _enter(tester, 'quantity', '2');
    await _enter(tester, 'price', '300');
    expect(find.text('Total Purchase Price'), findsOneWidget);
    expect(await _text(tester, 'total-price'), '600.00');
    await _save(tester);
    final purchase = (await repository.stockHistory('farm')).single;
    expect(purchase.totalPrice, 600);
    expect(purchase.quantity, 1);
    expect(purchase.packageWeight, 0.5);
    expect(purchase.packageUnit, 'packets');
  });

  testWidgets('unchanged large receipt shows its exact saved total', (
    tester,
  ) async {
    await _pump(
      tester,
      InventoryRepository(demo: true),
      category: 'Probiotics',
      editingEntry: StoreEditEntry({
        'id': 'large-legacy-purchase',
        'kind': 'purchase',
        'category': 'Probiotics',
        'name': 'Large legacy purchase',
        'unit': 'kg',
        'quantity': 99999999900,
        'purchase_quantity': 999999999,
        'purchase_unit': 'packets',
        'package_weight': 100,
        'package_unit': 'packets',
        'total_cost': 99999999.91,
        'unit_cost': .001,
        'can_edit': true,
        'can_edit_product': false,
        'can_edit_price': true,
      }),
    );
    expect(await _text(tester, 'quantity'), '999999999');
    expect(await _text(tester, 'total-price'), '99999999.91');
    expect(tester.widget<TextField>(_input('total-price')).readOnly, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('purchase quantity with excess precision is rejected inline', (
    tester,
  ) async {
    final repository = InventoryRepository(demo: true);
    await _pump(tester, repository, category: 'Probiotics');
    await _enter(tester, 'name', 'Tiny package');
    await _enter(tester, 'quantity', '0.0001');
    await _choose(tester, 'Product Package Type-', 'Bottle');
    await _choose(tester, 'Enter in-', 'kg');
    await _enter(tester, 'weight', '0.001');
    await _enter(tester, 'price', '100');
    expect(await _text(tester, 'total-price'), '');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add To Store'));
    await tester.pumpAndSettle();

    expect(find.byType(InventoryManageItemScreen), findsOneWidget);
    expect(await repository.stockHistory('farm'), isEmpty);
    expect(await repository.stock('farm'), isEmpty);
    final scroll = tester.state<ScrollableState>(
      find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .last,
    );
    scroll.position.jumpTo(0);
    await tester.pumpAndSettle();
    await _reveal(tester, _field('quantity'));
    expect(
      tester.widget<TextField>(_input('quantity')).decoration?.errorText,
      isNotEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.4)]) {
    testWidgets(
      'automatic total preserves compact controls at $width and text scale $scale',
      (tester) async {
        await _pump(
          tester,
          InventoryRepository(demo: true),
          category: 'Chemicals',
          width: width,
          scale: scale,
        );
        await _enter(tester, 'quantity', '2');
        await _enter(tester, 'price', '120');
        final rate = tester.widget<TextField>(_input('price'));
        final rateHeight = tester
            .getSize(
              find.descendant(
                of: _field('price'),
                matching: find.byType(TextField),
              ),
            )
            .height;
        await _reveal(tester, _field('total-price'));
        final total = tester.widget<TextField>(_input('total-price'));
        expect(rate.style, CompactRecordControls.value);
        expect(total.style, CompactRecordControls.storeValue(calculated: true));
        expect(total.style?.fontSize, 13);
        expect(
          total.decoration?.contentPadding,
          rate.decoration?.contentPadding,
        );
        expect(total.decoration?.constraints, rate.decoration?.constraints);
        expect(
          total.decoration?.fillColor,
          CompactRecordControls.storeCalculatedFill,
        );
        expect(
          total.decoration?.enabledBorder?.borderSide.color,
          CompactRecordControls.storeCalculatedLine,
        );
        expect(rate.decoration?.fillColor, Colors.white);
        expect(
          tester
              .getSize(
                find.descendant(
                  of: _field('total-price'),
                  matching: find.byType(TextField),
                ),
              )
              .height,
          rateHeight,
        );
        expect(
          tester.widget<Text>(find.text('Total Purchase Price')).style,
          CompactRecordControls.label,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  if (const bool.fromEnvironment('BLUETRACE_CAPTURE_STORE_UNIT_PRICES')) {
    testWidgets('capture implemented automatic Store price fields', (
      tester,
    ) async {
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

      Future<void> capture(GlobalKey boundary, String filename) async {
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await _reveal(tester, _field('total-price'));
        final scroll = tester.state<ScrollableState>(
          find
              .byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              )
              .last,
        );
        scroll.position.jumpTo(
          (scroll.position.pixels - 20)
              .clamp(
                scroll.position.minScrollExtent,
                scroll.position.maxScrollExtent,
              )
              .toDouble(),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final picture =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await picture.toByteData(
            format: ui.ImageByteFormat.png,
          );
          final directory = Directory(
            const String.fromEnvironment(
              'BLUETRACE_STORE_UNIT_PRICE_CAPTURE_DIRECTORY',
              defaultValue: '../../preview/store-unit-price-implemented',
            ),
          )..createSync(recursive: true);
          await File(
            '${directory.path}/$filename.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          picture.dispose();
        });
      }

      final feedBoundary = GlobalKey();
      await _pump(
        tester,
        InventoryRepository(demo: true),
        boundary: feedBoundary,
      );
      await _choose(tester, 'store-brand-', 'Avanthi');
      await _choose(tester, 'Feed number-', '2');
      await _enter(tester, 'quantity', '500');
      await _choose(tester, 'Weight of one bag (kg)-', '25');
      await _enter(tester, 'price', '1550');
      await capture(feedBoundary, 'feed-automatic-total');

      await tester.pumpWidget(const SizedBox());
      final probioticBoundary = GlobalKey();
      await _pump(
        tester,
        InventoryRepository(demo: true),
        category: 'Probiotics',
        boundary: probioticBoundary,
      );
      await _enter(tester, 'name', 'Pond Balance');
      await _enter(tester, 'quantity', '2');
      await _choose(tester, 'Product Package Type-', 'Bottle');
      await _choose(tester, 'Enter in-', 'kg');
      await _enter(tester, 'weight', '0.5');
      await _enter(tester, 'price', '200');
      await capture(probioticBoundary, 'probiotic-automatic-total');
      expect(tester.takeException(), isNull);
    });
  }
}
