import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_edit_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _boundary = PondBoundary(const [
  LatLng(16, 81),
  LatLng(16, 81.001),
  LatLng(16.001, 81.001),
]);

Future<String> _quickCreate(
  QuickInputRepository repository, {
  String id = 'new-pond',
  String name = 'Pond Number 6',
  String farmId = 'farm',
}) => repository.createPond(
  id: id,
  farmId: farmId,
  name: name,
  area: 1,
  areaUnit: 'acre',
  depth: 5,
  depthUnit: 'feet',
);

Future<void> _appCreate(
  AppRepository repository, {
  String name = 'Pond Number 6',
  String farmId = 'farm',
}) => repository.createPond(
  name: name,
  farmId: farmId,
  species: Species.vannamei,
  stockingDate: DateTime(2026, 8, 3),
  purchasedPl: 100000,
  bonusPl: 0,
  boundary: _boundary,
  prepareOnly: true,
);

Map<String, Object?> _saved(String status) => {
  'id': 'original-pond',
  'farm_id': 'farm',
  'name': 'Pond Number 6',
  'status': status,
  'species': 'VANNAMEI',
  'stocking_date': '2026-08-03',
  'purchased_pl': 100000,
  'bonus_pl': 0,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Edit Pond cannot claim another closed pond name', () async {
    final original = [
      jsonEncode(_saved('CLOSED')),
      jsonEncode({..._saved('ACTIVE'), 'id': 'other-pond', 'name': 'Pond 7'}),
    ];
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: original,
    });
    await expectLater(
      PondEditRepository(demo: true).updatePond(
        const PondDetailsDraft(
          pondId: 'other-pond',
          name: ' pond number 6 ',
          area: 1,
          areaUnit: 'acre',
          depth: 5,
          depthUnit: 'feet',
        ),
      ),
      throwsFormatException,
    );
    expect(
      (await SharedPreferences.getInstance()).getStringList(
        QuickInputRepository.pondsKey,
      ),
      original,
    );
  });

  test('unchanged name remains editable despite old test duplicates', () async {
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode(_saved('CLOSED')),
        jsonEncode({..._saved('ACTIVE'), 'id': 'legacy-copy'}),
      ],
    });
    await PondEditRepository(demo: true).updatePond(
      const PondDetailsDraft(
        pondId: 'original-pond',
        name: 'Pond Number 6',
        area: 1,
        areaUnit: 'acre',
        depth: 5,
        depthUnit: 'feet',
        locationText: 'East inlet',
      ),
    );
    final rows = (await SharedPreferences.getInstance())
        .getStringList(QuickInputRepository.pondsKey)!
        .map((row) => jsonDecode(row) as Map)
        .toList();
    expect(rows, hasLength(2));
    final original = rows.singleWhere((row) => row['id'] == 'original-pond');
    expect(original['name'], 'Pond Number 6');
    expect(original['location_text'], 'East inlet');
    expect(original['status'], 'CLOSED');
    expect(original['stocking_date'], '2026-08-03');
  });

  for (final status in ['CLOSED', 'ACTIVE']) {
    for (final spelling in [
      'Pond Number 6',
      ' pond number 6 ',
      'POND NUMBER 6',
    ]) {
      test('demo creation preserves the $status pond for $spelling', () async {
        final original = [jsonEncode(_saved(status))];
        SharedPreferences.setMockInitialValues({
          QuickInputRepository.pondsKey: original,
        });
        final prefs = await SharedPreferences.getInstance();
        await expectLater(
          _quickCreate(QuickInputRepository(demo: true), name: spelling),
          throwsFormatException,
        );
        await expectLater(
          _appCreate(DemoAppRepository(), name: spelling),
          throwsFormatException,
        );
        expect(prefs.getStringList(QuickInputRepository.pondsKey), original);
      });
    }
  }

  test(
    'Create Pond retry keeps its ID even with historical name conflicts',
    () async {
      final original = [
        jsonEncode(_saved('CLOSED')),
        jsonEncode({..._saved('ACTIVE'), 'id': 'new-pond'}),
      ];
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: original,
      });
      final prefs = await SharedPreferences.getInstance();
      expect(await _quickCreate(QuickInputRepository(demo: true)), 'new-pond');
      expect(prefs.getStringList(QuickInputRepository.pondsKey), original);
    },
  );

  test('the same name in another farm remains a separate valid pond', () async {
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [jsonEncode(_saved('CLOSED'))],
    });
    expect(
      await _quickCreate(
        QuickInputRepository(demo: true),
        farmId: 'other-farm',
      ),
      'new-pond',
    );
    await _appCreate(DemoAppRepository(), farmId: 'third-farm');
    final prefs = await SharedPreferences.getInstance();
    final rows = prefs
        .getStringList(QuickInputRepository.pondsKey)!
        .map((r) => jsonDecode(r) as Map)
        .toList();
    expect(rows, hasLength(3));
    expect(rows.map((r) => r['farm_id']).toSet(), {
      'farm',
      'other-farm',
      'third-farm',
    });
  });

  for (final status in ['CLOSED', 'ACTIVE']) {
    test('live creation checks the $status name before any write', () async {
      final writes = <http.Request>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'public-test',
        httpClient: MockClient((request) async {
          Object? response;
          if (request.method != 'GET') {
            writes.add(request);
            response = 'unexpected-created-pond';
          } else if (request.url.queryParameters.containsKey('id')) {
            response = [];
          } else {
            expect(request.url.queryParameters['farm_id'], 'eq.farm');
            response = [_saved(status)];
          }
          return http.Response(
            jsonEncode(response),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      await expectLater(
        _quickCreate(
          QuickInputRepository(demo: false, client: client),
          name: ' pond number 6 ',
        ),
        throwsFormatException,
      );
      await expectLater(
        _appCreate(SupabaseAppRepository(client), name: 'POND NUMBER 6'),
        throwsFormatException,
      );
      expect(writes, isEmpty);
    });
  }

  test(
    'a server race returns a conflict without another creation attempt',
    () async {
      var writes = 0;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'public-test',
        httpClient: MockClient((request) async {
          if (request.method == 'GET') {
            return http.Response(
              jsonEncode([]),
              200,
              request: request,
              headers: {'content-type': 'application/json'},
            );
          }
          writes++;
          return http.Response(
            jsonEncode({
              'code': '23505',
              'message': 'A pond with this name already exists in this farm.',
              'details': 'ponds_persistent_farm_name_key',
            }),
            409,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      await expectLater(
        _quickCreate(QuickInputRepository(demo: false, client: client)),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'actionable conflict',
            contains('Open the existing pond'),
          ),
        ),
      );
      expect(writes, 1);
      writes = 0;
      await expectLater(
        _appCreate(SupabaseAppRepository(client)),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'actionable conflict',
            contains('Open the existing pond'),
          ),
        ),
      );
      expect(writes, 1);
    },
  );
}
