import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/compact_record_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'record_form_test_support.dart';
import 'store_record_tabs_test.dart';

Finder field(String id) => find.byKey(ValueKey('inventory-$id'));
Future<void> enter(WidgetTester t, String id, String value) async {
  await revealStore(t, field(id));
  await t.enterText(field(id), value);
  await t.pumpAndSettle();
}

Future<void> select(WidgetTester t, String prefix, String option) async {
  final dropdown = storeDrop(prefix);
  await revealStore(t, dropdown, delta: -180);
  await t.tap(dropdown);
  await t.pumpAndSettle();
  final choice = find.text(option).last;
  await t.ensureVisible(choice);
  await t.pumpAndSettle();
  await t.tap(choice);
  await t.pumpAndSettle();
}

Future<void> save(WidgetTester t) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await t.pumpAndSettle();
  await t.tap(find.widgetWithText(FilledButton, 'Add To Store'));
  await t.pumpAndSettle();
}

void main() {
  setUp(seedRecordPond);
  testWidgets(
    'Feed starts unselected and cannot save until a company is chosen',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await pumpStoreManage(t, repo);
      final company = storeDrop('store-brand-');
      expect(
        t.widget<AquaDropdownFormField<String>>(company).initialValue,
        isNull,
      );
      expect(find.text('Select Feed'), findsOneWidget);
      expect(find.text('Avanthi'), findsNothing);
      expect(
        t
            .widget<AquaDropdownFormField<String>>(storeDrop('Feed number-'))
            .enabled,
        isFalse,
      );
      final bag = find.byType(AquaDropdownFormField<double>);
      await revealStore(t, bag);
      await t.tap(bag);
      await t.pumpAndSettle();
      await t.tap(find.text('25').last);
      await t.pumpAndSettle();
      await enter(t, 'quantity', '10');
      await enter(t, 'price', '1000');
      await save(t);
      await revealStore(t, company, delta: -180);
      expect(t.state<FormFieldState<String>>(company).errorText, 'Select Feed');
      expect(await repo.stock('farm'), isEmpty);
      await select(t, 'store-brand-', 'CP');
      await select(t, 'Feed number-', '7701');
      await save(t);
      expect((await repo.stock('farm')).single.total, 250);
      expect((await repo.stock('farm')).single.data['brand'], 'CP');
      await t.tap(find.text('Open Store record'));
      await t.pumpAndSettle();
      expect(
        t.state<FormFieldState<String>>(storeDrop('store-category-')).value,
        isNull,
      );
      await chooseStoreCategory(t, 'Feed');
      expect(
        t
            .widget<AquaDropdownFormField<String>>(storeDrop('store-brand-'))
            .initialValue,
        isNull,
      );
      expect(find.text('Select Feed'), findsOneWidget);
    },
  );
  for (final category in [
    'Probiotics',
    'Minerals',
    'Chemicals',
    'Supplements',
  ]) {
    for (final unit in ['Kgs', 'Liters']) {
      testWidgets(
        '$category saves $unit with each-package pricing and metadata',
        (t) async {
          final repo = InventoryRepository(demo: true);
          await pumpStoreManage(t, repo, category: category);
          expect(storeInputText(t, field('name')), '');
          expect(find.text('Enter any product name.'), findsNothing);
          await select(t, 'Product Package Type-', 'Bottle');
          expect(find.text('Weight of One Bottle'), findsOneWidget);
          await select(t, 'Enter in-', unit);
          await enter(t, 'name', 'Package balance');
          await enter(t, 'weight', '0.5');
          await enter(t, 'quantity', '20');
          await enter(t, 'price', '100');
          expect(find.text('Price of One Bottle'), findsOneWidget);
          expect(
            find.text('Total Number of Bottles Purchased'),
            findsOneWidget,
          );
          expect(
            find.text(
              'Price for one selected unit. The total is calculated automatically.',
            ),
            findsNothing,
          );
          await revealStore(t, field('total-price'));
          expect(storeInputText(t, field('total-price')), '2000.00');
          final input = t.widget<TextField>(
            find.descendant(
              of: field('total-price'),
              matching: find.byType(TextField),
            ),
          );
          expect(input.readOnly, isTrue);
          await save(t);
          final stock = (await repo.stock('farm')).single;
          expect(stock.remaining, 10);
          expect(stock.unit, unit == 'Kgs' ? 'kg' : 'L');
          expect(stock.packageWeight, .5);
          expect(stock.packageUnit, 'bottles');
          final row = (await repo.stockHistory('farm')).single;
          expect(row.quantity, 10);
          expect(row.purchaseQuantity, 10);
          expect(row.purchaseUnit, unit == 'Kgs' ? 'kg' : 'L');
          expect(row.totalPrice, 2000);
          expect(t.takeException(), isNull);
        },
      );
    }
  }
  testWidgets(
    'every package option updates both labels; manual package saves',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await pumpStoreManage(t, repo, category: 'Chemicals');
      for (final package in [
        'Bottle',
        'Bucket',
        'Box',
        'Packet',
        'Bag',
        'Drum',
        'Can',
      ]) {
        await select(t, 'Product Package Type-', package);
        expect(find.text('Weight of One $package'), findsOneWidget);
        final plural = package == 'Box' ? 'Boxes' : '${package}s';
        expect(find.text('Total Number of $plural Purchased'), findsOneWidget);
        await revealStore(t, field('price'));
        expect(find.text('Price of One $package'), findsOneWidget);
      }
      await select(t, 'Product Package Type-', 'Enter Manually');
      final manual = find.byKey(const ValueKey('store-manual-package'));
      await t.enterText(manual, 'Sachet');
      await t.pumpAndSettle();
      expect(find.text('Weight of One Sachet'), findsOneWidget);
      expect(find.text('Total Number of Sachet Purchased'), findsOneWidget);
      await enter(t, 'name', 'Custom package');
      await enter(t, 'weight', '0.5');
      await select(t, 'Enter in-', 'Kgs');
      await enter(t, 'quantity', '10');
      await enter(t, 'price', '100');
      await save(t);
      expect((await repo.stock('farm')).single.packageUnit, 'Sachet');
      expect((await repo.stock('farm')).single.remaining, 5);
      expect((await repo.stockHistory('farm')).single.totalPrice, 1000);
    },
  );
  testWidgets('Feed counts manually numbered bags after selecting bag weight', (
    t,
  ) async {
    final repo = InventoryRepository(demo: true);
    await pumpStoreManage(t, repo);
    expect(find.text('Select Feed'), findsOneWidget);
    await revealStore(t, field('quantity'));
    expect(storeInputText(t, field('quantity')), isEmpty);
    expect(find.text('Total Quantity Purchased'), findsNothing);
    expect(find.text('Number of Feed Bags Purchased'), findsOneWidget);
    await select(t, 'store-brand-', 'Avanthi');
    await select(t, 'Feed number-', 'Enter Manually');
    final code = find.byKey(const ValueKey('store-manual-feed-number'));
    await t.enterText(code, '9-Special');
    await t.pumpAndSettle();
    expect(
      find.text('Number of Avanthi 9-Special Bags Purchased'),
      findsOneWidget,
    );
    await enter(t, 'quantity', '40');
    final quantity = t.widget<TextField>(
      find.descendant(of: field('quantity'), matching: find.byType(TextField)),
    );
    expect(quantity.decoration?.hintText, '10');
    expect(
      find.descendant(of: field('quantity'), matching: find.text('Kgs')),
      findsNothing,
    );
    expect(storeDrop('Enter in-'), findsNothing);
    final bag = find.byWidgetPredicate(
      (w) => w is AquaDropdownFormField<double>,
    );
    await revealStore(t, bag);
    await t.tap(bag);
    await t.pumpAndSettle();
    await t.tap(find.text('25').last);
    await t.pumpAndSettle();
    await revealStore(t, field('quantity'));
    expect(t.getRect(bag).bottom, lessThan(t.getRect(field('quantity')).top));
    await enter(t, 'price', '1550');
    await revealStore(t, field('total-price'));
    expect(storeInputText(t, field('total-price')), '62000.00');
    await save(t);
    final stock = (await repo.stock('farm')).single;
    expect(stock.feedCode, '9-Special');
    expect(stock.remaining, 1000);
    final row = (await repo.stockHistory('farm')).single;
    expect(row.purchaseQuantity, 40);
    expect(row.purchaseUnit, 'bags');
    expect(row.totalPrice, 62000);
  });
  testWidgets('Feed bag label follows company and selected feed number', (
    t,
  ) async {
    await pumpStoreManage(t, InventoryRepository(demo: true));
    await select(t, 'store-brand-', 'CP');
    await select(t, 'Feed number-', '7703-S');
    await revealStore(t, field('quantity'));
    expect(find.text('Number of CP 7703-S Bags Purchased'), findsOneWidget);
    await select(t, 'store-brand-', 'Devi');
    await revealStore(t, field('quantity'));
    expect(find.text('Number of Devi Bags Purchased'), findsOneWidget);
    expect(find.textContaining('7703-S Bags Purchased'), findsNothing);
    await select(t, 'Feed number-', '4S');
    await revealStore(t, field('quantity'));
    expect(find.text('Number of Devi 4S Bags Purchased'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'fractional packages retain exact price and rounded liter stock',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await pumpStoreManage(t, repo, category: 'Supplements');
      await select(t, 'Product Package Type-', 'Can');
      await select(t, 'Enter in-', 'Liters');
      await enter(t, 'name', 'Precise liquid');
      await enter(t, 'weight', '0.333');
      await enter(t, 'quantity', '20.125');
      await enter(t, 'price', '100.25');
      await revealStore(t, field('total-price'));
      expect(storeInputText(t, field('total-price')), '2017.53');
      await save(t);
      final stock = (await repo.stock('farm')).single;
      expect(stock.unit, 'L');
      expect(stock.remaining, 6.702);
      expect(stock.packageUnit, 'cans');
      expect((await repo.stockHistory('farm')).single.totalPrice, 2017.53);
    },
  );
  for (final example in [
    (quantity: '0.001', weight: '0.001', error: 'must be at least 0.001'),
    (quantity: '999999999', weight: '2', error: 'must not exceed 999999999'),
  ]) {
    testWidgets('invalid converted stock is rejected for $example', (t) async {
      final repo = InventoryRepository(demo: true);
      await pumpStoreManage(t, repo, category: 'Chemicals');
      await select(t, 'Product Package Type-', 'Bottle');
      await select(t, 'Enter in-', 'Kgs');
      await enter(t, 'name', 'Invalid stock');
      await enter(t, 'weight', example.weight);
      await enter(t, 'quantity', example.quantity);
      await enter(t, 'price', '1');
      await save(t);
      expect(find.textContaining(example.error), findsOneWidget);
      expect(await repo.stockHistory('farm'), isEmpty);
      expect(t.takeException(), isNull);
    });
  }
  for (final size in [(390.0, 1.0), (320.0, 1.5)]) {
    testWidgets('current Store styles and field widths retained at $size', (
      t,
    ) async {
      await pumpStoreManage(
        t,
        InventoryRepository(demo: true),
        category: 'Minerals',
        width: size.$1,
        scale: size.$2,
      );
      final product = t.widget<TextField>(
        find.descendant(of: field('name'), matching: find.byType(TextField)),
      );
      expect(product.style, CompactRecordControls.value);
      expect(
        product.decoration?.contentPadding,
        CompactRecordControls.storeInput('').contentPadding,
      );
      expect(t.getSize(field('name')).width, size.$1 - 32);
      expect(
        t.widget<Text>(find.text('Product Name')).style,
        CompactRecordControls.label,
      );
      expect(
        t.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor,
        isNull,
      );
      expect(
        Theme.of(t.element(field('name'))).scaffoldBackgroundColor,
        AquaColors.background,
      );
      await revealStore(t, field('weight'));
      expect(
        t
            .widget<TextField>(
              find.descendant(
                of: field('weight'),
                matching: find.byType(TextField),
              ),
            )
            .decoration
            ?.hintText,
        '0.5',
      );
      await revealStore(t, field('quantity'));
      expect(
        t
            .widget<TextField>(
              find.descendant(
                of: field('quantity'),
                matching: find.byType(TextField),
              ),
            )
            .decoration
            ?.hintText,
        '10',
      );
      await save(t);
      expect(
        await InventoryRepository(demo: true).stockHistory('farm'),
        isEmpty,
      );
      expect(t.takeException(), isNull);
    });
  }
  test(
    'manual codes and package metadata round trip with edit validation',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repo = InventoryRepository(demo: true);
      final date = DateTime.now();
      final p = InventoryPurchase(
        farmId: 'farm',
        category: 'Supplements',
        name: 'Liquid package',
        quantity: 25,
        unit: 'L',
        packageWeight: 5,
        packageUnit: 'cans',
        price: 2500,
        recordDate: date,
      );
      await repo.purchase(p, 'liquid-package');
      final entries = await repo.editHistory('farm');
      final entry = entries.single;
      await repo.editPurchase(
        farmId: 'farm',
        receiptId: entry.id,
        quantity: 30,
        unit: 'L',
        totalCost: null,
        replacementProduct: InventoryPurchase(
          farmId: 'farm',
          category: 'Supplements',
          name: 'Renamed liquid package',
          quantity: 30,
          unit: 'L',
          packageWeight: 5,
          packageUnit: 'cans',
          price: 3000,
          recordDate: date,
        ),
        recordDate: entry.recordDate!,
        expectedRevision: entry.revision,
        request: 'liquid-edit',
      );
      final item = (await repo.stock(
        'farm',
      )).singleWhere((e) => e.remaining > 0);
      expect(item.unit, 'L');
      expect(item.remaining, 30);
      expect(item.packageUnit, 'cans');
    },
  );
}
