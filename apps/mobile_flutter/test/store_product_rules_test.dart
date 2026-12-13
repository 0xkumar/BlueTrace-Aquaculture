import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_product_visibility.dart';
import 'package:aqualedger_mobile/core/domain/store_repeat_purchase.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'record_form_test_support.dart';
import 'store_purchase_package_form_test.dart' show enter, select, save;
import 'store_record_tabs_test.dart' show pumpStoreManage;
import 'store_unified_purchase_form_test.dart' show saveEdit;

InventoryPurchase product(
  String category, {
  double size = 1,
  double quantity = 10,
}) => InventoryPurchase(
  farmId: 'farm',
  category: category,
  name: 'XYZ',
  quantity: quantity,
  unit: 'kg',
  packageWeight: size,
  packageUnit: 'bags',
  price: quantity * 10,
  recordDate: DateTime.now(),
);

void main() {
  setUp(seedRecordPond);

  test(
    'six calendar months clamp to month end and expire strictly after the boundary',
    () {
      final row = <String, dynamic>{
        'remaining': 0,
        'has_purchases': true,
        'out_of_stock_since': '2025-08-31T10:00:00Z',
      };
      expect(
        storeProductSelectable(row, now: DateTime.utc(2026, 2, 28, 10)),
        isTrue,
      );
      expect(
        storeProductSelectable(row, now: DateTime.utc(2026, 2, 28, 10, 0, 1)),
        isFalse,
      );
      expect(
        storeProductSelectable({
          ...row,
          'remaining': 1,
          'available': 0,
          'blocked': 1,
        }, now: DateTime.utc(2026, 10)),
        isTrue,
      );
    },
  );

  test(
    'cross-category duplicate produces a warning and saves both purchases',
    () async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(product('Minerals'), 'mineral');
      final notices = await repo.purchaseWithCategoryNotice(
        product('Probiotics'),
        'probiotic',
      );
      expect(notices, ['Minerals']);
      expect((await repo.stockHistory('farm')).map((r) => r.category).toSet(), {
        'Minerals',
        'Probiotics',
      });
    },
  );

  test(
    'deleting the only never-used purchase forgets its product definition and picker choice',
    () async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(product('Minerals'), 'first');
      await repo.deletePurchase(
        farmId: 'farm',
        receiptId: 'first',
        expectedRevision: 0,
        request: 'delete',
      );
      expect(await repo.stock('farm'), isEmpty);
      expect(
        storeFarmProducts(
          await repo.stockHistory('farm'),
          (await repo.stock('farm')).map((p) => p.data),
        ),
        isEmpty,
      );
      expect(
        await repo.purchaseWithCategoryNotice(
          product('Probiotics', size: .5),
          'new',
        ),
        isEmpty,
      );
      final saved = (await repo.stock('farm')).single;
      expect(saved.category, 'Probiotics');
      expect(saved.packageWeight, .5);
    },
  );

  test(
    'expiry hides only the empty pack and restocking restores it with a fresh clock',
    () async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(product('Chemicals', quantity: 1), 'small');
      await repo.purchase(product('Chemicals', size: 25), 'large');
      final small = (await repo.stock(
        'farm',
      )).singleWhere((p) => p.packageWeight == 1);
      await repo.removeStock(
        request: 'remove',
        farmId: 'farm',
        productId: small.id,
        quantity: 1,
        unit: 'kg',
      );
      final prefs = await SharedPreferences.getInstance();
      final state =
          jsonDecode(prefs.getString(InventoryRepository.demoKey)!) as Map;
      (state['products'] as List).singleWhere(
        (p) => p['id'] == small.id,
      )['out_of_stock_since'] = '2020-01-01T00:00:00Z';
      await prefs.setString(InventoryRepository.demoKey, jsonEncode(state));
      final stock = await repo.stock('farm');
      expect(stock.singleWhere((p) => p.id == small.id).isSelectable, isFalse);
      final choices = storeFarmProducts(
        await repo.stockHistory('farm'),
        stock.map((p) => p.data),
      );
      expect(choices, hasLength(1));
      expect(choices.single.weight, 25);
      await repo.purchase(product('Chemicals', quantity: 1), 'restock');
      final restored = (await repo.stock(
        'farm',
      )).singleWhere((p) => p.id == small.id);
      expect(restored.isSelectable, isTrue);
      expect(restored.data['out_of_stock_since'], isNull);
    },
  );

  test(
    'moving a used receipt preserves earlier usage, cost and other receipts',
    () async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(product('Probiotics'), 'first');
      await repo.purchase(product('Probiotics', quantity: 5), 'second');
      final item = (await repo.stock('farm')).single;
      await repo.treatment(
        request: 'old-use',
        pond: testRecordPond(),
        date: DateTime.now(),
        item: item,
        quantity: 2,
      );
      final prefs = await SharedPreferences.getInstance();
      final before = prefs.getStringList('aqualedger.demo.applications.v1');
      await repo.editPurchase(
        farmId: 'farm',
        receiptId: 'first',
        quantity: 10,
        unit: 'kg',
        recordDate: DateTime.now(),
        expectedRevision: 0,
        request: 'move',
        category: 'Minerals',
      );
      final history = await repo.stockHistory('farm');
      expect(history.singleWhere((r) => r.id == 'first').category, 'Minerals');
      expect(
        history.singleWhere((r) => r.id == 'second').category,
        'Probiotics',
      );
      expect(history.singleWhere((r) => r.id == 'first').totalPrice, 100);
      expect(prefs.getStringList('aqualedger.demo.applications.v1'), before);
      final moved = (await repo.stock(
        'farm',
      )).singleWhere((p) => p.category == 'Minerals');
      expect(moved.remaining, 8);
      await repo.treatment(
        request: 'new-use',
        pond: testRecordPond(),
        date: DateTime.now(),
        item: moved,
        quantity: 1,
      );
      final state =
          jsonDecode(prefs.getString(InventoryRepository.demoKey)!) as Map;
      expect(
        (state['usage'] as List).singleWhere(
          (u) => u['key'] == 'treatment:old-use',
        )['product_id'],
        item.id,
      );
      expect(
        (state['usage'] as List).singleWhere(
          (u) => u['key'] == 'treatment:new-use',
        )['product_id'],
        moved.id,
      );
    },
  );

  testWidgets('Add To Store saves then displays the other-category notice', (
    t,
  ) async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(product('Minerals'), 'existing');
    await pumpStoreManage(t, repo, category: 'Probiotics');
    await enter(t, 'name', 'XYZ');
    await select(t, 'Product Package Type-', 'Bag');
    await select(t, 'Enter in-', 'Kgs');
    await enter(t, 'weight', '1');
    await enter(t, 'quantity', '2');
    await enter(t, 'price', '10');
    await save(t);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('already exists in Minerals'), findsOneWidget);
    expect(await repo.stockHistory('farm'), hasLength(2));
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  for (final closed in [false, true]) {
    testWidgets(
      'used purchase category can change without unlocking package details; closed=$closed',
      (t) async {
        final repo = InventoryRepository(demo: true);
        await repo.purchase(product('Probiotics'), 'purchase');
        final item = (await repo.stock('farm')).single;
        await t.runAsync(
          () => repo.treatment(
            request: 'use',
            pond: testRecordPond(),
            date: DateTime.now(),
            item: item,
            quantity: 2,
          ),
        );
        if (closed) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setStringList(QuickInputRepository.pondsKey, [
            jsonEncode({...testRecordPond().data, 'status': 'CLOSED'}),
          ]);
          final state =
              jsonDecode(prefs.getString(InventoryRepository.demoKey)!) as Map;
          (state['receipts'] as List).single['record_date'] = null;
          await prefs.setString(InventoryRepository.demoKey, jsonEncode(state));
        }
        final entry = (await repo.editHistory('farm')).single;
        expect(entry.protected, closed);
        expect(entry.canEditCategory, isTrue);
        expect(entry.canEditProduct, isFalse);
        await pumpStoreManage(
          t,
          repo,
          category: 'Probiotics',
          editingEntry: entry,
        );
        expect(
          t
              .widget<OutlinedButton>(
                find.byKey(const ValueKey('store-date-Probiotics')),
              )
              .onPressed,
          closed ? isNull : isNotNull,
        );
        await select(t, 'store-category-', 'Minerals');
        await saveEdit(t);
        expect((await repo.stockHistory('farm')).single.category, 'Minerals');
        expect(
          (await repo.stock(
            'farm',
          )).singleWhere((p) => p.isSelectable).remaining,
          8,
        );
        expect(t.takeException(), isNull);
        if (closed) {
          final prefs = await SharedPreferences.getInstance();
          final state =
              jsonDecode(prefs.getString(InventoryRepository.demoKey)!) as Map;
          expect((state['receipts'] as List).single['record_date'], isNull);
        }
      },
    );
  }
}
