import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const farm = FarmChoice('farm', 'Farm A');
  late FarmResetRepository reset;

  Map<String, dynamic> pond(
    String id,
    String name,
    String status,
    String created,
    double area,
  ) => {
    'id': id,
    'name': name,
    'farm_id': 'farm',
    'status': status,
    'created_at': created,
    'area_square_meters': area,
    'depth': 5,
    'stocking_date': '2026-01-01',
    'purchased_pl': 100,
    'previous_feed_kg': 10,
    'current_crop_id': '$id-crop',
    'planned_total_seed': 1000,
    'culture_origin_date': '2025-12-01',
    'check_tray_count': 4,
  };

  setUp(() {
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        pond('old-a', 'Pond A', 'CLOSED', '2026-01-01', 1000),
        pond('current-a', 'Pond A', 'ACTIVE', '2026-02-01', 2000),
        pond('alias-a', ' pond a ', 'CLOSED', '2026-03-01', 3000),
        pond('old-b', 'Pond B', 'CLOSED', '2026-01-01', 4000),
        pond('latest-b', 'Pond B', 'CLOSED', '2026-02-01', 5000),
        {
          ...pond('other', 'Other pond', 'ACTIVE', '2026-01-01', 6000),
          'farm_id': 'other',
        },
      ].map(jsonEncode).toList(),
      QuickInputRepository.cyclesKey: [
        for (final id in ['old-a', 'current-a', 'old-b', 'other'])
          jsonEncode({'id': '$id-crop', 'pond_id': id}),
      ],
      'aqualedger.demo.feed.v1': [
        for (final id in ['old-a', 'current-a', 'old-b', 'other'])
          jsonEncode({'pond_id': id, 'quantity_kg': 2}),
      ],
      'aqualedger.pond-organization.v1:demo': jsonEncode({
        'blocks': [
          {
            'id': 'block',
            'name': 'Block A',
            'pond_ids': ['old-a', 'current-a', 'other'],
          },
        ],
        'starred_pond_ids': ['old-a', 'current-a', 'other'],
        'starred_shared_codes': [],
      }),
      'aqualedger.store-pl.v1:demo': jsonEncode([
        {
          'payload': {'p_farm': 'farm', 'p_removing': false},
        },
        {
          'payload': {'p_farm': 'farm', 'p_removing': true},
        },
        {
          'payload': {'p_farm': 'other', 'p_removing': false},
        },
      ]),
    });
    reset = FarmResetRepository(InventoryRepository(demo: true));
  });

  test(
    'preview counts every historical pond and PL purchase for only this farm',
    () async {
      final preview = await reset.preview(farm);
      expect(preview.count('ponds'), 5);
      expect(preview.data['reset_mode'], 'delete_all');
      expect(preview.count('cycles'), 3);
      expect(preview.count('pl_purchases'), 1);
    },
  );

  test(
    'reset deletes every pond version, records and stock while isolating other farms',
    () async {
      final next = await reset.reset(
        farm: farm,
        confirmation: farm.name,
        request: 'reset',
      );
      final ponds = await QuickInputRepository(demo: true).ponds();
      final fresh = ponds.where((p) => p.farmId == next).toList();
      expect(fresh, isEmpty);
      expect(ponds.singleWhere((p) => p.farmId == 'other').id, 'other');
      final prefs = await SharedPreferences.getInstance();
      expect(
        (jsonDecode(prefs.getStringList(QuickInputRepository.cyclesKey)!.single)
            as Map)['pond_id'],
        'other',
      );
      expect(
        (jsonDecode(prefs.getStringList(QuickInputRepository.feedKey)!.single)
            as Map)['pond_id'],
        'other',
      );
      final org =
          jsonDecode(prefs.getString('aqualedger.pond-organization.v1:demo')!)
              as Map;
      expect(org['starred_pond_ids'], ['other']);
      expect(org['blocks'][0]['pond_ids'], ['other']);
      final pl =
          jsonDecode(prefs.getString('aqualedger.store-pl.v1:demo')!) as List;
      expect(pl, hasLength(1));
      expect(pl.single['payload']['p_farm'], 'other');
      expect(
        (jsonDecode(prefs.getString('aqualedger.demo.farm-reset.reset')!)
                as Map)
            .keys,
        unorderedEquals([
          'farm',
          'confirmation',
          'new_farm',
          'cleanup_farms',
          'cleanup_ponds',
        ]),
      );
      expect(
        await reset.reset(
          farm: farm,
          confirmation: farm.name,
          request: 'reset',
        ),
        next,
      );
      await expectLater(reset.preview(farm), throwsFormatException);
      await expectLater(
        reset.reset(farm: farm, confirmation: farm.name, request: 'different'),
        throwsFormatException,
      );
      await expectLater(
        reset.reset(
          farm: const FarmChoice('other', 'Farm A'),
          confirmation: farm.name,
          request: 'reset',
        ),
        throwsFormatException,
      );
      final second = await reset.reset(
        farm: FarmChoice(next, farm.name),
        confirmation: farm.name,
        request: 'second',
      );
      expect(
        (await QuickInputRepository(
          demo: true,
        ).ponds()).where((p) => p.farmId == second),
        isEmpty,
      );
      expect(
        await reset.reset(
          farm: farm,
          confirmation: farm.name,
          request: 'reset',
        ),
        second,
      );
    },
  );

  test(
    'team links, invitations, reports and legacy archives are permanently cleared',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('aqualedger.demo.account-phone.v1', 'owner');
      await prefs.setString(
        'aqualedger.demo.farm-reset.legacy',
        jsonEncode({
          'farm': 'predecessor',
          'new_farm': 'farm',
          'confirmation': farm.name,
          'ponds': [
            {'id': 'archived-pond', 'farm_id': 'predecessor'},
          ],
          'inventory': {'private_record': 'old-data'},
        }),
      );
      for (final key in ['team', 'invitations', 'reports']) {
        await prefs.setStringList('aqualedger.demo.$key.v1', [
          jsonEncode({'farm_id': 'farm', 'private_data': 'selected'}),
          jsonEncode({'farm_id': 'predecessor', 'private_data': 'archived'}),
          jsonEncode({'farm_id': 'other', 'private_data': 'untouched'}),
        ]);
      }
      await reset.reset(farm: farm, confirmation: farm.name, request: 'clean');
      for (final key in ['team', 'invitations', 'reports']) {
        expect(
          jsonDecode(
            prefs.getStringList('aqualedger.demo.$key.v1')!.single,
          )['farm_id'],
          'other',
        );
      }
      expect(
        prefs.getString('aqualedger.demo.farm-reset.legacy'),
        isNot(contains('old-data')),
      );
      expect(
        prefs.getString('aqualedger.demo.farm-reset.legacy'),
        isNot(contains('archived-pond')),
      );
      expect(prefs.getString('aqualedger.demo.account-phone.v1'), 'owner');
    },
  );

  test(
    'concurrent retries create one replacement and stale writes are rejected',
    () async {
      final results = await Future.wait(
        List.generate(
          3,
          (_) =>
              reset.reset(farm: farm, confirmation: farm.name, request: 'same'),
        ),
      );
      expect(results.toSet(), hasLength(1));
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where(
          (key) => key.startsWith('aqualedger.demo.farm-reset.'),
        ),
        hasLength(1),
      );
      await expectLater(
        reset.inventory.assertDemoFarmActive(farm.id),
        throwsFormatException,
      );
    },
  );

  test(
    'live reset requires the complete-deletion protocol and sends the exact selected farm',
    () async {
      final calls = <String>[];
      var mode = 'archive';
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-key',
        httpClient: MockClient((request) async {
          calls.add(request.url.path);
          final body = jsonDecode(request.body) as Map;
          expect(body['p_farm'], farm.id);
          if (request.url.path.endsWith('preview_farm_reset')) {
            return http.Response(
              jsonEncode({'name': farm.name, 'reset_mode': mode}),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          expect(request.url.path, '/rest/v1/rpc/reset_farm_data_cleanly');
          expect(body['p_confirmation'], farm.name);
          expect(body['p_request'], 'request');
          return http.Response(
            jsonEncode({
              'farm_id': 'fresh-farm',
              'previous_farm_ids': [farm.id],
              'pond_ids': [],
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final live = FarmResetRepository(
        InventoryRepository(demo: false, client: client),
      );
      await expectLater(live.preview(farm), throwsFormatException);
      mode = 'delete_all';
      expect((await live.preview(farm)).name, farm.name);
      expect(
        await live.reset(
          farm: farm,
          confirmation: farm.name,
          request: 'request',
        ),
        'fresh-farm',
      );
      expect(calls.where((path) => path.endsWith('reset_farm_data')), isEmpty);
    },
  );

  test(
    'saved reports and private correction payloads are removed for only the reset farm',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('bluetrace.reports.v1:demo:farm', [
        'old report',
      ]);
      await prefs.setStringList('bluetrace.reports.v1:demo:farm:editor', [
        'old filters',
      ]);
      await prefs.setStringList('bluetrace.reports.v1:demo:other', [
        'other report',
      ]);
      await prefs.setString(
        InventoryRepository.demoKey,
        jsonEncode({
          'products': [],
          'receipts': [],
          'usage': [],
          'edits': [
            {
              'payload': jsonEncode({'p_farm': 'farm', 'private': 'old'}),
            },
            {
              'payload': jsonEncode({'p_farm': 'other', 'private': 'keep'}),
            },
          ],
          'purchase_deletions': [
            {
              'payload': jsonEncode(['farm', 'receipt', 0]),
            },
          ],
        }),
      );
      await reset.reset(
        farm: farm,
        confirmation: farm.name,
        request: 'reports',
      );
      expect(prefs.containsKey('bluetrace.reports.v1:demo:farm'), isFalse);
      expect(
        prefs.containsKey('bluetrace.reports.v1:demo:farm:editor'),
        isFalse,
      );
      expect(prefs.getStringList('bluetrace.reports.v1:demo:other'), [
        'other report',
      ]);
      final saved =
          jsonDecode(prefs.getString(InventoryRepository.demoKey)!) as Map;
      expect(saved['purchase_deletions'], isEmpty);
      expect((saved['edits'] as List).single['payload'], contains('keep'));
    },
  );

  test('wrong name leaves all preferences untouched', () async {
    final prefs = await SharedPreferences.getInstance();
    final before = {for (final key in prefs.getKeys()) key: prefs.get(key)};
    await expectLater(
      reset.reset(farm: farm, confirmation: 'farm a', request: 'bad'),
      throwsFormatException,
    );
    expect({for (final key in prefs.getKeys()) key: prefs.get(key)}, before);
  });
}
