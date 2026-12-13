import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/demo_store_transfers.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final today = storePlToday();
  late InventoryRepository repo;
  late StorePlRepository pl;
  late QuickPond pond;
  InventoryPurchase feed(
    double quantity, {
    double price = 1000,
    double weight = 25,
  }) => InventoryPurchase(
    farmId: 'farm',
    category: 'Feed',
    name: 'Avanti',
    brand: 'Avanti',
    feedCode: '2',
    quantity: quantity,
    unit: 'kg',
    packageWeight: weight,
    packageUnit: 'bags',
    price: price,
    recordDate: today,
  );
  Future<void> consume(double quantity) async {
    final item = (await repo.stock('farm')).first;
    await repo.saveFeed(
      pond: pond,
      date: today,
      productId: item.feedProductId,
      inventoryProductId: item.id,
      sessions: const [null, null, null, null],
      total: quantity,
      feedingTime: '08:00',
      notes: '',
    );
  }

  Future<void> edit(
    double quantity, {
    int revision = 0,
    String request = 'edit',
    String receipt = 'first',
    double? totalCost,
    String unit = 'kg',
  }) => repo.editPurchase(
    farmId: 'farm',
    receiptId: receipt,
    quantity: quantity,
    unit: unit,
    totalCost: totalCost,
    recordDate: today,
    expectedRevision: revision,
    request: request,
  );
  Future<void> remove(double quantity, {String request = 'remove'}) async =>
      repo.removeStock(
        farmId: 'farm',
        productId: (await repo.stock('farm')).first.id,
        quantity: quantity,
        unit: 'kg',
        request: request,
        recordDate: today,
      );
  Future<void> editRemoval(
    double quantity, {
    int revision = 0,
    String request = 'edit-remove',
  }) => repo.editRemoval(
    farmId: 'farm',
    removalId: 'remove',
    quantity: quantity,
    unit: 'kg',
    recordDate: today,
    expectedRevision: revision,
    request: request,
  );
  Future<void> role(String value, {String phone = '919999999999'}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('aqualedger.demo.account-phone.v1', phone);
    await prefs.setString('aqualedger.demo.role.$phone.v1', value);
  }

  Future<String> plAdd(
    int purchased, {
    int bonus = 0,
    String price = '1',
    String total = '100',
    String request = 'pl-add',
  }) => pl.save(
    StorePlRecord(
      farmId: 'farm',
      date: today,
      removing: false,
      purchasedPl: purchased,
      bonusPl: bonus,
      eachPrice: price,
      totalPrice: total,
      transportationCharges: '0',
    ),
    request,
  );
  Future<void> editPl(
    String id,
    int purchased, {
    int bonus = 0,
    String request = 'pl-edit',
    int revision = 0,
    String? total,
  }) => pl.editRecord(
    farmId: 'farm',
    recordId: id,
    date: today,
    purchasedPl: purchased,
    bonusPl: bonus,
    totalPrice: total,
    expectedRevision: revision,
    request: request,
  );
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repo = InventoryRepository(demo: true);
    pl = StorePlRepository(demo: true, inventory: repo);
    pond = QuickPond({
      'id': 'pond',
      'name': 'Pond',
      'farm_id': 'farm',
      'stocking_date': seedDate(today.subtract(const Duration(days: 10))),
      'purchased_pl': 10000,
      'bonus_pl': 0,
      'status': 'ACTIVE',
    });
  });

  test(
    'consumed floor includes pond usage and supplier returns, per lot',
    () async {
      await repo.purchase(feed(50), 'first');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(pond.data),
      ]);
      await consume(30);
      await repo.purchase(feed(100), 'second');
      await expectLater(edit(20), throwsFormatException);
      await remove(5);
      await expectLater(edit(34), throwsFormatException);
      await edit(35);
      expect((await repo.stock('farm')).single.remaining, 100);
      expect(
        (await repo.editHistory(
          'farm',
        )).firstWhere((r) => r.id == 'first').consumedQuantity,
        35,
      );
    },
  );

  test(
    'purchase increase preserves used cost and updates current value',
    () async {
      await repo.purchase(feed(50), 'first');
      await remove(30);
      await edit(75);
      final stock = (await repo.stock('farm')).single;
      expect(stock.remaining, 45);
      expect(stock.remainingValue, 1800);
      final history = (await repo.stockHistory('farm')).single;
      expect(history.quantity, 75);
      expect(history.purchaseQuantity, 75);
      expect(history.quantityAfter, 75);
      expect(history.totalPrice, 3000);
      await edit(80, revision: 1, request: 'reprice', totalCost: 8000);
      expect((await repo.stock('farm')).single.remainingValue, 5000);
      expect(
        (await repo.editHistory(
          'farm',
        )).firstWhere((r) => r.isRemoval).totalCost,
        3000,
      );
    },
  );

  test(
    'unconsumed purchase price can change and kg/bags conversion survives reopening',
    () async {
      await repo.purchase(feed(50), 'first');
      await edit(3, unit: 'bags', totalCost: 4500);
      final row = (await repo.stockHistory('farm')).single;
      expect(row.quantity, 75);
      expect(row.purchaseQuantity, 3);
      expect(row.purchaseUnit, 'bags');
      expect((await repo.stock('farm')).single.remainingValue, 4500);
    },
  );

  test(
    'later stock change snapshots shift across purchases of the same product',
    () async {
      await repo.purchase(feed(50), 'first');
      await repo.purchase(feed(20), 'second');
      await edit(60);
      final second = (await repo.stockHistory(
        'farm',
      )).firstWhere((r) => r.id == 'second');
      expect(second.previousQuantity, 60);
      expect(second.quantityAfter, 80);
    },
  );

  test(
    'purchase reduction cannot make an old stock snapshot negative after a pond return',
    () async {
      await repo.purchase(feed(100), 'first');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(pond.data),
      ]);
      await consume(100);
      await repo.purchase(feed(20), 'second');
      await consume(1);
      await expectLater(edit(50), throwsFormatException);
      expect((await repo.stock('farm')).single.remaining, 119);
      final second = (await repo.stockHistory(
        'farm',
      )).firstWhere((r) => r.id == 'second');
      expect(second.previousQuantity, 0);
    },
  );

  test(
    'removal decrease returns exact lots and increase uses only available stock',
    () async {
      await repo.purchase(feed(25, price: 1000), 'first');
      await repo.purchase(feed(25, price: 2000), 'second');
      await remove(35);
      await editRemoval(20);
      expect((await repo.stock('farm')).single.remaining, 30);
      expect((await repo.stock('farm')).single.remainingValue, 2200);
      await expectLater(
        editRemoval(51, revision: 1, request: 'too-many'),
        throwsFormatException,
      );
      expect((await repo.stock('farm')).single.remaining, 30);
      await editRemoval(50, revision: 1, request: 'drain');
      expect((await repo.stock('farm')).single.remaining, 0);
    },
  );

  test(
    'removal corrections refresh later purchase Stock change values',
    () async {
      await repo.purchase(feed(100), 'first');
      await remove(30);
      await repo.purchase(feed(20), 'second');
      await editRemoval(20);
      final second = (await repo.stockHistory(
        'farm',
      )).firstWhere((r) => r.id == 'second');
      expect(second.previousQuantity, 80);
      expect(second.quantityAfter, 100);
    },
  );

  test(
    'exact retries run once and stale competing edits fail atomically',
    () async {
      await repo.purchase(feed(50), 'first');
      await edit(60);
      await edit(60);
      await expectLater(edit(70), throwsFormatException);
      await expectLater(edit(70, request: 'different'), throwsFormatException);
      final results = await Future.wait([
        edit(
          80,
          revision: 1,
          request: 'one',
        ).then((_) => true).catchError((_) => false),
        edit(
          90,
          revision: 1,
          request: 'two',
        ).then((_) => true).catchError((_) => false),
      ]);
      expect(results.where((value) => value), hasLength(1));
      expect((await repo.editHistory('farm')).single.revision, 2);
    },
  );

  test(
    'worker cannot edit; manager edits own purchases without prices',
    () async {
      await repo.purchase(feed(50), 'first');
      await role('MANAGER');
      await expectLater(edit(60), throwsFormatException);
      await repo.purchase(feed(25), 'manager');
      await edit(30, receipt: 'manager');
      await expectLater(
        edit(
          35,
          receipt: 'manager',
          revision: 1,
          request: 'price',
          totalCost: 1400,
        ),
        throwsFormatException,
      );
      final rows = await repo.editHistory('farm');
      expect(rows.every((r) => r.totalCost == null), isTrue);
      expect(rows.firstWhere((r) => r.id == 'manager').canEdit, isTrue);
      expect(rows.firstWhere((r) => r.id == 'first').canEdit, isFalse);
      await role('WORKER');
      await expectLater(
        edit(35, receipt: 'manager', revision: 1, request: 'worker'),
        throwsFormatException,
      );
    },
  );

  test(
    'invalid quantity, unit, dates and farm leave inventory unchanged',
    () async {
      await repo.purchase(feed(50), 'first');
      for (final quantity in [
        0.0,
        -1.0,
        double.nan,
        double.infinity,
        .0001,
        1000000000.0,
      ]) {
        await expectLater(edit(quantity), throwsFormatException);
      }
      await expectLater(edit(60, unit: 'L'), throwsFormatException);
      await expectLater(
        repo.editPurchase(
          farmId: 'other',
          receiptId: 'first',
          quantity: 60,
          unit: 'kg',
          recordDate: today,
          expectedRevision: 0,
          request: 'wrong-farm',
        ),
        throwsFormatException,
      );
      await expectLater(
        repo.editPurchase(
          farmId: 'farm',
          receiptId: 'first',
          quantity: 60,
          unit: 'kg',
          recordDate: today.add(const Duration(days: 1)),
          expectedRevision: 0,
          request: 'future',
        ),
        throwsFormatException,
      );
      expect((await repo.stock('farm')).single.remaining, 50);
    },
  );

  test(
    'fractional-paise unit cost remains frozen across repeated quantity edits',
    () async {
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Other',
          name: 'Fraction',
          quantity: 3,
          unit: 'kg',
          price: 1,
          recordDate: today,
        ),
        'first',
      );
      await remove(1);
      await edit(4);
      await edit(3, revision: 1, request: 'again');
      expect(
        (await repo.stock('farm')).single.remainingValue,
        closeTo(2 / 3, 1e-10),
      );
      await remove(1, request: 'second-remove');
      expect(
        (await repo.stock('farm')).single.remainingValue,
        closeTo(1 / 3, 1e-10),
      );
    },
  );

  test(
    'unused quantity-only edits retain frozen rate for repeated edits and history previews',
    () async {
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Other',
          name: 'Fraction',
          quantity: 3,
          unit: 'kg',
          price: 1,
          recordDate: today,
        ),
        'first',
      );
      await edit(4);
      expect((await repo.stockHistory('farm')).single.totalPrice, 1.33);
      final unitCost =
          (await repo.editHistory('farm')).single.data['unit_cost'] as num;
      expect(unitCost, closeTo(1 / 3, 1e-10));
      await edit(6, revision: 1, request: 'six');
      expect((await repo.stockHistory('farm')).single.totalPrice, 2);
      expect((await repo.stock('farm')).single.remainingValue, 2);
    },
  );

  test(
    'PL purchase decrease cannot invalidate previous removal despite later restock',
    () async {
      final id = await plAdd(100);
      await pl.remove(
        StorePlRemoval(
          farmId: 'farm',
          date: today,
          quantity: 80,
          eachPrice: '1',
          totalPrice: '80',
        ),
        'pl-remove',
      );
      await plAdd(100, request: 'later');
      await expectLater(editPl(id, 50), throwsFormatException);
      expect((await pl.balance('farm')).totalPl, 120);
      await editPl(id, 80);
      expect((await pl.balance('farm')).totalPl, 100);
      expect((await pl.balance('farm')).remainingCost, '100.00');
    },
  );

  test('PL purchase edits preserve used rate and exact retries', () async {
    final id = await plAdd(100);
    await pl.remove(
      StorePlRemoval(
        farmId: 'farm',
        date: today,
        quantity: 30,
        eachPrice: '1',
        totalPrice: '30',
      ),
      'pl-remove',
    );
    await editPl(id, 120);
    await editPl(id, 120);
    expect((await pl.balance('farm')).remainingCost, '90.00');
    await editPl(id, 130, request: 'correct-price', revision: 1, total: '999');
    expect((await pl.balance('farm')).remainingCost, '768.46');
    expect(
      (await pl.editHistory('farm')).firstWhere((r) => r.id == id).revision,
      2,
    );
  });

  test(
    'PL fractional-paise landed rate stays stable across repeated quantity edits and usage',
    () async {
      final id = await plAdd(3, price: '.333333', total: '1');
      await editPl(id, 4);
      var history = (await pl.editHistory('farm')).single;
      expect(history.totalPrice, '1.33');
      expect(history.data['landed_unit_cost'] as num, closeTo(1 / 3, 1e-10));
      await editPl(id, 6, revision: 1, request: 'six');
      expect((await pl.balance('farm')).remainingCost, '2.00');
      await pl.remove(
        StorePlRemoval(
          farmId: 'farm',
          date: today,
          quantity: 3,
          eachPrice: '0',
          totalPrice: '0',
        ),
        'half',
      );
      await editPl(id, 9, revision: 2, request: 'nine');
      expect((await pl.balance('farm')).totalPl, 6);
      expect((await pl.balance('farm')).remainingCost, '2.00');
      history = (await pl.editHistory('farm')).firstWhere((r) => r.id == id);
      expect(history.totalPrice, '3.00');
      expect(history.data['landed_unit_cost'] as num, closeTo(1 / 3, 1e-10));
      await role('MANAGER');
      expect(
        (await pl.editHistory(
          'farm',
        )).every((r) => !r.data.containsKey('landed_unit_cost')),
        isTrue,
      );
    },
  );

  test(
    'unused PL explicit price resets frozen rate for later quantity-only edits',
    () async {
      final id = await plAdd(3, price: '.333333', total: '1');
      await editPl(id, 4);
      await editPl(id, 6, revision: 1, request: 'price', total: '3');
      expect(
        (await pl.editHistory('farm')).single.data['landed_unit_cost'],
        .5,
      );
      await editPl(id, 8, revision: 2, request: 'eight');
      expect((await pl.balance('farm')).remainingCost, '4.00');
    },
  );

  test('PL removal correction replays historical weighted costs', () async {
    await plAdd(100);
    final removed = await pl.remove(
      StorePlRemoval(
        farmId: 'farm',
        date: today,
        quantity: 40,
        eachPrice: '1',
        totalPrice: '40',
      ),
      'pl-remove',
    );
    await plAdd(100, price: '2', total: '200', request: 'later');
    await editPl(removed, 20);
    expect((await pl.balance('farm')).totalPl, 180);
    expect((await pl.balance('farm')).remainingCost, '280.00');
    await editPl(removed, 40, revision: 1, request: 'increase');
    expect((await pl.balance('farm')).totalPl, 160);
    expect((await pl.balance('farm')).remainingCost, '260.00');
  });

  test('PL purchased and bonus prefixes are protected separately', () async {
    final id = await plAdd(100, bonus: 20);
    await pl.save(
      StorePlRecord(
        farmId: 'farm',
        date: today,
        removing: true,
        purchasedPl: 50,
        bonusPl: 15,
        eachPrice: '0',
        totalPrice: '0',
        transportationCharges: '0',
      ),
      'remove-bonus',
    );
    await expectLater(editPl(id, 120, bonus: 10), throwsFormatException);
    expect((await pl.balance('farm')).bonusPl, 5);
  });

  test(
    'corrected feed purchase prices revalue mixed FIFO usage, removals and pond financials',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(pond.data),
      ]);
      await repo.purchase(feed(50), 'first');
      await repo.purchase(feed(25, price: 2000), 'second');
      await consume(60);
      await edit(50, totalCost: 4000);
      expect(
        (await DemoAppRepository().pondHistory(
          'pond',
        )).financials!.totalFeedCostRupees,
        4800,
      );
      await remove(5);
      await edit(
        25,
        receipt: 'second',
        request: 'second-price',
        totalCost: 2500,
      );
      final history = await DemoAppRepository().pondHistory('pond');
      expect(history.financials!.totalFeedCostRupees, 5000);
      expect(
        history.feedEntries.fold<double>(
          0,
          (sum, row) => sum + (row.costRupees ?? 0),
        ),
        5000,
      );
      expect((await repo.pondUsage('farm')).single['total_cost'], 5000);
      expect((await repo.stock('farm')).single.remainingValue, 1000);
      expect(
        (await repo.editHistory(
          'farm',
        )).firstWhere((r) => r.isRemoval).totalCost,
        500,
      );
      await consume(55);
      expect((await repo.stock('farm')).single.remainingValue, 1500);
    },
  );

  test(
    'corrected treatment prices revalue recorded application history and expenses',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(pond.data),
      ]);
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Other',
          name: 'Mineral',
          quantity: 10,
          unit: 'kg',
          price: 100,
          recordDate: today,
        ),
        'first',
      );
      final item = (await repo.stock('farm')).single;
      await repo.treatment(
        request: 'treat',
        pond: pond,
        date: today,
        item: item,
        quantity: 2,
      );
      await edit(10, totalCost: 200);
      final history = await DemoAppRepository().pondHistory('pond');
      expect(history.applications.single.amount, 40);
      expect(history.financials!.applicationExpensesRupees, 40);
      expect((await repo.stock('farm')).single.remainingValue, 160);
    },
  );

  test('corrected feed prices flow through saved nursery transfers', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(QuickInputRepository.pondsKey, [
      jsonEncode(pond.data),
    ]);
    await repo.purchase(feed(50), 'first');
    await consume(30);
    await prefs.setStringList('aqualedger.demo.nursery_transfers.v1', [
      jsonEncode({
        'id': 'shift',
        'source_pond_id': 'pond',
        'destination_pond_id': 'destination',
        'shift_date': seedDate(today),
        'source_original_stocked_pl': 10000,
        'pl_shifted': 5000,
        'feed_cost_rupees': 600,
        'application_cost_rupees': 0,
        'pl_cost_rupees': 0,
        'transport_cost_rupees': 0,
        'other_cost_rupees': 0,
      }),
    ]);
    expect(demoStoreTransfers(prefs).single['feed_cost_rupees'], 600);
    await edit(50, totalCost: 4000);
    expect(demoStoreTransfers(prefs).single['feed_cost_rupees'], 1200);
  });

  test(
    'unused receipt identity changes update brand, code, packaging and ledger snapshots',
    () async {
      await repo.purchase(feed(50), 'first');
      await repo.purchase(feed(20), 'later');
      final replacement = InventoryPurchase(
        farmId: 'farm',
        category: 'Feed',
        name: 'CP',
        brand: 'CP',
        feedCode: '7702',
        quantity: 3,
        unit: 'bags',
        packageWeight: 10,
        packageUnit: 'bags',
        price: 0,
      );
      await repo.editPurchase(
        farmId: 'farm',
        receiptId: 'first',
        quantity: 3,
        unit: 'bags',
        totalCost: 3000,
        replacementProduct: replacement,
        recordDate: today,
        expectedRevision: 0,
        request: 'identity',
      );
      final stock = await repo.stock('farm');
      final changed = stock.firstWhere((r) => r.data['brand'] == 'CP');
      expect(changed.remaining, 30);
      expect(changed.packageWeight, 10);
      expect(changed.feedCode, '7702');
      expect(
        stock.firstWhere((r) => r.data['brand'] == 'Avanti').remaining,
        20,
      );
      final rows = await repo.stockHistory('farm');
      final moved = rows.firstWhere((r) => r.id == 'first');
      expect(moved.name, contains('CP'));
      expect(moved.purchaseQuantity, 3);
      expect(moved.previousQuantity, 0);
      expect(moved.quantityAfter, 30);
      expect(rows.firstWhere((r) => r.id == 'later').previousQuantity, 0);
      expect(rows.firstWhere((r) => r.id == 'later').quantityAfter, 20);
      await repo.editPurchase(
        farmId: 'farm',
        receiptId: 'first',
        quantity: 3,
        unit: 'bags',
        totalCost: 3000,
        replacementProduct: replacement,
        recordDate: today,
        expectedRevision: 0,
        request: 'identity',
      );
      expect(
        (await repo.stock(
          'farm',
        )).firstWhere((r) => r.data['brand'] == 'CP').remaining,
        30,
      );
    },
  );

  test(
    'unused receipt may correct category and stock unit while used identity stays fixed',
    () async {
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Other',
          name: 'Wrong',
          quantity: 10,
          unit: 'kg',
          price: 100,
        ),
        'first',
      );
      final corrected = InventoryPurchase(
        farmId: 'farm',
        category: 'Chemicals',
        name: 'Correct Liquid',
        quantity: 5,
        unit: 'L',
        price: 0,
      );
      await repo.editPurchase(
        farmId: 'farm',
        receiptId: 'first',
        quantity: 5,
        unit: 'L',
        replacementProduct: corrected,
        recordDate: today,
        expectedRevision: 0,
        request: 'liquid',
      );
      final item = (await repo.stock(
        'farm',
      )).firstWhere((r) => r.category == 'Chemicals');
      expect(item.unit, 'L');
      expect(item.remaining, 5);
      await repo.removeStock(
        farmId: 'farm',
        productId: item.id,
        quantity: 1,
        unit: 'L',
        request: 'used',
      );
      expect(
        (await repo.editHistory(
          'farm',
        )).firstWhere((r) => r.id == 'first').canEditProduct,
        isFalse,
      );
      await expectLater(
        repo.editPurchase(
          farmId: 'farm',
          receiptId: 'first',
          quantity: 5,
          unit: 'L',
          replacementProduct: corrected,
          recordDate: today,
          expectedRevision: 1,
          request: 'identity-used',
        ),
        throwsFormatException,
      );
      expect(
        (await repo.stock(
          'farm',
        )).firstWhere((r) => r.category == 'Chemicals').remaining,
        4,
      );
    },
  );

  test(
    'moving an unused purchase into existing product history keeps unknown old balances explicit',
    () async {
      await repo.purchase(feed(50), 'first');
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Feed',
          name: 'CP',
          brand: 'CP',
          feedCode: '7702',
          quantity: 20,
          unit: 'kg',
          packageWeight: 10,
          packageUnit: 'bags',
          price: 1000,
        ),
        'cp',
      );
      final replacement = InventoryPurchase(
        farmId: 'farm',
        category: 'Feed',
        name: 'CP',
        brand: 'CP',
        feedCode: '7702',
        quantity: 10,
        unit: 'kg',
        packageWeight: 10,
        packageUnit: 'bags',
        price: 0,
      );
      await repo.editPurchase(
        farmId: 'farm',
        receiptId: 'first',
        quantity: 10,
        unit: 'kg',
        replacementProduct: replacement,
        recordDate: today,
        expectedRevision: 0,
        request: 'existing-target',
      );
      final history = await repo.stockHistory('farm');
      expect(
        history.firstWhere((r) => r.id == 'first').previousQuantity,
        isNull,
      );
      expect(history.firstWhere((r) => r.id == 'first').quantityAfter, isNull);
      expect(history.firstWhere((r) => r.id == 'cp').previousQuantity, 10);
      expect(history.firstWhere((r) => r.id == 'cp').quantityAfter, 30);
    },
  );

  test(
    'manager cannot change product identity or expose owner price controls',
    () async {
      await role('MANAGER');
      await repo.purchase(feed(50), 'first');
      final row = (await repo.editHistory('farm')).single;
      expect(row.canEdit, isTrue);
      expect(row.canEditProduct, isFalse);
      expect(row.canEditPrice, isFalse);
      await expectLater(
        repo.editPurchase(
          farmId: 'farm',
          receiptId: 'first',
          quantity: 10,
          unit: 'kg',
          replacementProduct: feed(10),
          recordDate: today,
          expectedRevision: 0,
          request: 'manager-identity',
        ),
        throwsFormatException,
      );
      expect((await repo.stock('farm')).single.remaining, 50);
    },
  );

  test(
    'editing a PL purchase preserves its original create request for late retries',
    () async {
      final id = await plAdd(100);
      await editPl(id, 120, total: '240');
      expect(await plAdd(100), id);
      expect((await pl.balance('farm')).totalPl, 120);
      expect((await pl.balance('farm')).remainingCost, '240.00');
    },
  );

  test(
    'PL purchase details are protected after nursery transfer',
    () async {
      final id = await plAdd(100);
      await pl.demoStocking(
        farm: 'farm',
        request: 'crop',
        total: 20,
        date: today,
        fromStore: true,
        cycleKeys: const [],
        create: (_) async => true,
      );
      await pl.demoEditStocking(
        farm: 'farm',
        crop: 'crop',
        request: 'return',
        purchased: 20,
        bonus: 0,
        total: 10,
        fromStore: true,
        landedCost: '20.00',
        cycleKeys: const [],
        save: (_) async => true,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode({
          ...pond.data,
          'current_crop_id': 'crop',
          'total_pl_price_rupees': 10,
        }),
      ]);
      await prefs.setStringList(QuickInputRepository.cyclesKey, [
        jsonEncode({
          'id': 'crop',
          'pond_id': 'pond',
          'from_store': true,
          'stocking_date': seedDate(pond.stockingDate!),
          'total_pl_price_rupees': 10,
        }),
      ]);
      await prefs.setStringList('aqualedger.demo.nursery_transfers.v1', [
        jsonEncode({
          'id': 'shift1',
          'source_pond_id': 'pond',
          'source_crop_id': 'crop',
          'destination_pond_id': 'child',
          'destination_crop_id': 'child-crop',
          'shift_date': seedDate(today),
          'source_original_stocked_pl': 10,
          'pl_shifted': 5,
          'pl_cost_rupees': 5,
          'transport_cost_rupees': 0,
          'other_cost_rupees': 0,
        }),
        jsonEncode({
          'id': 'shift2',
          'source_pond_id': 'child',
          'source_crop_id': 'child-crop',
          'destination_pond_id': 'grandchild',
          'destination_crop_id': 'grandchild-crop',
          'shift_date': seedDate(today),
          'crop_started_on': seedDate(today),
          'source_original_stocked_pl': 5,
          'pl_shifted': 2,
          'pl_cost_rupees': 2,
          'transport_cost_rupees': 0,
          'other_cost_rupees': 0,
        }),
      ]);
      final beforeLedger = prefs.getString('${StorePlRepository.demoKey}:demo');
      await expectLater(editPl(id, 100, total: '200'), throwsFormatException);
      expect(prefs.getString('${StorePlRepository.demoKey}:demo'), beforeLedger);
      expect((await pl.balance('farm')).totalPl, 90);
      expect((await pl.balance('farm')).remainingCost, '90.00');
    },
  );

  test('PL linked pond stocking stays protected from Manage Item', () async {
    await plAdd(100);
    await pl.demoStocking(
      farm: 'farm',
      request: 'crop',
      total: 20,
      date: today,
      fromStore: true,
      cycleKeys: const [],
      create: (_) async => true,
    );
    final row = (await pl.editHistory('farm')).firstWhere((r) => r.isRemoval);
    expect(row.canEdit, isFalse);
    await expectLater(editPl(row.id, 10), throwsFormatException);
  });

  test(
    'PL cycle returns and metadata-only edits stay protected in Manage Item',
    () async {
      await plAdd(100);
      await pl.demoStocking(
        farm: 'farm',
        request: 'crop',
        total: 20,
        date: today,
        fromStore: true,
        cycleKeys: const [],
        create: (_) async => true,
      );
      await pl.demoEditStocking(
        farm: 'farm',
        crop: 'crop',
        request: 'return',
        purchased: 20,
        bonus: 0,
        total: 10,
        fromStore: true,
        landedCost: '20.00',
        cycleKeys: const [],
        save: (_) async => true,
      );
      await pl.demoEditStocking(
        farm: 'farm',
        crop: 'crop',
        request: 'metadata',
        purchased: 10,
        bonus: 0,
        total: 10,
        fromStore: true,
        landedCost: '10.00',
        cycleKeys: const [],
        save: (_) async => true,
      );
      final rows = await pl.editHistory('farm');
      final returnRow = rows.firstWhere(
        (r) => r.data['crop_linked'] == true && r.quantity == 10,
      );
      expect(returnRow.canEdit, isFalse);
      expect(rows.firstWhere((r) => r.quantity == 0).canEdit, isFalse);
      await expectLater(editPl(returnRow.id, 5), throwsFormatException);
      expect((await pl.balance('farm')).totalPl, 90);
    },
  );

  test(
    'live edit RPCs preserve exact parameters and decimal PL prices',
    () async {
      final calls = <String, Map<String, dynamic>>{};
      final client = SupabaseClient(
        'https://example.invalid',
        'test',
        httpClient: MockClient((request) async {
          calls[request.url.path.split('/').last] = Map<String, dynamic>.from(
            jsonDecode(request.body) as Map,
          );
          return http.Response(
            jsonEncode('id'),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final live = InventoryRepository(demo: false, client: client);
      await live.editPurchase(
        farmId: 'farm',
        receiptId: 'receipt',
        quantity: 3,
        unit: 'bags',
        totalCost: 4500,
        recordDate: today,
        expectedRevision: 2,
        request: 'request',
      );
      await live.editRemoval(
        farmId: 'farm',
        removalId: 'removal',
        quantity: 10,
        unit: 'kg',
        recordDate: today,
        expectedRevision: 3,
        request: 'remove-request',
      );
      await StorePlRepository(demo: false, client: client).editRecord(
        farmId: 'farm',
        recordId: 'pl',
        date: today,
        purchasedPl: 100,
        bonusPl: 10,
        eachPrice: '.125678',
        totalPrice: '12.57',
        transportationCharges: '1.01',
        expectedRevision: 1,
        request: 'pl-request',
      );
      expect(calls['edit_inventory_purchase'], {
        'p_request': 'request',
        'p_farm': 'farm',
        'p_receipt': 'receipt',
        'p_quantity': 3.0,
        'p_unit': 'bags',
        'p_total_cost': 4500.0,
        'p_record_date': seedDate(today),
        'p_expected_revision': 2,
      });
      expect(calls['edit_inventory_removal']!['p_removal'], 'removal');
      expect(
        calls['edit_inventory_removal']!.containsKey('p_total_cost'),
        isFalse,
      );
      expect(calls['edit_store_pl_record']!['p_each_price'], '0.125678');
      expect(calls['edit_store_pl_record']!['p_transport'], '1.01');
      await live.editPurchase(
        farmId: 'farm',
        receiptId: 'receipt',
        quantity: 3,
        unit: 'bags',
        replacementProduct: InventoryPurchase(
          farmId: 'farm',
          category: 'Feed',
          name: 'CP',
          brand: 'CP',
          feedCode: '7702',
          quantity: 3,
          unit: 'bags',
          packageWeight: 10,
          packageUnit: 'bags',
          price: 0,
        ),
        recordDate: today,
        expectedRevision: 3,
        request: 'replacement',
      );
      expect(calls['edit_inventory_purchase']!['p_product'], {
        'category': 'Feed',
        'name': 'CP',
        'brand': 'CP',
        'feed_code': '7702',
        'package_weight': 10.0,
        'package_unit': 'bags',
      });
    },
  );

  test('live edit history paginates and deduplicates same kind only', () async {
    final offsets = <int>[];
    Map<String, dynamic> row(String id, String kind) => {
      'id': id,
      'kind': kind,
      'category': 'Other',
      'name': 'Item',
      'quantity': 1,
      'unit': 'kg',
    };
    final client = SupabaseClient(
      'https://example.invalid',
      'test',
      httpClient: MockClient((request) async {
        final body = jsonDecode(request.body) as Map;
        final offset = body['p_offset'] as int;
        offsets.add(offset);
        expect(body['p_farm'], 'farm');
        return http.Response(
          jsonEncode(
            offset == 0
                ? [for (var i = 0; i < 100; i++) row('$i', 'purchase')]
                : [row('99', 'purchase'), row('99', 'removal')],
          ),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    final rows = await InventoryRepository(
      demo: false,
      client: client,
    ).editHistory('farm');
    expect(rows, hasLength(101));
    expect(offsets, [0, 100]);
  });
}
