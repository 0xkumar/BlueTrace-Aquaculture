import 'dart:async';
import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/farm_workspace.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/reports_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/session_drafts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const farmA = FarmChoice('farm-a', 'Coastal Farm');
const farmB = FarmChoice('farm-b', 'River Farm');
void seedTwoFarms() => SharedPreferences.setMockInitialValues({
  FarmWorkspaceRepository.demoFarmsKey: [
    jsonEncode({'id': farmA.id, 'name': farmA.name}),
    jsonEncode({'id': farmB.id, 'name': farmB.name}),
  ],
  SeedRepository.pondsKey: [
    jsonEncode({
      'id': 'pond-a',
      'farm_id': farmA.id,
      'name': 'Pond A',
      'species': 'VANNAMEI',
      'purchased_pl': 0,
      'bonus_pl': 0,
    }),
    jsonEncode({
      'id': 'pond-b',
      'farm_id': farmB.id,
      'name': 'Pond B',
      'species': 'VANNAMEI',
      'purchased_pl': 0,
      'bonus_pl': 0,
    }),
  ],
});

class _DelayedFarms extends SeedRepository {
  bool delay = false;
  List<FarmChoice> values = [farmA, farmB];
  final pending = <Completer<List<FarmChoice>>>[];
  @override
  Future<List<FarmChoice>> farms() {
    if (!delay) return Future.value(values);
    final completer = Completer<List<FarmChoice>>();
    pending.add(completer);
    return completer.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(seedTwoFarms);

  test(
    'switch updates pond, identity and report scopes and persists across restart',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect((await container.read(activeFarmProvider.future))?.id, farmA.id);
      expect(
        (await container.read(quickPondsProvider.future)).single.id,
        'pond-a',
      );
      final oldRepository = container.read(appRepositoryProvider);
      expect((await oldRepository.farmerIdentity()).farmName, farmA.name);
      final drafts = container.read(sessionDraftStoreProvider);
      drafts.write(
        'pond/form',
        SessionDraftSnapshot(text: {'name': 'Old form'}, values: {}),
      );
      await container.read(activeFarmProvider.notifier).select(farmB.id);
      expect(drafts.active, isFalse);
      expect(
        container.read(sessionDraftStoreProvider).read('pond/form'),
        isNull,
      );
      expect(
        (await container.read(quickPondsProvider.future)).single.id,
        'pond-b',
      );
      expect(
        (await container.read(appRepositoryProvider).farmerIdentity()).farmName,
        farmB.name,
      );
      expect(
        (await container.read(reportsRepositoryProvider).catalog()).farmId,
        farmB.id,
      );
      // An operation that captured the previous repository stays attached to A.
      expect((await oldRepository.farmerIdentity()).farmName, farmA.name);
      final restarted = ProviderContainer();
      addTearDown(restarted.dispose);
      expect((await restarted.read(activeFarmProvider.future))?.id, farmB.id);
    },
  );

  test(
    'the newest switch wins when validation responses arrive out of order',
    () async {
      final farms = _DelayedFarms();
      final container = ProviderContainer(
        overrides: [seedRepositoryProvider.overrideWithValue(farms)],
      );
      addTearDown(container.dispose);
      await container.read(activeFarmProvider.future);
      farms.delay = true;
      final first = container
          .read(activeFarmProvider.notifier)
          .select(farmA.id);
      final second = container
          .read(activeFarmProvider.notifier)
          .select(farmB.id);
      farms.pending[1].complete([farmA, farmB]);
      await second;
      farms.pending[0].complete([farmA, farmB]);
      await first;
      expect(container.read(activeFarmProvider).value?.id, farmB.id);
      expect(await FarmWorkspaceRepository(demo: true).selectedId(), farmB.id);
    },
  );

  test(
    'losing access to the saved farm selects an accessible farm and expires its forms',
    () async {
      final farms = _DelayedFarms();
      final container = ProviderContainer(
        overrides: [seedRepositoryProvider.overrideWithValue(farms)],
      );
      addTearDown(container.dispose);
      await container.read(activeFarmProvider.future);
      final drafts = container.read(sessionDraftStoreProvider);
      drafts.write(
        'create-pond',
        SessionDraftSnapshot(text: {'name': 'Unfinished A pond'}, values: {}),
      );
      farms.values = [farmB];
      container.invalidate(seedFarmsProvider);
      expect((await container.read(activeFarmProvider.future))?.id, farmB.id);
      expect(drafts.active, isFalse);
      expect(
        container.read(sessionDraftStoreProvider).read('create-pond'),
        isNull,
      );
    },
  );

  test(
    'creation starts empty without copying ponds, stock or reports',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(activeFarmProvider.future);
      final repository = container.read(farmWorkspaceRepositoryProvider);
      const request = 'be900000-0000-4000-8000-000000000001';
      final id = await repository.create(
        name: 'New Farm',
        location: 'East Coast',
        request: request,
      );
      expect(
        await repository.create(
          name: 'New Farm',
          location: 'East Coast',
          request: request,
        ),
        id,
      );
      expect((await SeedRepository(demo: true).farms()).length, 3);
      container.invalidate(seedFarmsProvider);
      await container.read(activeFarmProvider.future);
      await container.read(activeFarmProvider.notifier).select(id);
      expect(await container.read(quickPondsProvider.future), isEmpty);
      expect(await InventoryRepository(demo: true).stock(id), isEmpty);
      final catalog = await container.read(reportsRepositoryProvider).catalog();
      expect(catalog.farmId, id);
      expect(catalog.cycles, isEmpty);
      expect(catalog.ponds, isEmpty);
      await container.read(activeFarmProvider.notifier).select(farmA.id);
      expect(
        (await container.read(quickPondsProvider.future)).single.id,
        'pond-a',
      );
    },
  );

  test(
    'missing or retired selection falls back to an accessible farm; unknown switch is rejected',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('bluetrace.active-farm.v1:demo', 'retired-farm');
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect((await container.read(activeFarmProvider.future))?.id, farmA.id);
      await expectLater(
        container.read(activeFarmProvider.notifier).select('foreign-farm'),
        throwsFormatException,
      );
      expect(container.read(activeFarmProvider).value?.id, farmA.id);
    },
  );

  test(
    'live pond queries carry the chosen farm; a missing selection never loads all farms',
    () async {
      final requests = <http.Request>[];
      final db = SupabaseClient(
        'https://example.supabase.co',
        'test-key',
        httpClient: MockClient((request) async {
          requests.add(request);
          return http.Response(
            '[]',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(db.dispose);
      await QuickInputRepository(
        demo: false,
        client: db,
        farm: Future.value(farmB),
      ).ponds();
      final query = requests.singleWhere(
        (request) => request.url.path.endsWith('/ponds'),
      );
      expect(query.url.queryParameters['farm_id'], 'eq.${farmB.id}');
      requests.clear();
      expect(
        await QuickInputRepository(
          demo: false,
          client: db,
          farm: Future.value(null),
        ).ponds(),
        isEmpty,
      );
      expect(
        await SupabaseAppRepository(db, farm: Future.value(null)).farmerPonds(),
        isEmpty,
      );
      expect(requests, isEmpty);
      await expectLater(
        ReportsRepository(
          demo: false,
          client: db,
          farmScope: Future.value(null),
        ).catalog(),
        throwsFormatException,
      );
    },
  );

  test(
    'invitations use the selected farm and its permission settings',
    () async {
      final db = SupabaseClient(
        'https://example.supabase.co',
        'test-key',
        httpClient: MockClient((request) async {
          expect(request.url.path, '/rest/v1/rpc/create_farm_invitation');
          final params = jsonDecode(request.body) as Map;
          expect(params['p_farm_id'], farmB.id);
          expect(params['p_permission_level'], 'READ');
          expect(params['p_pond_ids'], ['pond-b']);
          return http.Response(
            '{"invite_code":"farm-b-code"}',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(db.dispose);
      expect(
        await SupabaseAppRepository(
          db,
          farm: Future.value(farmB),
        ).createFarmInvitation(
          mobile: '+919600000002',
          role: 'WORKER',
          permissionLevel: 'READ',
          pondIds: ['pond-b'],
        ),
        'farm-b-code',
      );
      await expectLater(
        SupabaseAppRepository(
          db,
          farm: Future.value(
            const FarmChoice('farm-b', 'River Farm', role: 'WORKER'),
          ),
        ).createFarmInvitation(mobile: '+919600000002', role: 'MANAGER'),
        throwsFormatException,
      );
    },
  );

  test('demo reset replaces only the selected farm in the farm list', () async {
    final replacement = await FarmResetRepository(
      InventoryRepository(demo: true),
    ).reset(farm: farmB, confirmation: farmB.name, request: 'reset-b');
    final farms = await SeedRepository(demo: true).farms();
    expect(farms.map((farm) => farm.id), containsAll([farmA.id, replacement]));
    expect(farms.map((farm) => farm.id), isNot(contains(farmB.id)));
    expect(
      (await QuickInputRepository(demo: true).ponds()).map((pond) => pond.id),
      ['pond-a'],
    );
  });
}
