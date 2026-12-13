import 'dart:convert';

import 'package:aqualedger_mobile/core/data/pond_organization_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_sharing_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Sharing extends PondSharingRepository {
  _Sharing() : super(demo: true);
  bool available = true;
  @override
  Future<SharedPondCycle?> search(String code) async =>
      code != 'a1b2c3' || !available
      ? null
      : SharedPondCycle.fromJson({
          'share_code': code,
          'pond': {'id': 'public-pond', 'name': 'Public pond'},
          'cycle': {'stocking_date': '2026-11-01'},
        });
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      SeedRepository.pondsKey: [
        jsonEncode({'id': 'one'}),
        jsonEncode({'id': 'two'}),
      ],
    });
  });

  test(
    'blocks and stars survive reopening and remain account private',
    () async {
      final repo = PondOrganizationRepository(demo: true, accountId: 'owner');
      final block = await repo.createBlock(
        name: '  Block   A  ',
        pondIds: {'one'},
      );
      await repo.setStarred(pondId: 'two', starred: true);
      final restored = await PondOrganizationRepository(
        demo: true,
        accountId: 'owner',
      ).load();
      expect(restored.blocks.single.id, block.id);
      expect(restored.blocks.single.name, 'Block A');
      expect(restored.blocks.single.pondIds, {'one'});
      expect(restored.starredPondIds, {'two'});
      final other = await PondOrganizationRepository(
        demo: true,
        accountId: 'other',
      ).load();
      expect(other.blocks, isEmpty);
      expect(other.starredPondIds, isEmpty);
    },
  );

  test(
    'concurrent changes retain all updates and reject assigned ponds',
    () async {
      final repo = PondOrganizationRepository(demo: true);
      await Future.wait([
        repo.createBlock(name: 'Block A', pondIds: {'one'}),
        repo.createBlock(name: 'Block B', pondIds: {'two'}),
        repo.setStarred(pondId: 'one', starred: true),
        repo.setStarred(pondId: 'two', starred: true),
      ]);
      await expectLater(
        repo.createBlock(name: 'Block C', pondIds: {'one'}),
        throwsFormatException,
      );
      expect((await repo.load()).blocks, hasLength(2));
      expect((await repo.load()).starredPondIds, {'one', 'two'});
    },
  );

  test(
    'demo phone identities select separate persisted organizations',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'aqualedger.demo.account-phone.v1',
        '+919811111101',
      );
      final first = PondOrganizationRepository(demo: true);
      await first.createBlock(name: 'First account', pondIds: {'one'});
      await prefs.setString(
        'aqualedger.demo.account-phone.v1',
        '+919811111102',
      );
      final second = PondOrganizationRepository(demo: true);
      expect((await second.load()).blocks, isEmpty);
      await second.createBlock(name: 'Second account', pondIds: {'two'});
      expect((await first.load()).blocks.single.name, 'First account');
      await prefs.setString(
        'aqualedger.demo.account-phone.v1',
        '+919811111101',
      );
      expect(
        (await PondOrganizationRepository(
          demo: true,
        ).load()).blocks.single.name,
        'First account',
      );
    },
  );

  test(
    'block validation is atomic and failures allow subsequent writes',
    () async {
      final repo = PondOrganizationRepository(demo: true);
      await repo.createBlock(name: 'Block A', pondIds: {});
      for (final name in ['  block A ', ' ', 'x' * 61]) {
        await expectLater(
          repo.createBlock(name: name, pondIds: {'one'}),
          throwsFormatException,
        );
      }
      await expectLater(
        repo.createBlock(name: 'Other', pondIds: {'one', 'inaccessible'}),
        throwsFormatException,
      );
      await repo.createBlock(name: 'Other', pondIds: {'one'});
      expect((await repo.load()).blocks, hasLength(2));
    },
  );

  test(
    'block edits keep identity and stars and release removed ponds',
    () async {
      final repo = PondOrganizationRepository(demo: true, accountId: 'owner');
      final block = await repo.createBlock(name: 'Block A', pondIds: {'one'});
      await repo.setStarred(pondId: 'one', starred: true);
      final updated = await repo.updateBlock(
        blockId: block.id,
        name: '  Renamed   block  ',
        pondIds: {'two'},
      );
      expect(updated.id, block.id);
      expect(updated.name, 'Renamed block');
      expect(updated.pondIds, {'two'});
      final reopened = await PondOrganizationRepository(
        demo: true,
        accountId: 'owner',
      ).load();
      expect(reopened.blocks.single.pondIds, {'two'});
      expect(reopened.starredPondIds, {'one'});
      await repo.createBlock(name: 'New block', pondIds: {'one'});
      await repo.updateBlock(
        blockId: block.id,
        name: 'Renamed block',
        pondIds: {},
      );
      expect((await repo.load()).blocks.first.pondIds, isEmpty);
      final other = PondOrganizationRepository(demo: true, accountId: 'other');
      await expectLater(
        other.updateBlock(blockId: block.id, name: 'Foreign', pondIds: {}),
        throwsFormatException,
      );
    },
  );

  test(
    'rejected block edits are atomic and subsequent writes still work',
    () async {
      final repo = PondOrganizationRepository(demo: true);
      final a = await repo.createBlock(name: 'Block A', pondIds: {'one'});
      await repo.createBlock(name: 'Block B', pondIds: {'two'});
      for (final name in [' Block B ', '', 'x' * 61]) {
        await expectLater(
          repo.updateBlock(blockId: a.id, name: name, pondIds: {}),
          throwsFormatException,
        );
      }
      for (final ids in [
        <String>{'two'},
        {'one', 'inaccessible'},
      ]) {
        await expectLater(
          repo.updateBlock(blockId: a.id, name: 'Must not save', pondIds: ids),
          throwsFormatException,
        );
      }
      final unchanged = (await repo.load()).blocks.first;
      expect(unchanged.name, 'Block A');
      expect(unchanged.pondIds, {'one'});
      await Future.wait([
        repo.updateBlock(blockId: a.id, name: 'Changed', pondIds: {'one'}),
        repo.setStarred(pondId: 'two', starred: true),
      ]);
      expect((await repo.load()).blocks.first.name, 'Changed');
      expect((await repo.load()).starredPondIds, {'two'});
    },
  );

  test(
    'shared favorites store only codes and recheck revoked access',
    () async {
      final sharing = _Sharing();
      final repo = PondOrganizationRepository(
        demo: true,
        sharingRepository: sharing,
      );
      await expectLater(
        repo.setStarred(sharedCode: 'z9z9z9', starred: true),
        throwsFormatException,
      );
      await repo.setStarred(sharedCode: ' A1B2C3 ', starred: true);
      expect((await repo.load()).starredSharedCodes, {'a1b2c3'});
      expect((await repo.loadStarredShared('a1b2c3'))?.code, 'a1b2c3');
      final saved = (await SharedPreferences.getInstance()).getString(
        'aqualedger.pond-organization.v1:demo',
      )!;
      expect(saved, isNot(contains('Public pond')));
      expect(saved, isNot(contains('public-pond')));
      sharing.available = false;
      expect(await repo.loadStarredShared('a1b2c3'), isNull);
      await repo.setStarred(sharedCode: 'a1b2c3', starred: false);
      expect((await repo.load()).starredSharedCodes, isEmpty);
    },
  );

  test(
    'star targets are exclusive and inaccessible ponds are rejected',
    () async {
      final repo = PondOrganizationRepository(demo: true);
      await expectLater(repo.setStarred(starred: true), throwsFormatException);
      await expectLater(
        repo.setStarred(pondId: 'one', sharedCode: 'a1b2c3', starred: true),
        throwsFormatException,
      );
      await expectLater(
        repo.setStarred(pondId: 'inaccessible', starred: true),
        throwsFormatException,
      );
      await expectLater(
        repo.setStarred(sharedCode: 'partial', starred: false),
        throwsFormatException,
      );
      await repo.setStarred(pondId: 'one', starred: true);
      await repo.setStarred(pondId: 'one', starred: true);
      expect((await repo.load()).starredPondIds, {'one'});
      await repo.setStarred(pondId: 'one', starred: false);
      expect((await repo.load()).starredPondIds, isEmpty);
    },
  );

  test(
    'production uses checked account RPCs and normalizes public IDs',
    () async {
      final calls = <String, Map<String, dynamic>>{};
      final client = SupabaseClient(
        'http://localhost',
        'test-key',
        httpClient: MockClient((request) async {
          final name = request.url.pathSegments.last;
          final body = request.body.isEmpty ? null : jsonDecode(request.body);
          calls[name] = body is Map ? Map<String, dynamic>.from(body) : {};
          final data = switch (name) {
            'get_pond_organization' => {
              'blocks': [],
              'starred_pond_ids': ['one'],
              'starred_shared_codes': ['a1b2c3'],
            },
            'create_pond_block' => {
              'id': 'new-block',
              'name': 'Block A',
              'pond_ids': ['one'],
            },
            'update_pond_block' => {
              'id': 'new-block',
              'name': 'Renamed block',
              'pond_ids': ['two'],
            },
            'get_starred_shared_pond' => {
              'share_code': 'a1b2c3',
              'pond': {'id': 'public-pond', 'name': 'Public pond'},
              'cycle': {'stocking_date': '2026-11-01'},
            },
            _ => null,
          };
          return http.Response(
            jsonEncode(data),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = PondOrganizationRepository(demo: false, client: client);
      expect((await repo.load()).starredPondIds, {'one'});
      expect(
        (await repo.createBlock(name: ' Block  A ', pondIds: {'one'})).id,
        'new-block',
      );
      expect(
        (await repo.updateBlock(
          blockId: 'new-block',
          name: ' Renamed  block ',
          pondIds: {'two'},
        )).pondIds,
        {'two'},
      );
      expect(calls['update_pond_block'], {
        'p_block': 'new-block',
        'p_name': 'Renamed block',
        'p_pond_ids': ['two'],
      });
      await repo.setStarred(sharedCode: ' A1B2C3 ', starred: true);
      expect((await repo.loadStarredShared('A1B2C3'))?.code, 'a1b2c3');
      expect(calls['create_pond_block'], {
        'p_name': 'Block A',
        'p_pond_ids': ['one'],
      });
      expect(calls['set_pond_starred'], {
        'p_pond': null,
        'p_shared_code': 'a1b2c3',
        'p_starred': true,
      });
      expect(calls['get_starred_shared_pond'], {'p_code': 'a1b2c3'});
    },
  );
}
