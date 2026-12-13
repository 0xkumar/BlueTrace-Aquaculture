import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'record_form_test_support.dart';

void main() {
  PondRecordEntry feedEntry({String? inventoryProductId = 'store-feed'}) {
    final indiaToday = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    return PondRecordEntry(
      id: 'feed-entry',
      date: DateTime(indiaToday.year, indiaToday.month, indiaToday.day),
      name: 'Catalog Brand · Grower',
      quantity: 5,
      session: 1,
      feedProductId: 'catalog-feed',
      inventoryProductId: inventoryProductId,
    );
  }

  test('feed saves the selected Store identity in the atomic RPC', () async {
    final entry = feedEntry();
    var calls = 0;
    final client = SupabaseClient(
      'https://example.invalid',
      'test',
      httpClient: MockClient((request) async {
        calls++;
        expect(request.url.path, '/rest/v1/rpc/save_pond_record_entries');
        final payload = jsonDecode(request.body) as Map;
        expect(payload['p_feed'], isTrue);
        final saved = (payload['p_entries'] as List).single as Map;
        expect(saved['feed_product_id'], 'catalog-feed');
        expect(saved['inventory_product_id'], 'store-feed');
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
    ).saveRecordEntries(testRecordPond(), [entry], feed: true);
    expect(calls, 1);
    expect(saved.single.inventoryProductId, 'store-feed');
    expect(saved.single.fromStore, isTrue);
    expect(saved.single.quantity, 5);
  });

  for (final storeId in <String?>[null, '', ' ']) {
    test(
      'feed without a Store identity is rejected before RPC: $storeId',
      () async {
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
            [feedEntry(inventoryProductId: storeId)],
            feed: true,
          ),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'Store requirement',
              contains('Store'),
            ),
          ),
        );
        expect(calls, 0);
      },
    );
  }

  for (final failure in [
    ('42501', 'Not authorized for this pond'),
    ('22023', 'Not enough Store stock'),
    ('40001', 'This entry changed elsewhere. Reload before editing it.'),
  ]) {
    test('save preserves ${failure.$1} errors: ${failure.$2}', () async {
      var calls = 0;
      final client = SupabaseClient(
        'https://example.invalid',
        'test',
        httpClient: MockClient((request) async {
          calls++;
          return http.Response(
            jsonEncode({'code': failure.$1, 'message': failure.$2}),
            400,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      await expectLater(
        InventoryRepository(
          demo: false,
          client: client,
        ).saveRecordEntries(testRecordPond(), [feedEntry()], feed: true),
        throwsA(
          isA<PostgrestException>()
              .having((error) => error.code, 'code', failure.$1)
              .having((error) => error.message, 'message', failure.$2),
        ),
      );
      expect(calls, 1);
    });
  }
}
