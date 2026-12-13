import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late InventoryRepository repo;
  final today = DateTime.now();
  final pond = QuickPond({
    'id': 'pond',
    'name': 'Pond A',
    'farm_id': 'farm',
    'status': 'ACTIVE',
    'stocking_date': seedDate(today.subtract(const Duration(days: 10))),
    'purchased_pl': 10000,
    'bonus_pl': 0,
    'area_square_meters': 4000,
  });
  InventoryPurchase purchase({
    String category = 'Feed',
    double size = 25,
    String pack = 'bags',
    String unit = 'kg',
    double quantity = 10,
    String farm = 'farm',
    double price = 1000,
  }) => InventoryPurchase(
    farmId: farm,
    category: category,
    name: category == 'Feed' ? 'CP' : 'XYZ',
    brand: category == 'Feed' ? 'CP' : null,
    feedNumber: category == 'Feed' ? 2 : null,
    quantity: quantity,
    unit: unit,
    packageWeight: size,
    packageUnit: pack,
    price: price,
  );
  Future<void> consume(double quantity) async {
    final item = (await repo.stock('farm')).single;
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

  setUp(() {
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [jsonEncode(pond.data)],
    });
    repo = InventoryRepository(demo: true);
  });

  test(
    'same names have independent pack variants; exact definitions reuse their ID',
    () async {
      await repo.purchase(
        purchase(category: 'Probiotics', size: 1, pack: 'bottles'),
        'bottle',
      );
      await repo.purchase(
        purchase(category: 'Probiotics', size: 2, pack: 'buckets'),
        'bucket',
      );
      await repo.purchase(
        purchase(category: 'Probiotics', size: 1, pack: 'bottles', unit: 'L'),
        'liquid',
      );
      await repo.purchase(
        purchase(category: 'Probiotics', size: 1, pack: 'bottles'),
        'repeat',
      );
      final stock = await repo.stock('farm');
      expect(stock, hasLength(3));
      expect(
        stock
            .singleWhere((p) => p.unit == 'kg' && p.packageUnit == 'bottles')
            .remaining,
        20,
      );
      expect(stock.map((p) => p.variantLabel).toSet(), hasLength(3));
    },
  );

  test(
    'correcting original packaging changes only that receipt and recalculates its rate',
    () async {
      await repo.purchase(
        purchase(category: 'Probiotics', size: 1, pack: 'bottles'),
        'wrong',
      );
      await repo.purchase(
        purchase(category: 'Probiotics', size: 1, pack: 'bottles'),
        'other',
      );
      final replacement = purchase(
        category: 'Probiotics',
        size: 2,
        pack: 'bottles',
        quantity: 20,
      );
      await repo.editPurchase(
        farmId: 'farm',
        receiptId: 'wrong',
        quantity: 20,
        unit: 'kg',
        totalCost: 1000,
        replacementProduct: replacement,
        recordDate: today,
        expectedRevision: 0,
        request: 'correct',
      );
      final stock = await repo.stock('farm');
      expect(stock.singleWhere((p) => p.packageWeight == 1).remaining, 10);
      expect(stock.singleWhere((p) => p.packageWeight == 2).remaining, 20);
      expect(
        stock.singleWhere((p) => p.packageWeight == 2).remainingValue,
        1000,
      );
    },
  );

  test(
    'custom package names reuse their variant across spacing and case aliases',
    () async {
      await repo.purchase(
        purchase(category: 'Probiotics', pack: 'Big Sack', size: 1),
        'first',
      );
      await repo.purchase(
        purchase(category: 'Probiotics', pack: ' BIG  SACK ', size: 1),
        'second',
      );
      expect(await repo.stock('farm'), hasLength(1));
      expect((await repo.stock('farm')).single.remaining, 20);
    },
  );

  test(
    'blocked stock retains physical quantity and value while FIFO uses another receipt',
    () async {
      await repo.purchase(purchase(), 'first');
      await repo.purchase(purchase(), 'second');
      await repo.setPurchaseBlocked(
        farmId: 'farm',
        receiptId: 'first',
        blocked: true,
        expectedRevision: 0,
        request: 'block',
      );
      await repo.setPurchaseBlocked(
        farmId: 'farm',
        receiptId: 'first',
        blocked: true,
        expectedRevision: 0,
        request: 'block',
      );
      await consume(4);
      final stock = (await repo.stock('farm')).single;
      expect(stock.remaining, 16);
      expect(stock.available, 6);
      expect(stock.blocked, 10);
      expect(stock.remainingValue, 640);
      expect((await repo.purchaseDependencies('farm', 'first')).items, isEmpty);
      expect(
        (await repo.purchaseDependencies(
          'farm',
          'second',
        )).items.single.quantity,
        4,
      );
      await expectLater(consume(11), throwsFormatException);
      expect((await repo.stock('farm')).single.remaining, 16);
      await expectLater(
        repo.setPurchaseBlocked(
          farmId: 'farm',
          receiptId: 'first',
          blocked: false,
          expectedRevision: 0,
          request: 'stale',
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'manual reversal returns lots then permits deleting a previously used receipt',
    () async {
      await repo.purchase(purchase(), 'receipt');
      await consume(1);
      final entry = (await repo.recordEntries(
        pond,
        feed: true,
        date: today,
      )).single;
      await repo.deleteRecordEntry(pond, entry, feed: true);
      expect(
        (await repo.purchaseDependencies('farm', 'receipt')).canDelete,
        isTrue,
      );
      await repo.deletePurchase(
        farmId: 'farm',
        receiptId: 'receipt',
        expectedRevision: 0,
        request: 'delete',
      );
      expect(await repo.stockHistory('farm'), isEmpty);
    },
  );

  test(
    'closed-cycle costs and records are protected but remaining stock can be blocked',
    () async {
      await repo.purchase(purchase(), 'receipt');
      await consume(1);
      final entry = (await repo.recordEntries(
        pond,
        feed: true,
        date: today,
      )).single;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode({...pond.data, 'status': 'CLOSED'}),
      ]);
      expect(
        (await repo.purchaseDependencies('farm', 'receipt')).protected,
        isTrue,
      );
      expect((await repo.editHistory('farm')).single.canEdit, isFalse);
      await expectLater(
        repo.editPurchase(
          farmId: 'farm',
          receiptId: 'receipt',
          quantity: 10,
          unit: 'kg',
          totalCost: 0,
          recordDate: today,
          expectedRevision: 0,
          request: 'zero-price',
        ),
        throwsFormatException,
      );
      await expectLater(
        repo.deleteRecordEntry(pond, entry, feed: true),
        throwsFormatException,
      );
      await repo.setPurchaseBlocked(
        farmId: 'farm',
        receiptId: 'receipt',
        blocked: true,
        expectedRevision: 0,
        request: 'block',
      );
      expect((await repo.stock('farm')).single.blocked, 9);
    },
  );

  test(
    'retiring a pack stops new purchases and restoration keeps its existing stock',
    () async {
      await repo.purchase(purchase(), 'receipt');
      final item = (await repo.stock('farm')).single;
      await repo.setVariantRetired(
        farmId: 'farm',
        productId: item.id,
        retired: true,
      );
      await expectLater(
        repo.purchase(purchase(), 'new'),
        throwsFormatException,
      );
      expect((await repo.stock('farm')).single.remaining, 10);
      await repo.setVariantRetired(
        farmId: 'farm',
        productId: item.id,
        retired: false,
      );
      await repo.purchase(purchase(), 'new');
      expect((await repo.stock('farm')).single.remaining, 20);
    },
  );

  test(
    'stock removal reversal is idempotent and restores its supplying receipts',
    () async {
      await repo.purchase(purchase(), 'receipt');
      final item = (await repo.stock('farm')).single;
      await repo.removeStock(
        farmId: 'farm',
        productId: item.id,
        quantity: 2,
        unit: 'kg',
        request: 'remove',
      );
      final dependency = (await repo.purchaseDependencies(
        'farm',
        'receipt',
      )).items.single;
      expect(dependency.kind, 'Removal');
      await repo.reverseRemoval(
        farmId: 'farm',
        removalId: dependency.id,
        expectedRevision: 0,
        request: 'reverse',
      );
      await repo.reverseRemoval(
        farmId: 'farm',
        removalId: dependency.id,
        expectedRevision: 0,
        request: 'reverse',
      );
      expect((await repo.stock('farm')).single.remaining, 10);
      expect(
        (await repo.purchaseDependencies('farm', 'receipt')).canDelete,
        isTrue,
      );
    },
  );

  test('reset starts empty, removes setup and isolates other farms', () async {
    await repo.purchase(purchase(), 'receipt');
    await consume(1);
    final staleItem = (await repo.stock('farm')).single;
    await repo.purchase(purchase(farm: 'other'), 'foreign');
    final prefs = await SharedPreferences.getInstance();
    const organizationKey = 'aqualedger.pond-organization.v1:demo';
    await prefs.setString(
      organizationKey,
      jsonEncode({
        'blocks': [
          {
            'id': 'block',
            'name': 'Block A',
            'pond_ids': ['pond'],
          },
        ],
        'starred_pond_ids': ['pond'],
        'starred_shared_codes': [],
      }),
    );
    final reset = FarmResetRepository(repo);
    final farm = const FarmChoice('farm', 'My farm');
    expect((await reset.preview(farm)).count('purchases'), 1);
    final next = await reset.reset(
      farm: farm,
      confirmation: 'My farm',
      request: 'reset',
    );
    expect(
      await reset.reset(farm: farm, confirmation: 'My farm', request: 'reset'),
      next,
    );
    expect(await repo.stock(next), isEmpty);
    expect((await repo.stock('other')).single.remaining, 10);
    expect(await QuickInputRepository(demo: true).ponds(), isEmpty);
    final organization = jsonDecode(prefs.getString(organizationKey)!) as Map;
    expect(organization['blocks'], isEmpty);
    expect(organization['starred_pond_ids'], isEmpty);
    await expectLater(
      repo.saveFeed(
        pond: pond,
        date: today,
        productId: staleItem.feedProductId,
        inventoryProductId: staleItem.id,
        sessions: const [null, null, null, null],
        total: 1,
        feedingTime: '08:00',
        notes: '',
      ),
      throwsFormatException,
    );
    await expectLater(
      repo.purchase(purchase(), 'stale'),
      throwsFormatException,
    );
    await repo.purchase(purchase(farm: next), 'fresh');
    expect((await repo.stock(next)).single.remaining, 10);
  });

  test(
    'manager cannot delete purchases, block stock, retire variants or reset farm',
    () async {
      await repo.purchase(purchase(), 'receipt');
      final item = (await repo.stock('farm')).single;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('aqualedger.demo.account-phone.v1', '919999999999');
      await prefs.setString('aqualedger.demo.role.919999999999.v1', 'MANAGER');
      await expectLater(
        repo.deletePurchase(
          farmId: 'farm',
          receiptId: 'receipt',
          expectedRevision: 0,
          request: 'delete',
        ),
        throwsFormatException,
      );
      await expectLater(
        repo.setPurchaseBlocked(
          farmId: 'farm',
          receiptId: 'receipt',
          blocked: true,
          expectedRevision: 0,
          request: 'block',
        ),
        throwsFormatException,
      );
      await expectLater(
        repo.setVariantRetired(
          farmId: 'farm',
          productId: item.id,
          retired: true,
        ),
        throwsFormatException,
      );
      await expectLater(
        FarmResetRepository(repo).reset(
          farm: const FarmChoice('farm', 'My farm'),
          confirmation: 'My farm',
          request: 'reset',
        ),
        throwsFormatException,
      );
    },
  );
}
