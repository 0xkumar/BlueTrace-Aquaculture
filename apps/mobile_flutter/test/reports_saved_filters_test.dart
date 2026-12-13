import 'dart:convert';
import 'package:aqualedger_mobile/core/data/reports_repository.dart';
import 'package:aqualedger_mobile/core/domain/cycle_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'reports_fixtures.dart';

class FixtureReportsRepository extends ReportsRepository {
  FixtureReportsRepository({String account = 'owner'})
    : super(demo: true, accountId: account);
  @override
  Future<ReportCatalog> catalog() async => reportsCatalog();
}

ReportFilters savedFilters() => ReportFilters(
  from: DateTime(2026, 1, 1),
  to: DateTime(2026, 1, 31),
  blocks: {'north'},
  ponds: {'p1', 'p2'},
);
Map<String, dynamic> savedRow({bool filters = false}) => {
  'id': 'saved-1',
  'name': 'January review',
  'cycle_ids': ['c1', 'c2'],
  'updated_at': '2026-11-18T00:00:00Z',
  if (filters) 'filters': {...savedFilters().toJson(), 'search': 'Pond'},
};
http.Response jsonResponse(
  Object body, {
  required http.BaseRequest request,
  int status = 200,
}) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
  request: request,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'saved filters round trip and old reports keep their IDs without invented filters',
    () {
      final saved = SavedCycleReport.fromJson(savedRow(filters: true));
      final restored = SavedCycleReport.fromJson(
        jsonDecode(jsonEncode(saved.toJson())) as Map<String, dynamic>,
      );
      expect(restored.filters!.toJson(), savedFilters().toJson());
      expect(restored.searchQuery, 'Pond');
      final legacy = SavedCycleReport.fromJson(savedRow());
      expect(legacy.filters, isNull);
      expect(legacy.searchQuery, isEmpty);
      expect(legacy.cycleIds, ['c1', 'c2']);
    },
  );
  test(
    'demo saves survive repository recreation, edits keep ID, and accounts remain isolated',
    () async {
      final repo = FixtureReportsRepository();
      final first = await repo.save(
        farm: 'farm',
        name: 'January review',
        cycleIds: ['c1', 'c2'],
        filters: savedFilters(),
        searchQuery: 'Pond',
      );
      final reopened = (await FixtureReportsRepository().saved('farm')).single;
      expect(reopened.filters!.toJson(), savedFilters().toJson());
      expect(reopened.searchQuery, 'Pond');
      final edited = await repo.save(
        farm: 'farm',
        name: first.name,
        cycleIds: ['c1'],
        id: first.id,
        filters: ReportFilters(ponds: {'p1'}),
        searchQuery: 'Pond 01',
      );
      expect(edited.id, first.id);
      expect((await repo.saved('farm')).single.cycleIds, ['c1']);
      expect((await repo.saved('farm')).single.filters!.ponds, {'p1'});
      expect(
        await FixtureReportsRepository(account: 'other').saved('farm'),
        isEmpty,
      );
      expect(await repo.saved('other-farm'), isEmpty);
    },
  );
  test('live save persists editor settings through the new RPC', () async {
    final client = SupabaseClient(
      'https://reports.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        expect(
          request.url.path,
          endsWith('/save_farmer_report_selection_with_filters'),
        );
        final body = jsonDecode(request.body) as Map;
        expect(body['p_filters'], {
          ...savedFilters().toJson(),
          'search': 'Pond',
        });
        expect(body['p_id'], 'saved-1');
        return jsonResponse(savedRow(filters: true), request: request);
      }),
    );
    addTearDown(client.dispose);
    final result =
        await ReportsRepository(
          demo: false,
          client: client,
          accountId: 'owner',
        ).save(
          farm: 'farm',
          name: 'January review',
          cycleIds: ['c1', 'c2'],
          id: 'saved-1',
          filters: savedFilters(),
          searchQuery: 'Pond',
        );
    expect(result.filters!.toJson(), savedFilters().toJson());
    expect(result.searchQuery, 'Pond');
  });
  test(
    'legacy server restores device settings after restart and rejects stale or other-account metadata',
    () async {
      var stamp = '2026-11-18T00:00:00Z';
      final client = SupabaseClient(
        'https://reports.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith(
            '/save_farmer_report_selection_with_filters',
          )) {
            return jsonResponse(
              {
                'code': 'PGRST202',
                'message': 'Could not find function',
                'details': '',
                'hint': '',
              },
              request: request,
              status: 404,
            );
          }
          final row = {...savedRow(), 'updated_at': stamp};
          return jsonResponse(
            request.method == 'GET' ? [row] : row,
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      await ReportsRepository(
        demo: false,
        client: client,
        accountId: 'owner',
      ).save(
        farm: 'farm',
        name: 'January review',
        cycleIds: ['c1', 'c2'],
        filters: savedFilters(),
        searchQuery: 'Pond',
      );
      final fresh = ReportsRepository(
        demo: false,
        client: client,
        accountId: 'owner',
      );
      expect(
        (await fresh.saved('farm')).single.filters!.toJson(),
        savedFilters().toJson(),
      );
      expect((await fresh.saved('farm')).single.searchQuery, 'Pond');
      expect(
        (await ReportsRepository(
          demo: false,
          client: client,
          accountId: 'other',
        ).saved('farm')).single.filters,
        isNull,
      );
      stamp = '2026-11-19T00:00:00Z';
      expect((await fresh.saved('farm')).single.filters, isNull);
    },
  );
  test('permission errors never fall back to the legacy save', () async {
    var requests = 0;
    final client = SupabaseClient(
      'https://reports.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        requests++;
        return jsonResponse(
          {
            'code': '42501',
            'message': 'Not authorized',
            'details': '',
            'hint': '',
          },
          request: request,
          status: 403,
        );
      }),
    );
    addTearDown(client.dispose);
    await expectLater(
      ReportsRepository(demo: false, client: client, accountId: 'owner').save(
        farm: 'farm',
        name: 'January review',
        cycleIds: ['c1'],
        filters: savedFilters(),
      ),
      throwsA(isA<FormatException>()),
    );
    expect(requests, 1);
  });
}
