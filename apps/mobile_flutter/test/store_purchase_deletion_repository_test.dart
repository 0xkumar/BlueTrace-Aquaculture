import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_edit_entry.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late InventoryRepository repo;
  late StorePlRepository pl;
  final today = storePlToday();
  final pond = QuickPond({
    'id': 'pond',
    'name': 'Pond',
    'farm_id': 'farm',
    'stocking_date': seedDate(today.subtract(const Duration(days: 10))),
    'purchased_pl': 10000,
    'bonus_pl': 0,
    'status': 'ACTIVE',
  });
  InventoryPurchase feed() => InventoryPurchase(
    farmId: 'farm',
    category: 'Feed',
    name: 'Avanti',
    brand: 'Avanti',
    feedCode: '2',
    quantity: 10,
    unit: 'kg',
    packageWeight: 25,
    packageUnit: 'bags',
    price: 1000,
    recordDate: today,
  );
  Future<void> remove(
    String id, {
    String farm = 'farm',
    int revision = 0,
    String request = 'delete',
  }) => repo.deletePurchase(
    farmId: farm,
    receiptId: id,
    expectedRevision: revision,
    request: request,
  );
  Future<void> consume(double amount) async {
    final item = (await repo.stock('farm')).single;
    await repo.saveFeed(
      pond: pond,
      date: today,
      productId: item.feedProductId,
      inventoryProductId: item.id,
      sessions: const [null, null, null, null],
      total: amount,
      feedingTime: '08:00',
      notes: '',
    );
  }

  Future<void> role(String name, String phone) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('aqualedger.demo.account-phone.v1', phone);
    await prefs.setString('aqualedger.demo.role.$phone.v1', name);
  }

  StorePlRecord plRecord() => StorePlRecord(
    farmId: 'farm',
    date: today,
    removing: false,
    purchasedPl: 1000,
    bonusPl: 100,
    eachPrice: '0.3',
    totalPrice: '300',
    transportationCharges: '50',
  );
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [jsonEncode(pond.data)],
    });
    repo = InventoryRepository(demo: true);
    pl = StorePlRepository(demo: true, inventory: repo);
  });

  test(
    'delete an unused duplicate once, preserving later stock, price and snapshots',
    () async {
      await repo.purchase(feed(), 'first');
      await repo.purchase(feed(), 'second');
      expect(
        (await repo.editHistory('farm')).every((e) => e.canDelete),
        isTrue,
      );
      await remove('first');
      await remove('first');
      final stock = (await repo.stock('farm')).single;
      expect(stock.remaining, 10);
      expect(stock.remainingValue, 400);
      final history = (await repo.stockHistory('farm')).single;
      expect(history.id, 'second');
      expect(history.previousQuantity, 0);
      expect(history.quantityAfter, 10);
      expect((await repo.editHistory('farm')).single.id, 'second');
      await expectLater(repo.purchase(feed(), 'first'), throwsFormatException);
      await expectLater(remove('second'), throwsFormatException);
      expect((await repo.stock('farm')).single.remaining, 10);
    },
  );

  test(
    'a receipt used for 1 kg of its 10 kg is protected while another receipt stays deletable',
    () async {
      await repo.purchase(feed(), 'first');
      await repo.purchase(feed(), 'second');
      await consume(1);
      final entries = await repo.editHistory('farm');
      expect(entries.singleWhere((e) => e.id == 'first').canDelete, isFalse);
      expect(entries.singleWhere((e) => e.id == 'second').canDelete, isTrue);
      await expectLater(remove('first'), throwsFormatException);
      await remove('second');
      expect((await repo.stock('farm')).single.remaining, 9);
      expect((await repo.stock('farm')).single.remainingValue, 360);
    },
  );

  test('reversing mistaken usage permits purchase deletion', () async {
    await repo.purchase(feed(), 'first');
    await consume(1);
    final entry = (await repo.recordEntries(
      pond,
      feed: true,
      date: today,
    )).single;
    await repo.deleteRecordEntry(pond, entry, feed: true);
    expect((await repo.stock('farm')).single.remaining, 10);
    expect((await repo.editHistory('farm')).single.canDelete, isTrue);
    await remove('first');
    expect(await repo.stockHistory('farm'), isEmpty);
  });

  test('supplier removal also locks purchase deletion', () async {
    await repo.purchase(feed(), 'first');
    final item = (await repo.stock('farm')).single;
    await repo.removeStock(
      farmId: 'farm',
      productId: item.id,
      quantity: 1,
      unit: 'kg',
      request: 'removal',
    );
    await expectLater(remove('first'), throwsFormatException);
    expect((await repo.editHistory('farm')).every((e) => !e.canDelete), isTrue);
  });

  test('foreign farm and stale revision cannot delete a purchase', () async {
    await repo.purchase(feed(), 'first');
    await expectLater(remove('first', farm: 'other'), throwsFormatException);
    await repo.editPurchase(
      farmId: 'farm',
      receiptId: 'first',
      quantity: 11,
      unit: 'kg',
      recordDate: today,
      expectedRevision: 0,
      request: 'edit',
    );
    await expectLater(remove('first'), throwsFormatException);
    await remove('first', revision: 1);
    expect(await repo.stockHistory('farm'), isEmpty);
  });

  test(
    'managers and workers cannot delete purchases',
    () async {
      await repo.purchase(feed(), 'owner');
      await role('MANAGER', '919999999999');
      expect((await repo.editHistory('farm')).single.canDelete, isFalse);
      await expectLater(remove('owner'), throwsFormatException);
      await repo.purchase(feed(), 'own');
      await expectLater(remove('own'), throwsFormatException);
      await role('WORKER', '918888888888');
      await expectLater(remove('owner'), throwsFormatException);
      expect(await repo.stockHistory('farm'), hasLength(2));
    },
  );

  test(
    'PL deletion preserves other invoices and cannot resurrect through a creation retry',
    () async {
      final id = await pl.save(plRecord(), 'first-pl');
      await pl.save(plRecord(), 'second-pl');
      await pl.deletePurchase(
        farmId: 'farm',
        recordId: id,
        expectedRevision: 0,
        request: 'delete-pl',
      );
      await pl.deletePurchase(
        farmId: 'farm',
        recordId: id,
        expectedRevision: 0,
        request: 'delete-pl',
      );
      expect((await pl.balance('farm')).totalPl, 1100);
      expect((await pl.balance('farm')).remainingCost, '350.00');
      expect(await pl.purchaseHistory('farm'), hasLength(1));
      await expectLater(pl.save(plRecord(), 'first-pl'), throwsFormatException);
    },
  );

  test(
    'PL used in the weighted pool is protected; an unused later purchase is deletable',
    () async {
      final used = await pl.save(plRecord(), 'used-pl');
      await pl.remove(
        StorePlRemoval(
          farmId: 'farm',
          date: today,
          quantity: 110,
          eachPrice: '0.3',
          totalPrice: '33',
        ),
        'use',
      );
      final unused = await pl.save(plRecord(), 'unused-pl');
      final entries = await pl.editHistory('farm');
      expect(entries.singleWhere((e) => e.id == used).canDelete, isFalse);
      expect(entries.singleWhere((e) => e.id == unused).canDelete, isTrue);
      await expectLater(
        pl.deletePurchase(
          farmId: 'farm',
          recordId: used,
          expectedRevision: 0,
          request: 'deny',
        ),
        throwsFormatException,
      );
      await pl.deletePurchase(
        farmId: 'farm',
        recordId: unused,
        expectedRevision: 0,
        request: 'allow',
      );
      expect((await pl.balance('farm')).totalPl, 990);
      expect((await pl.balance('farm')).remainingCost, '315.00');
    },
  );

  test(
    'missing backend eligibility fails closed and removals cannot be deleted',
    () {
      expect(StoreEditEntry({'kind': 'purchase'}).canDelete, isFalse);
      expect(
        StoreEditEntry({'kind': 'removal', 'can_delete': true}).canDelete,
        isFalse,
      );
    },
  );

  test(
    'live deletion sends receipt identity, kind, farm and revision to the guarded RPC',
    () async {
      final calls = <http.Request>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          calls.add(request);
          return http.Response(
            jsonEncode('receipt'),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final live = InventoryRepository(demo: false, client: client);
      await live.deletePurchase(
        farmId: 'farm',
        receiptId: 'receipt',
        expectedRevision: 3,
        request: 'request',
      );
      expect(calls.single.url.path, '/rest/v1/rpc/delete_store_purchase');
      expect(jsonDecode(calls.single.body), {
        'p_request': 'request',
        'p_farm': 'farm',
        'p_entry': 'receipt',
        'p_kind': 'purchase',
        'p_expected_revision': 3,
      });
    },
  );
}
