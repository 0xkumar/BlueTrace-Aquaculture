import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final shiftDay = today.subtract(const Duration(days: 2));
  late InventoryRepository repo;
  late InventoryItem feedItem, treatmentItem;
  late QuickPond source, destination;

  Future<void> transfer({bool chain = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('aqualedger.demo.nursery_transfers.v1', [
      jsonEncode({
        'source_crop_id': 'crop-a',
        'destination_crop_id': 'crop-b',
        'shift_date': seedDate(shiftDay),
      }),
      if (chain)
        jsonEncode({
          'source_crop_id': 'crop-b',
          'destination_crop_id': 'crop-c',
          'shift_date': seedDate(today.subtract(const Duration(days: 1))),
        }),
    ]);
  }

  PondRecordEntry entry(
    bool feed,
    String id,
    DateTime date, {
    double quantity = 2,
    String? revision,
  }) => PondRecordEntry(
    id: id,
    date: date,
    name: feed ? feedItem.name : treatmentItem.name,
    quantity: quantity,
    session: feed ? 1 : null,
    inventoryProductId: feed ? feedItem.id : treatmentItem.id,
    expectedRevision: revision,
  );

  setUp(() async {
    source = QuickPond({
      'id': 'a',
      'name': 'Pond A',
      'farm_id': 'farm',
      'status': 'ACTIVE',
      'stocking_date': seedDate(today.subtract(const Duration(days: 10))),
      'current_crop_id': 'crop-a',
      'purchased_pl': 10000,
      'bonus_pl': 0,
      'area_square_meters': 4000,
    });
    destination = QuickPond({
      ...source.data,
      'id': 'b',
      'name': 'Pond B',
      'stocking_date': seedDate(shiftDay),
      'current_crop_id': 'crop-b',
    });
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode(source.data),
        jsonEncode(destination.data),
      ],
      QuickInputRepository.cyclesKey: [
        for (final pond in [source, destination])
          jsonEncode({
            'id': pond.data['current_crop_id'],
            'pond_id': pond.id,
            'stocking_date': seedDate(pond.stockingDate!),
            'closed_at': null,
          }),
      ],
    });
    repo = InventoryRepository(demo: true);
    for (final feed in [true, false]) {
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          recordDate: today.subtract(const Duration(days: 10)),
          category: feed ? 'Feed' : 'Probiotics',
          name: feed ? 'CP' : 'Bio',
          brand: feed ? 'CP' : null,
          feedNumber: feed ? 2 : null,
          quantity: 100,
          unit: 'kg',
          packageWeight: 1,
          packageUnit: 'bags',
          price: 1000,
        ),
        feed ? 'feed-receipt' : 'bio-receipt',
      );
    }
    final stock = await repo.stock('farm');
    feedItem = stock.singleWhere((item) => item.category == 'Feed');
    treatmentItem = stock.singleWhere((item) => item.category != 'Feed');
  });

  for (final feed in [true, false]) {
    test(
      'ongoing ${feed ? 'feed' : 'treatment'} can be added, corrected and deleted in both ponds',
      () async {
        await transfer();
        for (final pond in [source, destination]) {
          final date = pond.id == 'a' ? today : shiftDay;
          final first = (await repo.saveRecordEntries(pond, [
            entry(feed, 'entry-${pond.id}', date),
          ], feed: feed)).single;
          final updated = (await repo.saveRecordEntries(pond, [
            entry(feed, first.id, date, quantity: 3, revision: first.revision),
          ], feed: feed)).single;
          expect(updated.quantity, 3);
          await repo.deleteRecordEntry(pond, updated, feed: feed);
          expect(
            await repo.recordEntries(pond, feed: feed, date: date),
            isEmpty,
          );
        }
        expect(
          (await repo.stock('farm')).every((item) => item.remaining == 100),
          isTrue,
        );
      },
    );

    test(
      'source ${feed ? 'feed' : 'treatment'} transfer window rejects additions and historical changes atomically',
      () async {
        final saved = (await repo.saveRecordEntries(source, [
          entry(feed, 'historical', shiftDay),
        ], feed: feed)).single;
        await transfer();
        final prefs = await SharedPreferences.getInstance();
        final before = prefs.getString(InventoryRepository.demoKey);
        await expectLater(
          repo.saveRecordEntries(source, [
            entry(feed, 'new-backdated', shiftDay, quantity: 3),
          ], feed: feed),
          throwsFormatException,
        );
        await expectLater(
          repo.saveRecordEntries(source, [
            entry(
              feed,
              saved.id,
              shiftDay,
              quantity: 3,
              revision: saved.revision,
            ),
          ], feed: feed),
          throwsFormatException,
        );
        await expectLater(
          repo.deleteRecordEntry(source, saved, feed: feed),
          throwsFormatException,
        );
        expect(prefs.getString(InventoryRepository.demoKey), before);
        expect(
          (await repo.recordEntries(
            source,
            feed: feed,
            date: shiftDay,
          )).single.quantity,
          2,
        );
        expect(
          (await repo.purchaseDependencies(
            'farm',
            feed ? 'feed-receipt' : 'bio-receipt',
          )).protected,
          isTrue,
        );
      },
    );
  }

  test('moving a treatment into the protected window is rejected', () async {
    await transfer();
    final saved = (await repo.saveRecordEntries(source, [
      entry(false, 'ongoing', today),
    ], feed: false)).single;
    await expectLater(
      repo.saveRecordEntries(source, [
        entry(false, saved.id, shiftDay, revision: saved.revision),
      ], feed: false),
      throwsFormatException,
    );
    expect(
      (await repo.recordEntries(source, feed: false, date: today)).single.date,
      today,
    );
  });

  test(
    'a later outgoing transfer freezes destination history while ongoing records stay writable',
    () async {
      await transfer();
      final old = (await repo.saveRecordEntries(destination, [
        entry(true, 'before-chain', shiftDay),
      ], feed: true)).single;
      await transfer(chain: true);
      await expectLater(
        repo.deleteRecordEntry(destination, old, feed: true),
        throwsFormatException,
      );
      final saved = await repo.saveRecordEntries(destination, [
        entry(true, 'after-chain', today),
      ], feed: true);
      expect(saved.single.quantity, 2);
    },
  );

  test('a stale active pond cannot add usage after its cycle closes', () async {
    await transfer();
    final prefs = await SharedPreferences.getInstance();
    final cycles = (prefs.getStringList(
      QuickInputRepository.cyclesKey,
    )!).map((raw) => jsonDecode(raw) as Map<String, dynamic>).toList();
    cycles.singleWhere((c) => c['id'] == 'crop-b')['closed_at'] = now
        .toIso8601String();
    await prefs.setStringList(
      QuickInputRepository.cyclesKey,
      cycles.map(jsonEncode).toList(),
    );
    await expectLater(
      repo.saveRecordEntries(destination, [
        entry(true, 'closed', today),
      ], feed: true),
      throwsFormatException,
    );
    expect(
      (await repo.stock('farm')).every((item) => item.remaining == 100),
      isTrue,
    );
  });
}
