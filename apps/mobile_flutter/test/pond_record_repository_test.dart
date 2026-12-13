import 'dart:convert';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'record_form_test_support.dart';

void main() {
  setUp(seedRecordPond);
  final date = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    DateTime.now().day,
  );
  PondRecordEntry entry({
    String? id,
    int session = 1,
    String? item,
    String name = 'Outside',
    double quantity = 2,
    String? revision,
    DateTime? applied,
  }) => PondRecordEntry(
    id: id ?? const Uuid().v4(),
    date: applied ?? date,
    name: name,
    quantity: quantity,
    session: session,
    inventoryProductId: item,
    expectedRevision: revision,
  );
  test('a failed batch leaves every entry and receipt unchanged', () async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(recordFeedPurchase(), 'purchase');
    final item = (await repo.stock('farm')).single;
    await expectLater(
      repo.saveRecordEntries(testRecordPond(), [
        entry(item: item.id),
        entry(session: 2, item: item.id, quantity: 101),
      ], feed: true),
      throwsFormatException,
    );
    expect((await repo.stock('farm')).single.remaining, 100);
    expect(
      (await repo.recordEntries(testRecordPond(), feed: true, date: date)),
      isEmpty,
    );
  });
  test(
    'lost-response retries and later corrections do not deduct twice',
    () async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordFeedPurchase(), 'purchase');
      final item = (await repo.stock('farm')).single;
      final value = entry(item: item.id, quantity: 10);
      final first = (await repo.saveRecordEntries(testRecordPond(), [
        value,
      ], feed: true)).single;
      await repo.saveRecordEntries(testRecordPond(), [value], feed: true);
      expect((await repo.stock('farm')).single.remaining, 90);
      await repo.saveRecordEntries(testRecordPond(), [
        entry(
          id: value.id,
          item: item.id,
          quantity: 15,
          revision: (await repo.recordEntries(
            testRecordPond(),
            feed: true,
            date: date,
          )).single.revision,
        ),
      ], feed: true);
      expect((await repo.stock('farm')).single.remaining, 85);
      await expectLater(
        repo.saveRecordEntries(testRecordPond(), [
          entry(
            id: value.id,
            item: item.id,
            quantity: 17,
            revision: first.revision,
          ),
        ], feed: true),
        throwsFormatException,
      );
      expect((await repo.stock('farm')).single.remaining, 85);
    },
  );
  test('new outside feed is rejected without changing any records', () async {
    final repo = InventoryRepository(demo: true);
    final value = entry();
    await expectLater(
      repo.saveRecordEntries(testRecordPond(), [value], feed: true),
      throwsFormatException,
    );
    expect(
      (await repo.recordEntries(testRecordPond(), feed: true, date: date)),
      isEmpty,
    );
  });
  test('multiple feedings share the available balance atomically', () async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(recordFeedPurchase(), 'purchase');
    final item = (await repo.stock('farm')).single;
    await expectLater(
      repo.saveRecordEntries(testRecordPond(), [
        entry(item: item.id, quantity: 60),
        entry(session: 2, item: item.id, quantity: 41),
      ], feed: true),
      throwsFormatException,
    );
    expect((await repo.stock('farm')).single.remaining, 100);
    expect(
      await repo.recordEntries(testRecordPond(), feed: true, date: date),
      isEmpty,
    );
    final saved = await repo.saveRecordEntries(testRecordPond(), [
      entry(item: item.id, quantity: 60),
      entry(session: 2, item: item.id, quantity: 40),
    ], feed: true);
    expect((await repo.stock('farm')).single.remaining, 0);
    await repo.saveRecordEntries(testRecordPond(), [
      entry(
        id: saved.first.id,
        item: item.id,
        quantity: 50,
        revision: saved.first.revision,
      ),
      entry(
        id: saved.last.id,
        session: 2,
        item: item.id,
        quantity: 50,
        revision: saved.last.revision,
      ),
    ], feed: true);
    expect((await repo.stock('farm')).single.remaining, 0);
  });
  test(
    'historical outside feed stays readable and needs a Store product to edit',
    () async {
      final repo = InventoryRepository(demo: true);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.feedKey, [
        jsonEncode({
          'id': 'historical',
          'pond_id': 'pond',
          'feed_date': date.toIso8601String().substring(0, 10),
          'session_number': 1,
          'quantity_kg': 2,
          'feed_product_id': 'outside-catalog',
          'feed_products': {
            'brand': '',
            'product_name': 'Historical outside feed',
          },
          'updated_at': '2026-10-01T00:00:00.000Z',
        }),
      ]);
      final historical = (await repo.recordEntries(
        testRecordPond(),
        feed: true,
        date: date,
      )).single;
      expect(historical.name, 'Historical outside feed');
      expect(historical.fromStore, isFalse);
      await expectLater(
        repo.saveRecordEntries(testRecordPond(), [
          entry(id: historical.id, quantity: 3, revision: historical.revision),
        ], feed: true),
        throwsFormatException,
      );
      expect(
        (await repo.recordEntries(
          testRecordPond(),
          feed: true,
          date: date,
        )).single.quantity,
        2,
      );
      await repo.purchase(recordFeedPurchase(), 'purchase');
      final item = (await repo.stock('farm')).single;
      await repo.saveRecordEntries(testRecordPond(), [
        entry(
          id: historical.id,
          item: item.id,
          quantity: 3,
          revision: historical.revision,
        ),
      ], feed: true);
      expect((await repo.stock('farm')).single.remaining, 97);
      expect(
        (await repo.recordEntries(
          testRecordPond(),
          feed: true,
          date: date,
        )).single.fromStore,
        isTrue,
      );
    },
  );
  test(
    'switching a Store treatment to outside is rejected without changing its lots',
    () async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Chemicals',
          name: 'Pond care',
          quantity: 10,
          unit: 'L',
          price: 1000,
        ),
        'purchase',
      );
      final item = (await repo.stock('farm')).single;
      final saved = (await repo.saveRecordEntries(testRecordPond(), [
        entry(item: item.id, quantity: 3),
      ], feed: false)).single;
      final prefs = await SharedPreferences.getInstance();
      final records = prefs.getStringList('aqualedger.demo.applications.v1');
      final inventory = prefs.getString(InventoryRepository.demoKey);
      await expectLater(
        repo.saveRecordEntries(testRecordPond(), [
          entry(
            id: saved.id,
            quantity: 2,
            name: 'Outside care',
            revision: saved.revision,
          ),
        ], feed: false),
        throwsFormatException,
      );
      expect((await repo.stock('farm')).single.remaining, 7);
      expect(prefs.getStringList('aqualedger.demo.applications.v1'), records);
      expect(prefs.getString(InventoryRepository.demoKey), inventory);
    },
  );
  test(
    'legacy daily allocation is adopted when another feeding is added',
    () async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordFeedPurchase(), 'purchase');
      final item = (await repo.stock('farm')).single;
      await repo.saveFeed(
        pond: testRecordPond(),
        date: date,
        productId: item.feedProductId,
        inventoryProductId: item.id,
        sessions: [2, 3, 0, 0],
        total: 5,
        feedingTime: '08:00',
        notes: '',
      );
      await repo.recordEntries(testRecordPond(), feed: true, date: date);
      await repo.saveRecordEntries(testRecordPond(), [
        entry(session: 3, item: item.id, quantity: 1),
      ], feed: true);
      expect((await repo.stock('farm')).single.remaining, 94);
      expect(
        (await QuickInputRepository(demo: true).feedDay('pond', date)).total,
        6,
      );
    },
  );
  test('dates and quantities are validated before writing', () async {
    final repo = InventoryRepository(demo: true);
    for (final value in [
      entry(quantity: 0),
      entry(quantity: -1),
      entry(quantity: 1.1234),
      entry(applied: date.add(const Duration(days: 1))),
    ]) {
      await expectLater(
        repo.saveRecordEntries(testRecordPond(), [value], feed: true),
        throwsFormatException,
      );
    }
    expect(
      (await repo.recordEntries(testRecordPond(), feed: true, date: date)),
      isEmpty,
    );
  });
}
