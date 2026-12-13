import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/store_pl_purchase_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'record_form_test_support.dart';
import 'store_purchase_package_form_test.dart' show enter, field, save;
import 'store_record_tabs_test.dart';
import 'store_repeat_purchase_form_test.dart'
    show chooseMode, chooseExisting, seedRepeatProduct;

Future<void> saveEdit(WidgetTester t, {bool pl = false}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await t.pumpAndSettle();
  await t.tap(
    find.byKey(ValueKey(pl ? 'store-pl-save' : 'save-purchase-edit')),
  );
  await t.pumpAndSettle();
}

Future<void> enterPlEdit(WidgetTester t, String id, String value) async {
  final input = find.byKey(ValueKey('store-pl-$id'));
  if (input.evaluate().isEmpty) {
    await revealStore(
      t,
      find.byKey(const ValueKey('store-pl-date')),
      delta: -180,
    );
  }
  await revealStore(t, input);
  await t.enterText(input, value);
  await t.pumpAndSettle();
}

void main() {
  setUp(seedRecordPond);

  for (final category in [
    'Probiotics',
    'Minerals',
    'Chemicals',
    'Supplements',
  ]) {
    testWidgets(
      '$category history edits use the same package form as additions',
      (t) async {
        final repo = InventoryRepository(demo: true);
        await seedRepeatProduct(
          repo,
          category,
          unit: 'L',
          weight: .5,
          cost: 2000,
        );
        final entry = (await repo.editHistory('farm')).single;
        await pumpStoreManage(t, repo, category: category, editingEntry: entry);
        expect(find.byType(InventoryManageItemScreen), findsOneWidget);
        expect(find.byType(TabBar), findsNothing);
        expect(storeDrop('store-category-'), findsOneWidget);
        expect(find.text('Product Package Type'), findsOneWidget);
        expect(find.text('Weight of One Bottle'), findsOneWidget);
        expect(find.text('Total Number of Bottles Purchased'), findsOneWidget);
        expect(t.widget<TextFormField>(field('name')).enabled, isTrue);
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
        expect(
          t
              .widget<OutlinedButton>(
                find.byKey(ValueKey('store-date-$category')),
              )
              .onPressed,
          isNotNull,
        );
        await revealStore(t, field('quantity'));
        expect(storeInputText(t, field('quantity')), '20');
        await revealStore(t, field('price'));
        expect(storeInputText(t, field('price')), '100.00');
        await enter(t, 'price', '120');
        await saveEdit(t);
        final saved = (await repo.stockHistory('farm')).single;
        expect(saved.id, entry.id);
        expect(saved.quantity, 10);
        expect(saved.unit, 'L');
        expect(saved.totalPrice, 2400);
        expect(saved.packageWeight, .5);
        expect(saved.packageUnit, 'bottles');
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'unused packaged receipts allow name, packaging, weight and unit corrections during edits',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Probiotics',
          name: 'Packaging correction',
          quantity: 4,
          unit: 'packets',
          packageWeight: .5,
          packageUnit: 'packets',
          price: 400,
        ),
        'correction',
      );
      final entry = (await repo.editHistory('farm')).single;
      await pumpStoreManage(
        t,
        repo,
        category: 'Probiotics',
        editingEntry: entry,
      );
      expect(t.widget<TextFormField>(field('name')).enabled, isTrue);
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
      await enter(t, 'quantity', '3');
      await enter(t, 'price', '125');
      await saveEdit(t);
      final saved = (await repo.stockHistory('farm')).single;
      expect(saved.unit, 'kg');
      expect(saved.name, entry.name);
      expect(saved.quantity, 1.5);
      expect(saved.packageWeight, .5);
      expect(saved.packageUnit, 'packets');
      expect(saved.totalPrice, 375);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'selecting a distinctly named product fills its saved editable package',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await seedRepeatProduct(
        repo,
        'Probiotics',
        name: 'Balance',
        weight: .5,
        package: 'sachets',
      );
      await seedRepeatProduct(
        repo,
        'Probiotics',
        name: 'Balance Large',
        weight: 1,
        package: 'bottles',
        request: 'large',
      );
      await pumpStoreManage(t, repo, category: 'Probiotics');
      await enter(t, 'name', 'balance');
      expect(find.textContaining('Balance ·'), findsOneWidget);
      expect(find.textContaining('Balance Large ·'), findsOneWidget);
      await t.tap(find.textContaining('Balance ·'));
      await t.pumpAndSettle();
      final package = find.byKey(const ValueKey('store-manual-package'));
      await revealStore(t, package);
      expect(t.widget<TextFormField>(package).controller!.text, 'sachets');
      expect(t.widget<TextFormField>(package).enabled, isTrue);
      expect(t.widget<TextFormField>(field('weight')).enabled, isTrue);
      expect(storeInputText(t, field('weight')), '0.5');
      expect(
        t
            .widget<AquaDropdownFormField<String>>(storeDrop('Enter in-'))
            .onChanged,
        isNotNull,
      );
      await enter(t, 'quantity', '3');
      await enter(t, 'price', '125');
      await save(t);
      final rows = await repo.stockHistory('farm');
      final added = rows.singleWhere(
        (row) => !['prior', 'large'].contains(row.id),
      );
      expect(added.quantity, 1.5);
      expect(added.packageWeight, .5);
      expect(added.packageUnit, 'sachets');
      expect(added.totalPrice, 375);
      expect((await repo.stock('farm')), hasLength(2));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'manual package stays editable when toggling back to an existing-product draft',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await seedRepeatProduct(repo, 'Minerals', package: 'tubs');
      await pumpStoreManage(t, repo, category: 'Minerals');
      await chooseMode(t, 'Minerals', true);
      await chooseExisting(t, 'Minerals');
      await enter(t, 'quantity', '4');
      await chooseMode(t, 'Minerals', false);
      expect(t.widget<TextFormField>(field('name')).enabled, isTrue);
      expect(
        find.descendant(
          of: storeDrop('Product Package Type-'),
          matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
        ),
        findsOneWidget,
      );
      await chooseMode(t, 'Minerals', true);
      await revealStore(t, field('quantity'));
      expect(storeInputText(t, field('quantity')), '4');
      expect(t.widget<TextFormField>(field('weight')).enabled, isTrue);
      expect(
        t
            .widget<TextFormField>(
              find.byKey(const ValueKey('store-manual-package')),
            )
            .enabled,
        isTrue,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'opening and saving a base-unit receipt preserves its stock despite fractional package equivalents',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Minerals',
          name: 'Fractional equivalent',
          quantity: 1,
          unit: 'kg',
          packageWeight: .3,
          packageUnit: 'bags',
          price: 100,
        ),
        'fractional',
      );
      final entry = (await repo.editHistory('farm')).single;
      await pumpStoreManage(t, repo, category: 'Minerals', editingEntry: entry);
      await saveEdit(t);
      final saved = (await repo.stockHistory('farm')).single;
      expect(saved.quantity, 1);
      expect(saved.totalPrice, 100);
      expect(saved.packageWeight, .3);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('existing products preserve non-weight units', (t) async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(
      InventoryPurchase(
        farmId: 'farm',
        category: 'Chemicals',
        name: 'Testing kit',
        quantity: 2,
        unit: 'units',
        price: 600,
      ),
      'kit',
    );
    await pumpStoreManage(t, repo, category: 'Chemicals');
    await chooseMode(t, 'Chemicals', true);
    await chooseExisting(t, 'Chemicals');
    expect(
      t
          .widget<AquaDropdownFormField<String>>(storeDrop('Enter in-'))
          .initialValue,
      'units',
    );
    expect(
      t.widget<AquaDropdownFormField<String>>(storeDrop('Enter in-')).onChanged,
      isNotNull,
    );
    await enter(t, 'quantity', '3');
    await enter(t, 'price', '350');
    await save(t);
    final stock = (await repo.stock('farm')).single;
    expect(stock.unit, 'units');
    expect(stock.remaining, 5);
    expect((await repo.stockHistory('farm')).first.totalPrice, 1050);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'invalid PL price remains unsaved when the price field scrolls out of view',
    (t) async {
      final repo = InventoryRepository(demo: true);
      final pl = StorePlRepository(demo: true, inventory: repo);
      await pl.save(
        StorePlRecord(
          farmId: 'farm',
          date: storePlToday(),
          removing: false,
          purchasedPl: 1000,
          bonusPl: 100,
          eachPrice: '0.3',
          totalPrice: '300',
          transportationCharges: '50',
        ),
        'invalid-pl',
      );
      final entry = (await pl.editHistory('farm')).single;
      await pumpStoreManage(
        t,
        repo,
        category: 'PL Purchase',
        editingEntry: entry,
        pl: pl,
        width: 320,
        scale: 1.5,
      );
      await enterPlEdit(t, 'each-price', 'invalid');
      await revealStore(
        t,
        find.byKey(const ValueKey('store-pl-effective-price')),
      );
      await saveEdit(t, pl: true);
      expect(t.takeException(), isNull);
      expect((await pl.editHistory('farm')).single.revision, 0);
      expect((await pl.balance('farm')).remainingCost, '350.00');
      expect(find.byType(StorePlPurchaseForm), findsOneWidget);
    },
  );

  for (final manager in [false, true]) {
    testWidgets(
      'shared PL editor preserves price rules for ${manager ? 'manager' : 'owner'}',
      (t) async {
        if (manager) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
            'aqualedger.demo.account-phone.v1',
            '+919000000000',
          );
          await prefs.setString(
            'aqualedger.demo.role.919000000000.v1',
            'MANAGER',
          );
        }
        final repo = InventoryRepository(demo: true);
        final pl = StorePlRepository(demo: true, inventory: repo);
        await pl.save(
          StorePlRecord(
            farmId: 'farm',
            date: storePlToday(),
            removing: false,
            purchasedPl: 1000,
            bonusPl: 100,
            eachPrice: '0.3',
            totalPrice: '300',
            transportationCharges: '50',
          ),
          'pl',
        );
        final entry = (await pl.editHistory('farm')).single;
        await pumpStoreManage(
          t,
          repo,
          category: 'PL Purchase',
          editingEntry: entry,
          pl: pl,
          width: 320,
          scale: 1.5,
        );
        expect(find.byType(InventoryManageItemScreen), findsOneWidget);
        expect(find.byType(StorePlPurchaseForm), findsOneWidget);
        if (manager) {
          await enterPlEdit(t, 'purchased', '1200');
          expect(
            find.byKey(const ValueKey('store-pl-each-price')),
            findsNothing,
          );
        } else {
          await revealStore(t, find.byKey(const ValueKey('store-pl-bonus')));
          expect(
            t
                .widget<TextFormField>(
                  find.byKey(const ValueKey('store-pl-bonus')),
                )
                .enabled,
            isFalse,
          );
          await revealStore(
            t,
            find.byKey(const ValueKey('store-pl-transport')),
          );
          expect(
            t
                .widget<TextFormField>(
                  find.byKey(const ValueKey('store-pl-transport')),
                )
                .enabled,
            isFalse,
          );
          await enterPlEdit(t, 'each-price', '0.35');
        }
        await saveEdit(t, pl: true);
        final balance = await pl.balance('farm');
        expect(balance.totalPl, manager ? 1300 : 1100);
        expect(balance.remainingCost, manager ? '413.64' : '400.00');
        expect(t.takeException(), isNull);
      },
    );
  }
}
