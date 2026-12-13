import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:aqualedger_mobile/core/domain/store_product_name.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/core/domain/store_usage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('capitalizes every entered word and preserves meaningful codes', () {
    expect(formatStoreProductName('  avanti bact  '), 'Avanti Bact');
    expect(
      formatStoreProductName('AQUA BIO BOOST PLUS'),
      'Aqua Bio Boost Plus',
    );
    expect(
      formatStoreProductName('bio-clean / aqua boost'),
      'Bio-Clean / Aqua Boost',
    );
    expect(formatStoreProductName('cp ph pl uv'), 'CP pH PL UV');
    expect(formatStoreProductName('(ph), uv.'), '(pH), UV.');
    expect(
      formatStoreProductName('CP feed 3SP 7703-S 7703-SP'),
      'CP Feed 3SP 7703-S 7703-SP',
    );
    expect(formatStoreProductName(''), '');
  });

  test('retains scripts without case and spacing used by stock identity', () {
    expect(formatStoreProductName('తెలుగు ఉత్పత్తి'), 'తెలుగు ఉత్పత్తి');
    expect(formatStoreProductName('éCO bio'), 'Éco Bio');
    expect(formatStoreProductName('aqua   boost'), 'Aqua   Boost');
    expect(formatStoreProductName('ßeta boost').toLowerCase(), 'ßeta boost');
  });

  test('catalog feed labels preserve codes and canonical storage identity', () {
    expect(storeFeedDisplayName('avanti', '3SP'), 'Avanthi 3SP');
    expect(storeFeedDisplayName('cp', '7703-S'), 'CP 7703-S');
    expect(formatStoreProductName('avanti bact'), 'Avanti Bact');
    final item = InventoryItem({'id': 'existing', 'name': 'avanti bact'});
    expect(item.name, 'Avanti Bact');
    expect(item.rawName, 'avanti bact');
    expect(item.id, 'existing');
    expect(item.data['name'], 'avanti bact');
  });

  test(
    'normalizes nonfeed purchase submission without changing feed fields',
    () {
      final purchase = InventoryPurchase(
        farmId: 'farm',
        category: 'Chemicals',
        name: 'avanti bact',
        quantity: 5,
        unit: 'kg',
        price: 50,
      );
      expect(purchase.params('request')['p_name'], 'Avanti Bact');
      final feed = InventoryPurchase(
        farmId: 'farm',
        category: 'Feed',
        name: 'CP',
        brand: 'CP',
        feedCode: '7703-S',
        quantity: 1,
        unit: 'bags',
        packageWeight: 25,
        packageUnit: 'bags',
        price: 1000,
      );
      final params = feed.params('feed-request');
      expect(params['p_brand'], 'CP');
      expect(params['p_feed_code'], '7703-S');
    },
  );

  test(
    'legacy purchase, usage and protocol names display consistently without modifying snapshots',
    () {
      final receipt = StoreStockAddition({
        'name': 'avanti bact',
        'category': 'Chemicals',
      });
      expect(receipt.name, 'Avanti Bact');
      final usage = {'name': 'avanti bact', 'source': 'Treatment'};
      expect(storeProductName(usage), 'Avanti Bact');
      final record = PondRecordEntry(
        id: 'saved',
        date: DateTime(2026, 10, 1),
        name: 'avanti bact',
        quantity: 1,
        inventoryProductId: 'existing',
        revision: 'revision',
      );
      expect(record.displayName, 'Avanti Bact');
      expect(record.name, 'avanti bact');
      expect(record.toJson()['name'], 'avanti bact');
      expect(record.toJson()['revision'], 'revision');
    },
  );

  test(
    'restocking a legacy lowercase name retains product ID, receipts and quantity',
    () async {
      SharedPreferences.setMockInitialValues({
        InventoryRepository.demoKey: jsonEncode({
          'products': [
            {
              'id': 'existing',
              'farm_id': 'farm',
              'category': 'Chemicals',
              'name': 'avanti bact',
              'unit': 'kg',
              'stock_total': 10,
              'package_weight': null,
              'package_unit': null,
            },
          ],
          'receipts': [
            {
              'id': 'original',
              'product_id': 'existing',
              'quantity': 10,
              'remaining': 10,
              'cost': 100,
            },
          ],
          'usage': [],
        }),
      });
      final repository = InventoryRepository(demo: true);
      final purchase = InventoryPurchase(
        farmId: 'farm',
        category: 'Chemicals',
        name: 'aVaNtI BaCt',
        quantity: 5,
        unit: 'kg',
        price: 50,
      );
      await repository.purchase(purchase, 'restock');
      await repository.purchase(purchase, 'restock');
      final stock = (await repository.stock('farm')).single;
      expect(stock.id, 'existing');
      expect(stock.rawName, 'avanti bact');
      expect(stock.name, 'Avanti Bact');
      expect(stock.remaining, 15);
      expect(stock.purchasedTotal, 15);
      final history = await repository.stockHistory('farm');
      expect(history.map((row) => row.id).toSet(), {'original', 'restock'});
      expect(history.every((row) => row.name == 'Avanti Bact'), isTrue);
      expect(history.fold<num>(0, (sum, row) => sum + row.totalPrice!), 150);
    },
  );
}
