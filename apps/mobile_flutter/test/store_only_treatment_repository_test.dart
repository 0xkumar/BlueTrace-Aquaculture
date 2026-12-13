import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'record_form_test_support.dart';

void main() {
  setUp(seedRecordPond);
  final india = DateTime.now().toUtc().add(
    const Duration(hours: 5, minutes: 30),
  );
  final date = DateTime(india.year, india.month, india.day);
  PondRecordEntry treatment({
    String? id,
    String? product,
    String name = 'Pond care',
    double quantity = 2,
    String? revision,
  }) => PondRecordEntry(
    id: id ?? const Uuid().v4(),
    date: date,
    name: name,
    quantity: quantity,
    inventoryProductId: product,
    expectedRevision: revision,
  );

  for (final product in <String?>[null, '', ' ']) {
    test('treatment requires Store before live RPC: $product', () async {
      var calls = 0;
      final client = SupabaseClient(
        'https://example.invalid',
        'test',
        httpClient: MockClient((request) async {
          calls++;
          return http.Response('[]', 200);
        }),
      );
      addTearDown(client.dispose);
      await expectLater(
        InventoryRepository(demo: false, client: client).saveRecordEntries(
          testRecordPond(),
          [treatment(product: product)],
          feed: false,
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'Store selection requirement',
            contains('Select a treatment product from this farm’s Store.'),
          ),
        ),
      );
      expect(calls, 0);
    });
  }

  test(
    'live treatment submits its selected Store identity atomically',
    () async {
      final value = treatment(product: 'stored-probiotic');
      var calls = 0;
      final client = SupabaseClient(
        'https://example.invalid',
        'test',
        httpClient: MockClient((request) async {
          calls++;
          expect(request.url.path, '/rest/v1/rpc/save_pond_record_entries');
          final payload = jsonDecode(request.body) as Map;
          expect(payload['p_feed'], isFalse);
          final saved = (payload['p_entries'] as List).single as Map;
          expect(saved['inventory_product_id'], 'stored-probiotic');
          expect(saved['quantity'], 2);
          return http.Response(
            jsonEncode([saved]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final saved = await InventoryRepository(
        demo: false,
        client: client,
      ).saveRecordEntries(testRecordPond(), [value], feed: false);
      expect(calls, 1);
      expect(saved.single.inventoryProductId, 'stored-probiotic');
    },
  );

  test(
    'treatment rejects Feed, another farm and missing Store products',
    () async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordFeedPurchase(), 'feed-purchase');
      await repo.purchase(
        InventoryPurchase(
          farmId: 'other-farm',
          category: 'Chemicals',
          name: 'Other care',
          quantity: 10,
          unit: 'L',
          price: 100,
        ),
        'other-purchase',
      );
      final feed = (await repo.stock('farm')).single;
      final other = (await repo.stock('other-farm')).single;
      for (final id in [feed.id, other.id, 'missing-product']) {
        await expectLater(
          repo.saveRecordEntries(testRecordPond(), [
            treatment(product: id),
          ], feed: false),
          throwsFormatException,
        );
      }
      expect(await repo.recordEntries(testRecordPond(), feed: false), isEmpty);
      expect((await repo.stock('farm')).single.remaining, 100);
      expect((await repo.stock('other-farm')).single.remaining, 10);
    },
  );

  test('an insufficient treatment batch changes no records or stock', () async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(recordTreatmentPurchase(), 'purchase');
    final item = (await repo.stock('farm')).single;
    final prefs = await SharedPreferences.getInstance();
    final before = prefs.getString(InventoryRepository.demoKey);
    await expectLater(
      repo.saveRecordEntries(testRecordPond(), [
        treatment(product: item.id, quantity: 60),
        treatment(product: item.id, quantity: 41),
      ], feed: false),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'stock validation',
          contains('Not enough stock'),
        ),
      ),
    );
    expect(prefs.getString(InventoryRepository.demoKey), before);
    expect(await repo.recordEntries(testRecordPond(), feed: false), isEmpty);
    expect((await repo.stock('farm')).single.remaining, 100);
  });

  test(
    'an insufficient treatment can be saved after Store replenishment',
    () async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordTreatmentPurchase(), 'initial-purchase');
      final item = (await repo.stock('farm')).single;
      final draft = treatment(product: item.id, quantity: 101);
      await expectLater(
        repo.saveRecordEntries(testRecordPond(), [draft], feed: false),
        throwsFormatException,
      );
      await repo.purchase(
        recordTreatmentPurchase(quantity: 10),
        'refill-purchase',
      );
      final saved = await repo.saveRecordEntries(testRecordPond(), [
        draft,
      ], feed: false);
      expect(saved.single.id, draft.id);
      expect(saved.single.quantity, 101);
      expect((await repo.stock('farm')).single.remaining, 9);
    },
  );

  test(
    'treatments retry safely and can redistribute fully allocated stock',
    () async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordTreatmentPurchase(), 'purchase');
      final item = (await repo.stock('farm')).single;
      final first = treatment(product: item.id, quantity: 60);
      final second = treatment(product: item.id, quantity: 40);
      await repo.saveRecordEntries(testRecordPond(), [
        first,
        second,
      ], feed: false);
      await repo.saveRecordEntries(testRecordPond(), [
        first,
        second,
      ], feed: false);
      expect((await repo.stock('farm')).single.remaining, 0);
      await expectLater(
        repo.saveRecordEntries(testRecordPond(), [
          treatment(product: item.id, quantity: 1),
        ], feed: false),
        throwsFormatException,
      );
      final saved = await repo.recordEntries(testRecordPond(), feed: false);
      final savedFirst = saved.singleWhere((entry) => entry.id == first.id);
      final savedSecond = saved.singleWhere((entry) => entry.id == second.id);
      await repo.saveRecordEntries(testRecordPond(), [
        treatment(
          id: first.id,
          product: item.id,
          quantity: 50,
          revision: savedFirst.revision,
        ),
        treatment(
          id: second.id,
          product: item.id,
          quantity: 50,
          revision: savedSecond.revision,
        ),
      ], feed: false);
      expect((await repo.stock('farm')).single.remaining, 0);
      await expectLater(
        repo.saveRecordEntries(testRecordPond(), [
          treatment(
            id: first.id,
            product: item.id,
            quantity: 49,
            revision: savedFirst.revision,
          ),
        ], feed: false),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'revision validation',
            contains('changed elsewhere'),
          ),
        ),
      );
      expect((await repo.stock('farm')).single.remaining, 0);
    },
  );

  Future<void> seedHistoricalTreatment() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('aqualedger.demo.applications.v1', [
      jsonEncode({
        'id': 'historical-treatment',
        'pond_id': 'pond',
        'treatment_date': date.toIso8601String().substring(0, 10),
        'application_date': date.toIso8601String(),
        'display_name_snapshot': 'Historical outside treatment',
        'quantity': 2,
        'unit': '',
        'updated_at': '2026-10-01T00:00:00.000Z',
      }),
    ]);
  }

  test(
    'outside treatment history stays readable and needs Store to edit',
    () async {
      await seedHistoricalTreatment();
      final repo = InventoryRepository(demo: true);
      final historic = (await repo.recordEntries(
        testRecordPond(),
        feed: false,
      )).single;
      expect(historic.name, 'Historical outside treatment');
      expect(historic.fromStore, isFalse);
      await expectLater(
        repo.saveRecordEntries(testRecordPond(), [
          treatment(id: historic.id, quantity: 3, revision: historic.revision),
        ], feed: false),
        throwsFormatException,
      );
      expect(
        (await repo.recordEntries(
          testRecordPond(),
          feed: false,
        )).single.quantity,
        2,
      );
      await repo.purchase(recordTreatmentPurchase(), 'purchase');
      final item = (await repo.stock('farm')).single;
      await repo.saveRecordEntries(testRecordPond(), [
        treatment(
          id: historic.id,
          product: item.id,
          quantity: 3,
          revision: historic.revision,
        ),
      ], feed: false);
      final converted = (await repo.recordEntries(
        testRecordPond(),
        feed: false,
      )).single;
      expect(converted.inventoryProductId, item.id);
      expect(converted.unit, item.unit);
      expect((await repo.stock('farm')).single.remaining, 97);
    },
  );

  test('historical outside treatments can still be deleted', () async {
    await seedHistoricalTreatment();
    final repo = InventoryRepository(demo: true);
    final historic = (await repo.recordEntries(
      testRecordPond(),
      feed: false,
    )).single;
    await repo.deleteRecordEntry(testRecordPond(), historic, feed: false);
    expect(await repo.recordEntries(testRecordPond(), feed: false), isEmpty);
  });
}
