import 'dart:convert';

import 'package:aqualedger_mobile/core/data/farm_local_data.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/local_feed_products_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const farm = FarmChoice('farm-a', 'Farm A');
  const owner = 'owner';
  Map<String, dynamic> result() => {
    'farm_id': 'fresh-farm',
    'previous_farm_ids': ['farm-a', 'ancestor'],
    'pond_ids': ['pond-a'],
  };
  setUp(() => SharedPreferences.setMockInitialValues({}));
  SupabaseClient client(Future<http.Response> Function(http.Request) handle) {
    final value = SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      httpClient: MockClient(handle),
    );
    addTearDown(value.dispose);
    return value;
  }

  http.Response response(
    http.Request request,
    Object? value, {
    int status = 200,
  }) => http.Response(
    jsonEncode(value),
    status,
    headers: {'content-type': 'application/json'},
    request: request,
  );

  test(
    'confirmed reset clears only the selected farm plus approved shared legacy names',
    () async {
      for (final prefix in FarmLocalData.suggestionPrefixes) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList('$prefix:$owner', ['Legacy shared choice']);
        await prefs.setStringList('$prefix:other-account', [
          'Other account choice',
        ]);
        await LocalFeedProductsRepository(
          accountId: owner,
          storagePrefix: prefix,
          farmId: farm.id,
        ).add('Farm A choice');
        await LocalFeedProductsRepository(
          accountId: owner,
          storagePrefix: prefix,
          farmId: 'farm-b',
        ).add('Farm B choice');
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        'bluetrace.reports.v1:$owner:${farm.id}:editor',
        ['Old settings'],
      );
      await prefs.setStringList('bluetrace.reports.v1:$owner:ancestor:editor', [
        'Ancestor settings',
      ]);
      await prefs.setStringList('bluetrace.reports.v1:$owner:farm-b:editor', [
        'Keep settings',
      ]);
      await prefs.setStringList('aqualedger.pending.commands.v1', [
        jsonEncode({
          'payload': {'pondId': 'pond-a'},
        }),
        jsonEncode({
          'payload': {'pondId': 'pond-b'},
        }),
      ]);
      final db = client((request) async {
        expect(request.url.path, '/rest/v1/rpc/reset_farm_data_cleanly');
        return response(request, result());
      });
      final reset = FarmResetRepository(
        InventoryRepository(demo: false, client: db),
        accountId: owner,
      );
      expect(
        await reset.reset(
          farm: farm,
          confirmation: farm.name,
          request: 'request',
        ),
        'fresh-farm',
      );
      for (final prefix in FarmLocalData.suggestionPrefixes) {
        expect(prefs.containsKey('$prefix:$owner'), isFalse);
        expect(prefs.containsKey('$prefix:$owner:farm:${farm.id}'), isFalse);
        expect(prefs.getStringList('$prefix:$owner:farm:farm-b'), [
          'Farm B choice',
        ]);
        expect(prefs.getStringList('$prefix:other-account'), [
          'Other account choice',
        ]);
      }
      expect(
        prefs.containsKey('bluetrace.reports.v1:$owner:${farm.id}:editor'),
        isFalse,
      );
      expect(
        prefs.containsKey('bluetrace.reports.v1:$owner:ancestor:editor'),
        isFalse,
      );
      expect(prefs.getStringList('bluetrace.reports.v1:$owner:farm-b:editor'), [
        'Keep settings',
      ]);
      expect(
        prefs.getStringList('aqualedger.pending.commands.v1')!.single,
        contains('pond-b'),
      );
      expect(
        prefs.getKeys().where(
          (key) => key.startsWith(FarmLocalData.pendingResetPrefix),
        ),
        isEmpty,
      );
      final stale = LocalFeedProductsRepository(
        accountId: owner,
        farmId: farm.id,
      );
      await expectLater(
        stale.add('Delayed stale choice'),
        throwsFormatException,
      );
      expect(
        await LocalFeedProductsRepository(
          accountId: owner,
          farmId: 'fresh-farm',
        ).products(),
        isEmpty,
      );
      // An unchanged retry remains safe and returns the same replacement.
      expect(
        await reset.reset(
          farm: farm,
          confirmation: farm.name,
          request: 'request',
        ),
        'fresh-farm',
      );
    },
  );

  test(
    'a failed server reset leaves remembered names and report settings untouched',
    () async {
      final names = LocalFeedProductsRepository(
        accountId: owner,
        farmId: farm.id,
      );
      await names.add('Keep feed');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        'bluetrace.reports.v1:$owner:${farm.id}:editor',
        ['Keep report'],
      );
      final db = client(
        (request) async => response(request, {
          'code': '42501',
          'message': 'Not owner',
        }, status: 403),
      );
      await expectLater(
        FarmResetRepository(
          InventoryRepository(demo: false, client: db),
          accountId: owner,
        ).reset(farm: farm, confirmation: farm.name, request: 'failure'),
        throwsA(isA<PostgrestException>()),
      );
      expect(await names.products(), ['Keep feed']);
      expect(
        prefs.getStringList('bluetrace.reports.v1:$owner:${farm.id}:editor'),
        ['Keep report'],
      );
    },
  );

  test(
    'cleanup waits for pending suggestion writes and then fences stale writes',
    () async {
      final names = LocalFeedProductsRepository(
        accountId: owner,
        farmId: farm.id,
      );
      final save = names.add('In flight choice');
      final clear = FarmLocalData.clear(
        farms: {farm.id},
        replacement: 'fresh-farm',
        accounts: {owner},
      );
      await save;
      await clear;
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(names.storageKey), isFalse);
      await expectLater(names.add('Late choice'), throwsFormatException);
      expect(prefs.containsKey(names.storageKey), isFalse);
    },
  );

  test(
    'demo reset also clears shared legacy names and keeps farm-specific choices elsewhere',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('aqualedger.hatcheries.local.v1:demo', [
        'Legacy hatchery',
      ]);
      final other = LocalFeedProductsRepository(
        accountId: 'demo',
        farmId: 'other-farm',
      );
      await other.add('Other feed');
      final reset = FarmResetRepository(InventoryRepository(demo: true));
      await reset.reset(farm: farm, confirmation: farm.name, request: 'demo');
      expect(prefs.containsKey('aqualedger.hatcheries.local.v1:demo'), isFalse);
      expect(await other.products(), ['Other feed']);
    },
  );
  test(
    'a lost committed response recovers through a read-only receipt',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('aqualedger.feed-products.local.v1:owner', [
        'Old feed',
      ]);
      final paths = <String>[];
      final db = client((request) async {
        paths.add(request.url.path);
        if (request.url.path.endsWith('reset_farm_data_cleanly')) {
          throw http.ClientException('Response lost');
        }
        expect(request.url.path, '/rest/v1/rpc/get_farm_reset_cleanup');
        return response(request, result());
      });
      await db.auth.setInitialSession(
        jsonEncode(
          Session(
            accessToken: 'test-token',
            tokenType: 'bearer',
            user: const User(
              id: owner,
              appMetadata: {},
              userMetadata: {},
              aud: 'authenticated',
              createdAt: '2026-12-14T00:00:00Z',
            ),
          ).toJson(),
        ),
      );
      final reset = FarmResetRepository(
        InventoryRepository(demo: false, client: db),
        accountId: owner,
      );
      await expectLater(
        reset.reset(farm: farm, confirmation: farm.name, request: 'lost'),
        throwsA(isA<http.ClientException>()),
      );
      expect(prefs.getStringList('aqualedger.feed-products.local.v1:owner'), [
        'Old feed',
      ]);
      await FarmLocalData.recoverPending(db);
      expect(paths, [
        '/rest/v1/rpc/reset_farm_data_cleanly',
        '/rest/v1/rpc/get_farm_reset_cleanup',
      ]);
      expect(
        prefs.containsKey('aqualedger.feed-products.local.v1:owner'),
        isFalse,
      );
      expect(
        prefs.getKeys().where(
          (key) => key.startsWith(FarmLocalData.pendingResetPrefix),
        ),
        isEmpty,
      );
    },
  );

  test(
    'a gateway error retains recovery intent; an uncommitted receipt never deletes data',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('aqualedger.feed-products.local.v1:owner', [
        'Keep feed',
      ]);
      final db = client((request) async {
        if (request.url.path.endsWith('reset_farm_data_cleanly')) {
          return response(request, {
            'code': '503',
            'message': 'Gateway timeout',
          }, status: 503);
        }
        expect(request.url.path, '/rest/v1/rpc/get_farm_reset_cleanup');
        return response(request, null);
      });
      await db.auth.setInitialSession(
        jsonEncode(
          Session(
            accessToken: 'test-token',
            tokenType: 'bearer',
            user: const User(
              id: owner,
              appMetadata: {},
              userMetadata: {},
              aud: 'authenticated',
              createdAt: '2026-12-14T00:00:00Z',
            ),
          ).toJson(),
        ),
      );
      final reset = FarmResetRepository(
        InventoryRepository(demo: false, client: db),
        accountId: owner,
      );
      await expectLater(
        reset.reset(farm: farm, confirmation: farm.name, request: 'ambiguous'),
        throwsA(isA<PostgrestException>()),
      );
      final pending = prefs
          .getKeys()
          .where((key) => key.startsWith(FarmLocalData.pendingResetPrefix))
          .toList();
      expect(pending, hasLength(1));
      await FarmLocalData.recoverPending(db);
      expect(prefs.getStringList('aqualedger.feed-products.local.v1:owner'), [
        'Keep feed',
      ]);
      expect(prefs.containsKey(pending.single), isTrue);
    },
  );
}
