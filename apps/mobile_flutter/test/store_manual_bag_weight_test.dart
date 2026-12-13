import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'record_form_test_support.dart';
import 'store_purchase_package_form_test.dart' show enter, field, save, select;
import 'store_record_tabs_test.dart';
import 'store_repeat_purchase_form_test.dart' show chooseMode;

Finder bagDropdown() => find.byType(AquaDropdownFormField<double>);
Finder manualBag() => find.byKey(const ValueKey('store-manual-bag-weight'));

Future<void> enterManualWeight(WidgetTester t, String value) async {
  await revealStore(t, bagDropdown());
  await t.tap(bagDropdown());
  await t.pumpAndSettle();
  await t.tap(find.text('Enter Manually').last);
  await t.pumpAndSettle();
  await t.enterText(manualBag(), value);
  await t.pumpAndSettle();
}

void main() {
  setUp(seedRecordPond);

  testWidgets(
    'custom decimal bag weight saves correct stock and purchase cost',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await pumpStoreManage(t, repo);
      await select(t, 'store-brand-', 'Avanthi');
      await select(t, 'Feed number-', '1');
      await enterManualWeight(t, '12.5');
      final text = t.widget<TextField>(
        find.descendant(of: manualBag(), matching: find.byType(TextField)),
      );
      expect(text.focusNode!.hasFocus, isTrue);
      expect(text.style!.fontSize, 13);
      expect(text.decoration!.suffixText, 'Kgs');
      await enter(t, 'quantity', '20');
      await enter(t, 'price', '1000');
      await revealStore(t, field('total-price'));
      expect(storeInputText(t, field('total-price')), '20000.00');
      await save(t);
      final product = (await repo.stock('farm')).single;
      expect(product.remaining, 250);
      expect(product.packageWeight, 12.5);
      expect(product.packageUnit, 'bags');
      expect((await repo.stockHistory('farm')).single.totalPrice, 20000);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'manual bag entry rejects invalid values and returns to preset choices',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await pumpStoreManage(t, repo);
      await select(t, 'store-brand-', 'CP');
      await select(t, 'Feed number-', '7701');
      await enterManualWeight(t, '');
      await enter(t, 'quantity', '4');
      await enter(t, 'price', '100');
      for (final raw in [
        '',
        '0',
        '-1',
        'NaN',
        'Infinity',
        '1000000000',
        '12.3456',
      ]) {
        await revealStore(t, manualBag(), delta: -180);
        await t.enterText(manualBag(), raw);
        await t.pumpAndSettle();
        await save(t);
        await revealStore(t, manualBag(), delta: -180);
        expect(
          t.state<FormFieldState<String>>(manualBag()).errorText,
          isNotNull,
        );
        expect(await repo.stock('farm'), isEmpty);
      }
      await t.tap(
        find.descendant(
          of: manualBag(),
          matching: find.byTooltip('Choose from list'),
        ),
      );
      await t.pumpAndSettle();
      expect(manualBag(), findsNothing);
      expect(
        t.widget<AquaDropdownFormField<double>>(bagDropdown()).initialValue,
        isNull,
      );
      await t.tap(bagDropdown());
      await t.pumpAndSettle();
      for (final value in ['10', '15', '20', '25', 'Enter Manually']) {
        expect(find.text(value), findsWidgets);
      }
      await t.tap(find.text('25').last);
      await t.pumpAndSettle();
      await enter(t, 'price', '100');
      await save(t);
      expect((await repo.stock('farm')).single.remaining, 100);
    },
  );

  testWidgets(
    'Existing Feed keeps its editable custom weight across mode switches',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Feed',
          name: 'Avanti',
          brand: 'Avanti',
          feedCode: '1',
          quantity: 2,
          unit: 'bags',
          packageWeight: 12.5,
          packageUnit: 'bags',
          price: 1000,
          recordDate: DateTime(2026, 10, 24),
        ),
        'custom-old',
      );
      await pumpStoreManage(t, repo);
      await chooseMode(t, 'Feed', true);
      await select(t, 'store-existing-feed-brand-', 'Avanthi');
      await select(t, 'Feed number-', '1');
      await revealStore(t, bagDropdown());
      expect(
        t.widget<AquaDropdownFormField<double>>(bagDropdown()).initialValue,
        12.5,
      );
      expect(
        t.widget<AquaDropdownFormField<double>>(bagDropdown()).onChanged,
        isNotNull,
      );
      await enter(t, 'quantity', '4');
      await chooseMode(t, 'Feed', false);
      await chooseMode(t, 'Feed', true);
      await revealStore(t, bagDropdown());
      expect(
        t.widget<AquaDropdownFormField<double>>(bagDropdown()).initialValue,
        12.5,
      );
      expect(
        t.widget<AquaDropdownFormField<double>>(bagDropdown()).onChanged,
        isNotNull,
      );
      await save(t);
      final products = await repo.stock('farm');
      expect(products, hasLength(1));
      expect(products.single.packageWeight, 12.5);
      expect(products.single.remaining, 75);
    },
  );
}
