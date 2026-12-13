import 'dart:async';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_repeat_purchase.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/store_product_entry_choice.dart';
import 'package:aqualedger_mobile/features/farmer/compact_record_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'record_form_test_support.dart';
import 'store_purchase_package_form_test.dart' show enter, field, save, select;
import 'store_record_tabs_test.dart';

Future<void> chooseMode(WidgetTester t, String category, bool existing) async {
  final choice = find.byKey(ValueKey('store-product-mode-$category-$existing'));
  await revealStore(t, choice, delta: -180);
  await t.tap(choice);
  await t.pumpAndSettle();
}

Future<void> chooseExisting(
  WidgetTester t,
  String category, {
  int index = 0,
}) async {
  final dropdown = storeDrop('store-existing-product-$category-');
  await revealStore(t, dropdown, delta: -180);
  final option = t.widget<AquaDropdownFormField<String>>(dropdown).items[index];
  await t.tap(dropdown);
  await t.pumpAndSettle();
  await t.tap(find.text((option.child as Text).data!).last);
  await t.pumpAndSettle();
}

Future<void> seedRepeatProduct(
  InventoryRepository repo,
  String category, {
  String farm = 'farm',
  String name = 'X',
  String unit = 'kg',
  double weight = .5,
  double cost = 2000,
  String package = 'bottles',
  String request = 'prior',
  DateTime? date,
}) => repo.purchase(
  InventoryPurchase(
    farmId: farm,
    category: category,
    name: name,
    quantity: 10,
    unit: unit,
    packageWeight: weight,
    packageUnit: package,
    price: cost,
    recordDate: date ?? DateTime(2026, 10, 24),
  ),
  request,
);

class RepeatHistoryRepository extends InventoryRepository {
  RepeatHistoryRepository() : super(demo: true);
  int calls = 0;
  bool fail = false;
  Completer<List<StoreStockAddition>>? pending;

  @override
  Future<List<StoreStockAddition>> stockHistory(String farm) {
    calls++;
    if (fail) return Future.error(StateError('connection unavailable'));
    return pending?.future ?? super.stockHistory(farm);
  }
}

void main() {
  setUp(seedRecordPond);

  for (final category in [
    'Feed',
    'Probiotics',
    'Minerals',
    'Chemicals',
    'Supplements',
  ]) {
    testWidgets(
      '$category selects Existing and hides the form after an empty-category tap',
      (t) async {
        final repo = RepeatHistoryRepository();
        await seedRepeatProduct(
          repo,
          category == 'Feed' ? 'Minerals' : 'Chemicals',
          farm: 'other',
          request: 'other-farm',
        );
        await pumpStoreManage(t, repo, category: category);
        expect(repo.calls, 0);
        expect(find.text('Add New Product'), findsOneWidget);
        expect(find.text('Add Existing Product'), findsOneWidget);
        final notice = 'No Existing $category in the Store.';
        expect(find.text(notice), findsNothing);
        if (category == 'Feed') {
          await select(t, 'store-brand-', 'CP');
        } else {
          await enter(t, 'name', 'Draft $category');
        }
        await chooseMode(t, category, true);
        expect(find.text(notice), findsOneWidget);
        expect(
          t.widget<Text>(find.text(notice)).style?.color,
          AquaColors.danger,
        );
        expect(
          t
              .widget<StoreProductEntryChoice>(
                find.byType(StoreProductEntryChoice),
              )
              .existing,
          isTrue,
        );
        expect(find.byKey(ValueKey('store-date-$category')), findsOneWidget);
        expect(find.byType(TextFormField), findsNothing);
        expect(storeDrop('store-category-'), findsOneWidget);
        expect(find.byType(AquaDropdownFormField<String>), findsOneWidget);
        expect(find.byType(AquaDropdownFormField<double>), findsNothing);
        expect(find.widgetWithText(FilledButton, 'Add To Store'), findsNothing);
        await chooseMode(t, category, true);
        expect(find.text(notice), findsOneWidget);
        await chooseMode(t, category, false);
        expect(find.text(notice), findsNothing);
        expect(
          find.widgetWithText(FilledButton, 'Add To Store'),
          findsOneWidget,
        );
        if (category == 'Feed') {
          expect(
            t
                .widget<AquaDropdownFormField<String>>(
                  storeDrop('store-brand-'),
                )
                .initialValue,
            'CP',
          );
        } else {
          expect(storeInputText(t, field('name')), 'Draft $category');
        }
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Store reference hints are lighter while entered values retain their normal color',
    (t) async {
      await pumpStoreManage(
        t,
        InventoryRepository(demo: true),
        category: 'Probiotics',
      );
      final input = t.widget<TextField>(
        find.descendant(of: field('name'), matching: find.byType(TextField)),
      );
      expect(
        input.decoration!.hintStyle!.color!.computeLuminance(),
        greaterThan(AquaColors.muted.computeLuminance()),
      );
      expect(input.style!.color, AquaColors.ink);
      expect(input.decoration!.fillColor, Colors.white);
      expect(
        input.decoration!.enabledBorder!.borderSide,
        const BorderSide(color: CompactRecordControls.storeOutline),
      );
      expect(input.decoration!.focusedBorder!.borderSide.width, 2);
      expect(
        CompactRecordControls.input('Other form').hintStyle!.color,
        AquaColors.muted,
      );
      final package = t.widget<AquaDropdownFormField<String>>(
        storeDrop('Product Package Type-'),
      );
      expect(
        (package.hint as Text).style!.color,
        CompactRecordControls.storeHint.color,
      );
      expect(package.style!.color, AquaColors.ink);
    },
  );

  for (final category in [
    'Probiotics',
    'Minerals',
    'Chemicals',
    'Supplements',
  ]) {
    testWidgets('$category fills saved details and permits pack variants', (
      t,
    ) async {
      final repo = InventoryRepository(demo: true);
      final unit = category == 'Chemicals' ? 'L' : 'kg';
      await seedRepeatProduct(
        repo,
        category,
        cost: 1000,
        unit: unit,
        request: 'old',
      );
      await seedRepeatProduct(
        repo,
        category,
        unit: unit,
        request: 'latest',
        date: DateTime(2026, 11, 23),
      );
      await seedRepeatProduct(
        repo,
        category,
        farm: 'other',
        name: 'Other farm',
        request: 'other',
      );
      final oldRows = await repo.stockHistory('farm');
      await pumpStoreManage(t, repo, category: category);
      String dateText() => t
          .widget<Text>(
            find.descendant(
              of: find.byKey(ValueKey('store-date-$category')),
              matching: find.byType(Text),
            ),
          )
          .data!;
      final dateBefore = dateText();
      await chooseMode(t, category, true);
      final dropdown = storeDrop('store-existing-product-$category-');
      expect(
        t.widget<AquaDropdownFormField<String>>(dropdown).items,
        hasLength(1),
      );
      await chooseExisting(t, category);
      expect(find.text('Product Package Type'), findsOneWidget);
      expect(find.text('Weight of One Bottle'), findsOneWidget);
      expect(find.text('Total Number of Bottles Purchased'), findsOneWidget);
      await revealStore(t, field('weight'));
      expect(storeInputText(t, field('weight')), '0.5');
      await revealStore(t, field('quantity'));
      expect(storeInputText(t, field('quantity')), isEmpty);
      await revealStore(t, field('price'));
      expect(storeInputText(t, field('price')), '100.00');
      await revealStore(
        t,
        find.byKey(ValueKey('store-date-$category')),
        delta: -180,
      );
      expect(dateText(), dateBefore);
      await enter(t, 'quantity', '3');
      expect(t.widget<TextFormField>(field('weight')).enabled, isTrue);
      expect(
        t
            .widget<AquaDropdownFormField<String>>(
              storeDrop('Product Package Type-'),
            )
            .onChanged,
        isNotNull,
      );
      expect(
        t
            .widget<AquaDropdownFormField<String>>(storeDrop('Enter in-'))
            .onChanged,
        isNotNull,
      );
      await enter(t, 'price', '120');
      await revealStore(t, field('total-price'));
      expect(storeInputText(t, field('total-price')), '360.00');
      final total = t.widget<TextField>(
        find.descendant(
          of: field('total-price'),
          matching: find.byType(TextField),
        ),
      );
      expect(total.readOnly, isTrue);
      expect(
        total.decoration!.fillColor,
        CompactRecordControls.storeCalculatedFill,
      );
      expect(find.text('Calculated'), findsOneWidget);
      await save(t);
      final rows = await repo.stockHistory('farm');
      expect(rows, hasLength(3));
      final added = rows.singleWhere(
        (r) => !oldRows.any((old) => old.id == r.id),
      );
      expect(added.quantity, 1.5);
      expect(added.packageWeight, .5);
      expect(added.packageUnit, 'bottles');
      expect(added.unit, unit);
      expect(added.totalPrice, 360);
      for (final old in oldRows) {
        final same = rows.singleWhere((r) => r.id == old.id);
        expect(same.quantity, old.quantity);
        expect(same.totalPrice, old.totalPrice);
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
    'zero-stock products and distinctly named products remain selectable',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await seedRepeatProduct(repo, 'Probiotics');
      final item = (await repo.stock('farm')).single;
      await repo.removeStock(
        farmId: 'farm',
        productId: item.id,
        quantity: 10,
        unit: 'kg',
        request: 'empty',
      );
      await seedRepeatProduct(
        repo,
        'Probiotics',
        name: 'X Large',
        weight: 1,
        cost: 1800,
        request: 'large',
      );
      await pumpStoreManage(t, repo, category: 'Probiotics');
      await chooseMode(t, 'Probiotics', true);
      final choices = t
          .widget<AquaDropdownFormField<String>>(
            storeDrop('store-existing-product-Probiotics-'),
          )
          .items;
      expect(choices, hasLength(2));
      expect(
        choices.map((c) => (c.child as Text).data),
        containsAll(['X · 0.5 Kgs · Bottle', 'X Large · 1 Kgs · Bottle']),
      );
      await select(
        t,
        'store-existing-product-Probiotics-',
        'X · 0.5 Kgs · Bottle',
      );
      await enter(t, 'quantity', '2');
      await save(t);
      expect(
        (await repo.stock(
          'farm',
        )).singleWhere((p) => p.packageWeight == .5).remaining,
        1,
      );
    },
  );

  testWidgets(
    'Feed fills only after company and number; saved bag weight and price remain editable',
    (t) async {
      final repo = InventoryRepository(demo: true);
      for (final data in [
        ('old', 20.0, 1500.0, '1'),
        ('latest', 20.0, 1700.0, '1'),
        ('manual', 15.0, 1800.0, '9-Special'),
      ]) {
        await repo.purchase(
          InventoryPurchase(
            farmId: 'farm',
            category: 'Feed',
            name: 'Avanti',
            brand: 'Avanti',
            feedCode: data.$4,
            quantity: 10,
            unit: 'bags',
            packageWeight: data.$2,
            packageUnit: 'bags',
            price: data.$3,
            recordDate: data.$1 == 'old'
                ? DateTime(2026, 10, 24)
                : DateTime(2026, 11, 23),
          ),
          data.$1,
        );
      }
      await pumpStoreManage(t, repo);
      await chooseMode(t, 'Feed', true);
      await select(t, 'store-existing-feed-brand-', 'Avanthi');
      final bag = find.byType(AquaDropdownFormField<double>);
      await revealStore(t, bag);
      expect(t.widget<AquaDropdownFormField<double>>(bag).initialValue, isNull);
      await revealStore(t, field('price'));
      expect(storeInputText(t, field('price')), isEmpty);
      await select(t, 'Feed number-', '1');
      await revealStore(t, bag);
      expect(t.widget<AquaDropdownFormField<double>>(bag).initialValue, 20);
      expect(t.widget<AquaDropdownFormField<double>>(bag).onChanged, isNotNull);
      await revealStore(t, field('quantity'));
      expect(storeInputText(t, field('quantity')), isEmpty);
      await revealStore(t, field('price'));
      expect(storeInputText(t, field('price')), '1700.00');
      await select(t, 'Feed number-', '9-Special');
      await revealStore(t, field('price'));
      expect(storeInputText(t, field('price')), '1800.00');
      await enter(t, 'quantity', '4');
      await enter(t, 'price', '1900');
      await save(t);
      final rows = await repo.stockHistory('farm');
      expect(rows, hasLength(4));
      expect(rows.first.totalPrice, 7600);
      expect(rows.first.quantity, 60);
    },
  );

  testWidgets(
    'radio switches preserve each draft and choosing another product clears quantity',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await seedRepeatProduct(repo, 'Probiotics');
      await seedRepeatProduct(repo, 'Probiotics', name: 'Y', request: 'y');
      await pumpStoreManage(t, repo, category: 'Probiotics');
      await enter(t, 'name', 'My new product');
      await chooseMode(t, 'Probiotics', true);
      await chooseExisting(t, 'Probiotics');
      await enter(t, 'quantity', '7');
      await enter(t, 'price', '130');
      await chooseMode(t, 'Probiotics', false);
      expect(storeInputText(t, field('name')), 'My new product');
      await chooseMode(t, 'Probiotics', true);
      await revealStore(t, field('quantity'));
      expect(storeInputText(t, field('quantity')), '7');
      await revealStore(t, field('price'));
      expect(storeInputText(t, field('price')), '130');
      await chooseExisting(t, 'Probiotics', index: 1);
      await revealStore(t, field('quantity'));
      expect(storeInputText(t, field('quantity')), isEmpty);
    },
  );

  testWidgets(
    'pending or failed lookups never report an empty category and can be cancelled or retried',
    (t) async {
      final repo = RepeatHistoryRepository()..pending = Completer();
      await pumpStoreManage(t, repo, category: 'Probiotics');
      await t.tap(
        find.byKey(const ValueKey('store-product-mode-Probiotics-true')),
      );
      await t.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(
        t
            .widget<StoreProductEntryChoice>(
              find.byType(StoreProductEntryChoice),
            )
            .existing,
        isTrue,
      );
      expect(find.widgetWithText(FilledButton, 'Add To Store'), findsNothing);
      expect(
        find.byKey(const ValueKey('store-product-mode-empty-Probiotics')),
        findsNothing,
      );
      await t.tap(
        find.byKey(const ValueKey('store-product-mode-Probiotics-false')),
      );
      await t.pumpAndSettle();
      repo.pending!.complete([]);
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('store-product-mode-empty-Probiotics')),
        findsNothing,
      );
      repo.pending = null;
      repo.fail = true;
      final container = ProviderScope.containerOf(
        t.element(find.byType(StoreProductEntryChoice)),
      );
      container.invalidate(storeStockHistoryProvider('farm'));
      await chooseMode(t, 'Probiotics', true);
      expect(find.text('Retry previous products'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('store-product-mode-empty-Probiotics')),
        findsNothing,
      );
      repo.fail = false;
      container.invalidate(storeStockHistoryProvider('farm'));
      await t.tap(find.text('Retry previous products'));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('store-product-mode-empty-Probiotics')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );

  for (final category in ['PL Purchase', 'Other']) {
    testWidgets('$category has consistent product choice placement', (t) async {
      await pumpStoreManage(
        t,
        InventoryRepository(demo: true),
        category: category,
      );
      expect(find.byType(StoreProductEntryChoice), findsOneWidget);
      expect(
        t
            .widget<StoreProductEntryChoice>(
              find.byType(StoreProductEntryChoice),
            )
            .enabled,
        category != 'PL Purchase',
      );
    });
  }

  test(
    'last purchase follows purchase date rather than insertion order, preserving unknown prices',
    () {
      StoreStockAddition row(
        String id,
        String date,
        String added,
        num? price,
      ) => StoreStockAddition({
        'id': id,
        'product_id': 'p',
        'category': 'Probiotics',
        'name': 'X',
        'unit': 'kg',
        'quantity': 10,
        'package_weight': .5,
        'package_unit': 'bottles',
        'record_date': date,
        'received_at': added,
        'total_cost': price,
      });
      final choices = storeRepeatPurchases([
        row('newest', '2026-11-23', '2026-11-23T00:00:00Z', null),
        row('backdated', '2026-10-24', '2026-11-24T00:00:00Z', 2000),
      ], 'Probiotics');
      expect(choices.single.receipt.id, 'newest');
      expect(choices.single.packagePrice, isEmpty);
    },
  );
}
