import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/store_activity_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_activity.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late InventoryRepository inventory;
  late StorePlRepository pl;
  late StoreActivityRepository activity;
  final today = DateTime.now();
  InventoryPurchase purchase(String farm) => InventoryPurchase(
    farmId: farm,
    category: 'Probiotics',
    name: 'Avanthi Bact',
    quantity: 10,
    unit: 'kg',
    packageWeight: 1,
    packageUnit: 'bottles',
    price: 1000,
    recordDate: today.subtract(const Duration(days: 20)),
  );
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'aqualedger.demo.farmer-name.v1': 'Ravi',
    });
    inventory = InventoryRepository(demo: true);
    pl = StorePlRepository(demo: true, inventory: inventory);
    activity = StoreActivityRepository(
      demo: true,
      inventory: inventory,
      pl: pl,
    );
  });

  test(
    'addition, edit and deletion survive deletion with actual time and actor snapshots',
    () async {
      final started = DateTime.now().toUtc();
      await inventory.purchase(purchase('farm'), 'receipt');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('aqualedger.demo.farmer-name.v1', 'Suresh');
      await inventory.editPurchase(
        farmId: 'farm',
        receiptId: 'receipt',
        quantity: 20,
        unit: 'kg',
        totalCost: 1000,
        recordDate: today,
        expectedRevision: 0,
        request: 'edit',
      );
      await inventory.editPurchase(
        farmId: 'farm',
        receiptId: 'receipt',
        quantity: 20,
        unit: 'kg',
        totalCost: 1000,
        recordDate: today,
        expectedRevision: 0,
        request: 'edit',
      );
      await inventory.deletePurchase(
        farmId: 'farm',
        receiptId: 'receipt',
        expectedRevision: 1,
        request: 'delete',
      );
      await inventory.deletePurchase(
        farmId: 'farm',
        receiptId: 'receipt',
        expectedRevision: 1,
        request: 'delete',
      );
      final rows = (await activity.load('farm')).items;
      expect(rows.map((r) => r.type), [
        'purchase_deleted',
        'purchase_edited',
        'purchase_added',
      ]);
      expect(rows.map((r) => r.actor), ['Suresh', 'Suresh', 'Ravi']);
      expect(rows.every((r) => !r.occurredAt.isBefore(started)), isTrue);
      expect(rows.last.label, 'Add to Store');
      expect(rows.last.after!['quantity'], 10);
      expect(rows[1].before!['quantity'], 10);
      expect(rows[1].after!['quantity'], 20);
      expect(rows.first.before!['quantity'], 20);
      expect(rows[1].before!['added_by'], 'Ravi');
      expect(rows[1].after!['added_by'], 'Ravi');
      expect(await inventory.stockHistory('farm'), isEmpty);
      expect((await activity.load('other')).items, isEmpty);
    },
  );

  test(
    'failed operations create no activity; lifecycle retries and no-ops are not duplicated',
    () async {
      await inventory.purchase(purchase('farm'), 'receipt');
      final product = (await inventory.stock('farm')).single;
      await inventory.setPurchaseBlocked(
        farmId: 'farm',
        receiptId: 'receipt',
        blocked: true,
        expectedRevision: 0,
        request: 'block',
      );
      await inventory.setPurchaseBlocked(
        farmId: 'farm',
        receiptId: 'receipt',
        blocked: true,
        expectedRevision: 0,
        request: 'block',
      );
      await inventory.setVariantRetired(
        farmId: 'farm',
        productId: product.id,
        retired: true,
      );
      await inventory.setVariantRetired(
        farmId: 'farm',
        productId: product.id,
        retired: true,
      );
      await expectLater(
        inventory.purchase(purchase('farm'), 'rejected'),
        throwsFormatException,
      );
      await inventory.setVariantRetired(
        farmId: 'farm',
        productId: product.id,
        retired: false,
      );
      await inventory.setPurchaseBlocked(
        farmId: 'farm',
        receiptId: 'receipt',
        blocked: false,
        expectedRevision: 1,
        request: 'unblock',
      );
      await inventory.removeStock(
        farmId: 'farm',
        productId: product.id,
        quantity: 3,
        unit: 'kg',
        request: 'removal',
      );
      await inventory.editRemoval(
        farmId: 'farm',
        removalId: 'removal',
        quantity: 2,
        unit: 'kg',
        recordDate: today,
        expectedRevision: 0,
        request: 'removal-edit',
      );
      await inventory.reverseRemoval(
        farmId: 'farm',
        removalId: 'removal',
        expectedRevision: 1,
        request: 'reverse',
      );
      final rows = (await activity.load('farm')).items;
      expect(rows.map((r) => r.type).toList().reversed, [
        'purchase_added',
        'stock_blocked',
        'pack_retired',
        'pack_restored',
        'stock_unblocked',
        'stock_removed',
        'stock_removal_edited',
        'stock_removal_reversed',
      ]);
    },
  );

  test(
    'PL additions, edits and deletion remain visible with original actors',
    () async {
      final record = StorePlRecord(
        farmId: 'farm',
        date: today,
        removing: false,
        purchasedPl: 1000,
        bonusPl: 0,
        eachPrice: '0.1',
        totalPrice: '100',
        transportationCharges: '0',
      );
      final id = await pl.save(record, 'pl-add');
      await pl.save(record, 'pl-add');
      await pl.editRecord(
        farmId: 'farm',
        recordId: id,
        date: today,
        purchasedPl: 1000,
        bonusPl: 0,
        totalPrice: '200',
        expectedRevision: 0,
        request: 'pl-edit',
      );
      await pl.deletePurchase(
        farmId: 'farm',
        recordId: id,
        expectedRevision: 1,
        request: 'pl-delete',
      );
      final rows = (await activity.load('farm')).items;
      expect(rows.map((r) => r.type), [
        'purchase_deleted',
        'purchase_edited',
        'purchase_added',
      ]);
      expect(rows.last.after!['total_cost'], '100.00');
      expect(rows[1].before!['total_cost'], '100.00');
      expect(rows[1].after!['total_cost'], '200.00');
      expect(rows.first.before!['total_cost'], '200.00');

      expect(rows.every((r) => r.actor == 'Ravi'), isTrue);
    },
  );

  test(
    'archiving, restoring and automatic restoration are recorded without no-op duplicates',
    () async {
      await inventory.purchase(purchase('farm'), 'receipt');
      final product = (await inventory.stock('farm')).single;
      await inventory.removeStock(
        farmId: 'farm',
        productId: product.id,
        quantity: 10,
        unit: 'kg',
        request: 'remove-all',
      );
      await inventory.setProductArchived(
        farmId: 'farm',
        productId: product.id,
        archived: true,
      );
      await inventory.setProductArchived(
        farmId: 'farm',
        productId: product.id,
        archived: true,
      );
      await inventory.setProductArchived(
        farmId: 'farm',
        productId: product.id,
        archived: false,
      );
      await inventory.setProductArchived(
        farmId: 'farm',
        productId: product.id,
        archived: false,
      );
      await inventory.setProductArchived(
        farmId: 'farm',
        productId: product.id,
        archived: true,
      );
      await inventory.purchase(purchase('farm'), 'restock');
      final rows = (await activity.load('farm')).items;
      expect(rows.where((e) => e.type == 'product_archived'), hasLength(2));
      expect(rows.where((e) => e.type == 'product_restored'), hasLength(2));
      expect(rows.where((e) => e.type == 'purchase_added'), hasLength(2));
      expect(rows.every((e) => e.actor == 'Ravi'), isTrue);
      final saved =
          jsonDecode(
                (await SharedPreferences.getInstance()).getString(
                  InventoryRepository.demoKey,
                )!,
              )
              as Map;
      expect(saved.containsKey('_store_restores'), isFalse);
    },
  );

  test(
    'manual PL removals record the actor without duplicating pond movements',
    () async {
      await pl.save(
        StorePlRecord(
          farmId: 'farm',
          date: today,
          removing: false,
          purchasedPl: 1000,
          bonusPl: 0,
          eachPrice: '0.1',
          totalPrice: '100',
          transportationCharges: '0',
        ),
        'pl-add',
      );
      await pl.remove(
        StorePlRemoval(
          farmId: 'farm',
          date: today,
          quantity: 100,
          eachPrice: '0.1',
          totalPrice: '10',
        ),
        'pl-remove',
      );
      final prefs = await SharedPreferences.getInstance();
      final rows =
          jsonDecode(prefs.getString('${StorePlRepository.demoKey}:demo')!)
              as List;
      rows.add({
        ...Map<String, dynamic>.from(rows.last as Map),
        'id': 'pond-movement',
        'cycle_id': 'cycle',
      });
      await prefs.setString(
        '${StorePlRepository.demoKey}:demo',
        jsonEncode(rows),
      );
      final events = (await activity.load('farm')).items;
      expect(events.map((r) => r.type), ['stock_removed', 'purchase_added']);
      expect(events.first.actor, 'Ravi');
    },
  );

  test(
    'stable cursor handles timestamp ties and new arrivals without skipped older events',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final at = DateTime.utc(2026, 11, 26, 20);
      final events = [
        for (var i = 1; i <= 5; i++)
          demoStoreActivity(
            key: 'event-$i',
            farm: 'farm',
            type: 'purchase_added',
            actor: 'Ravi',
            at: at,
          ),
      ];
      await prefs.setString(
        InventoryRepository.demoKey,
        jsonEncode({
          'products': [],
          'receipts': [],
          'removals': [],
          'usage': [],
          'activity_events': events,
        }),
      );
      final first = await activity.load('farm', pageSize: 2);
      expect(first.items.map((r) => r.key), ['event-5', 'event-4']);
      expect(first.items.first.date, '2026-11-27');
      expect(first.items.first.time, '01:30');
      await inventory.purchase(purchase('farm'), 'new-arrival');
      final second = await activity.load(
        'farm',
        before: first.items.last,
        pageSize: 2,
      );
      final last = await activity.load(
        'farm',
        before: second.items.last,
        pageSize: 2,
      );
      expect(second.items.map((r) => r.key), ['event-3', 'event-2']);
      expect(last.items.single.key, 'event-1');
      expect(first.hasMore && second.hasMore && !last.hasMore, isTrue);
    },
  );

  test(
    'old receipts recover their actual creation time without inventing old edit times',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        InventoryRepository.demoKey,
        jsonEncode({
          'products': [
            {'id': 'p', 'farm_id': 'farm'},
          ],
          'receipts': [],
          'usage': [],
          'removals': [],
          'purchase_deletions': [
            {
              'entry_id': 'r',
              'previous_value': {
                'id': 'r',
                'product_id': 'p',
                'received_at': '2026-10-01T23:45:00Z',
                'actor_name_snapshot': 'Original name',
                'record_date': '2026-09-01',
              },
            },
          ],
          'edit_requests': [
            {'request': 'old-edit', 'actor': 'Unknown date'},
          ],
        }),
      );
      final row = (await activity.load('farm')).items.single;
      expect(row.date, '2026-10-02');
      expect(row.time, '05:15');
      expect(row.actor, 'Original name');
    },
  );
  test(
    'every edit preserves its own purchase state after later edits and deletion',
    () async {
      await inventory.purchase(purchase('farm'), 'receipt');
      for (final (revision, qty) in [(0, 8.0), (1, 6.0)]) {
        await inventory.editPurchase(
          farmId: 'farm',
          receiptId: 'receipt',
          quantity: qty,
          unit: 'kg',
          totalCost: 1200,
          recordDate: today,
          expectedRevision: revision,
          request: 'edit-$revision',
        );
      }
      await inventory.deletePurchase(
        farmId: 'farm',
        receiptId: 'receipt',
        expectedRevision: 2,
        request: 'delete',
      );
      final events = (await activity.load('farm')).items;
      StoreActivity event(String key) =>
          events.singleWhere((e) => e.key == key);
      expect(event('inventory_receipts:receipt').after!['quantity'], 10);
      expect(event('store_entry_edit_requests:edit-0').before!['quantity'], 10);
      expect(event('store_entry_edit_requests:edit-0').after!['quantity'], 8);
      expect(event('store_entry_edit_requests:edit-1').before!['quantity'], 8);
      expect(event('store_entry_edit_requests:edit-1').after!['quantity'], 6);
      expect(
        event('store_purchase_deletions:purchase:receipt').before!['quantity'],
        6,
      );
      expect(events.every((e) => e.product != 'Product not recorded'), isTrue);
    },
  );
  test('manager activity excludes prices without changing the saved owner history', () async {
    await inventory.purchase(purchase('farm'), 'receipt');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('aqualedger.demo.account-phone.v1', '+919876543210');
    await prefs.setString('aqualedger.demo.role.919876543210.v1', 'MANAGER');
    final rows = (await activity.load('farm')).items;
    expect(rows.single.afterFields.containsKey('Total'), isFalse);
    expect(rows.single.afterFields['Quantity'], '10 kg');
    await prefs.setString('aqualedger.demo.role.919876543210.v1', 'OWNER');
    expect((await activity.load('farm')).items.single.after!['total_cost'], 1000);
  });

}
