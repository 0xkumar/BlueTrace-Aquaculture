import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_product_name.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'record_form_test_support.dart';
import 'store_purchase_package_form_test.dart' show enter, field, save, select;
import 'store_record_tabs_test.dart';
import 'store_repeat_purchase_form_test.dart'
    show seedRepeatProduct, chooseMode;

InventoryPurchase feedPurchase({
  String brand = 'Avanti',
  String code = '1',
  double weight = 25,
  String farm = 'farm',
}) => InventoryPurchase(
  farmId: farm,
  category: 'Feed',
  name: brand,
  brand: brand,
  feedCode: code,
  recordDate: DateTime(2026, 10, 24),
  quantity: 10,
  unit: 'bags',
  packageWeight: weight,
  packageUnit: 'bags',
  price: 1500,
);

void main() {
  setUp(seedRecordPond);
  test('product matching ignores case and repeated whitespace', () {
    expect(storeProductNameKey('  Aqua  BOOST\tPlus '), 'aqua boost plus');
  });

  test(
    'same name supports distinct category, packaging, size and measurement',
    () async {
      final repo = InventoryRepository(demo: true);
      await seedRepeatProduct(repo, 'Probiotics', name: 'Aqua Boost');
      for (final variant in [
        ('Minerals', 'kg', .5, 'bottles'),
        ('Probiotics', 'kg', 1.0, 'bottles'),
        ('Probiotics', 'kg', .5, 'packets'),
        ('Probiotics', 'L', .5, 'bottles'),
      ]) {
        await seedRepeatProduct(
          repo,
          variant.$1,
          name: ' aqua   BOOST ',
          unit: variant.$2,
          weight: variant.$3,
          package: variant.$4,
          request: variant.toString(),
        );
      }
      await seedRepeatProduct(
        repo,
        'Probiotics',
        name: 'aqua  boost',
        request: 'repeat',
      );
      expect(await repo.stock('farm'), hasLength(5));
      expect(await repo.stockHistory('farm'), hasLength(6));
      await seedRepeatProduct(
        repo,
        'Minerals',
        name: 'Aqua Boost',
        farm: 'another',
        request: 'another',
      );
      expect(await repo.stock('another'), hasLength(1));
    },
  );

  test('feed bag size distinguishes company and code variants', () async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(feedPurchase(), 'feed');
    await repo.purchase(feedPurchase(weight: 20), 'variant');
    await repo.purchase(feedPurchase(brand: 'CP'), 'cp');
    await repo.purchase(feedPurchase(code: '3SP'), '3sp');
    await repo.purchase(feedPurchase(), 'repeat');
    expect(await repo.stock('farm'), hasLength(4));
    expect(await repo.stockHistory('farm'), hasLength(5));
  });

  for (final layout in [(390.0, 1.0), (320.0, 1.5)]) {
    testWidgets('feed name does not silently choose a pack at ${layout.$1}', (
      t,
    ) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(feedPurchase(), 'feed');
      await repo.purchase(feedPurchase(weight: 20), 'variant');
      await pumpStoreManage(t, repo, width: layout.$1, scale: layout.$2);
      await select(t, 'store-brand-', 'Avanthi');
      await select(t, 'Feed number-', '1');
      final bag = find.byType(AquaDropdownFormField<double>);
      await revealStore(t, bag);
      expect(t.widget<AquaDropdownFormField<double>>(bag).initialValue, isNull);
      expect(t.widget<AquaDropdownFormField<double>>(bag).onChanged, isNotNull);
      await t.tap(bag);
      await t.pumpAndSettle();
      await t.tap(find.text('20').last);
      await t.pumpAndSettle();
      await enter(t, 'quantity', '2');
      await enter(t, 'price', '1600');
      await save(t);
      expect(await repo.stock('farm'), hasLength(2));
      expect((await repo.stockHistory('farm')).first.totalPrice, 3200);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('typing an existing name leaves packaging open for entry', (
    t,
  ) async {
    final repo = InventoryRepository(demo: true);
    await seedRepeatProduct(repo, 'Probiotics', name: 'Aqua Boost');
    await pumpStoreManage(t, repo, category: 'Probiotics');
    await enter(t, 'name', 'aqua   BOOST');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await revealStore(t, field('weight'));
    expect(t.widget<TextFormField>(field('weight')).enabled, isTrue);
    expect(storeInputText(t, field('weight')), isEmpty);
    expect(await repo.stockHistory('farm'), hasLength(1));
  });

  testWidgets(
    'existing feed with several packs requires an explicit saved pack choice',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(feedPurchase(), 'large');
      await repo.purchase(feedPurchase(weight: 20), 'small');
      await pumpStoreManage(t, repo);
      await chooseMode(t, 'Feed', true);
      await select(t, 'store-existing-feed-brand-', 'Avanthi');
      await select(t, 'Feed number-', '1');
      final packs = find.byKey(const ValueKey('store-feed-pack-variant'));
      await revealStore(t, packs);
      final pack = t.widget<AquaDropdownFormField<String>>(packs);
      expect(pack.initialValue, isNull);
      expect(pack.items, hasLength(2));
      final label =
          (pack.items
                      .singleWhere(
                        (item) => (item.child as Text).data!.contains('20 Kgs'),
                      )
                      .child
                  as Text)
              .data!;
      await t.tap(packs);
      await t.pumpAndSettle();
      await t.tap(find.text(label).last);
      await t.pumpAndSettle();
      final bag = find.byType(AquaDropdownFormField<double>);
      await revealStore(t, bag);
      expect(t.widget<AquaDropdownFormField<double>>(bag).initialValue, 20);
      await enter(t, 'quantity', '2');
      await enter(t, 'price', '1600');
      await save(t);
      expect(await repo.stock('farm'), hasLength(2));
      final receipt = (await repo.stockHistory('farm')).first;
      expect(receipt.packageWeight, 20);
      expect(receipt.quantity, 40);
      expect(t.takeException(), isNull);
    },
  );
}
