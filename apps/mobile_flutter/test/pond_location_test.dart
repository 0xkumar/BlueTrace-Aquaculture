import 'dart:convert';
import 'package:aqualedger_mobile/core/data/pond_edit_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_location.dart';
import 'package:aqualedger_mobile/core/domain/pond_measurements.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'valid pins round-trip, including zero coordinates; invalid pairs fail',
    () {
      final point = PondLocation(0, 0);
      expect(PondLocation.fromRow(point.fields), point);
      expect(PondLocation.fromRow({}), isNull);
      expect(
        PondLocation.fromRow(PondLocation(16.5123456, 81.4712345).fields),
        PondLocation(16.5123456, 81.4712345),
      );
      for (final bad in [double.nan, double.infinity, 91.0, -91.0]) {
        expect(() => PondLocation(bad, 81), throwsFormatException);
      }
      expect(() => PondLocation(16, 181), throwsFormatException);
      expect(
        () => PondLocation.fromRow({'pin_latitude': 16}),
        throwsFormatException,
      );
      expect(
        () => PondLocation.fromRow({'pin_latitude': '16', 'pin_longitude': 81}),
        throwsFormatException,
      );
    },
  );

  Future<QuickInputRepository> create({PondLocation? location}) async {
    final repo = QuickInputRepository(demo: true);
    await repo.createPond(
      id: 'pond',
      farmId: 'farm',
      name: 'Pond 1',
      area: 2,
      areaUnit: 'acre',
      depth: 5,
      depthUnit: 'feet',
      location: location,
    );
    return repo;
  }

  PondDetailsDraft edit({PondLocation? location}) => PondDetailsDraft(
    pondId: 'pond',
    name: 'Renamed Pond',
    area: 2,
    areaUnit: 'acre',
    depth: 5,
    depthUnit: 'feet',
    location: location,
  );

  test(
    'creating, replacing and ordinarily editing a pin preserves measurements',
    () async {
      final point = PondLocation(16.512, 81.471);
      final quick = await create(location: point);
      final edits = PondEditRepository(demo: true);
      var row = (await quick.ponds()).single.data;
      expect(PondLocation.fromRow(row), point);
      expect(
        row['area_square_meters'],
        2 * PondMeasurements.squareMetersPerAcre,
      );
      await edits.updatePond(edit());
      row = (await quick.ponds()).single.data;
      expect(PondLocation.fromRow(row), point);
      final revised = PondLocation(16.6, 81.5);
      await edits.updatePond(edit(location: revised));
      row = (await quick.ponds()).single.data;
      expect(PondLocation.fromRow(row), revised);
      expect(row['area'], 2);
      expect(row['depth'], 5);
      expect(
        row['area_square_meters'],
        2 * PondMeasurements.squareMetersPerAcre,
      );
      expect(row['boundary_geojson'], isNull);
    },
  );

  test(
    'ponds without pins remain editable and retain the normal create flow',
    () async {
      final quick = await create();
      await PondEditRepository(demo: true).updatePond(edit());
      expect(PondLocation.fromRow((await quick.ponds()).single.data), isNull);
    },
  );

  test(
    'ordinary mapped-pond edits preserve geometry and its exact area',
    () async {
      final quick = await create();
      final prefs = await SharedPreferences.getInstance();
      final row = (await quick.ponds()).single.data;
      final boundary = {
        'type': 'Polygon',
        'coordinates': [
          [
            [81, 16],
            [81.001, 16],
            [81, 16.001],
            [81, 16],
          ],
        ],
      };
      row.addAll({
        'boundary_geojson': boundary,
        'area': 2.004,
        'area_square_meters': 8110.123,
        'centroid_latitude': 16.0003,
        'centroid_longitude': 81.0003,
      });
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(row),
      ]);
      await PondEditRepository(
        demo: true,
      ).updatePond(edit(location: PondLocation(16, 81)));
      final saved = (await quick.ponds()).single.data;
      expect(saved['boundary_geojson'], boundary);
      expect(saved['area_square_meters'], 8110.123);
      expect(saved['area'], 2.004);
    },
  );

  test(
    'live create and edit use atomic location RPCs, never a silent fallback',
    () async {
      final requests = <String>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'public-test',
        httpClient: MockClient((request) async {
          requests.add('${request.method} ${request.url.path}');
          if (request.method == 'GET') {
            return http.Response('[]', 200, request: request);
          }
          final body = jsonDecode(request.body) as Map;
          if (request.url.path.endsWith('create_pond_with_location')) {
            expect(body['p_pond']['pin_latitude'], 16.512);
            expect(body['p_pond']['area'], 2);
          } else {
            expect(
              request.url.path,
              endsWith('edit_pond_details_with_location'),
            );
            expect(body['p_pin_longitude'], 81.471);
            expect(body['p_area'], 2);
          }
          return http.Response(
            '"pond"',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final point = PondLocation(16.512, 81.471);
      await QuickInputRepository(demo: false, client: client).createPond(
        id: 'pond',
        farmId: 'farm',
        name: 'Pond 1',
        area: 2,
        depth: 5,
        location: point,
      );
      await PondEditRepository(
        demo: false,
        client: client,
      ).updatePond(edit(location: point));
      expect(requests.where((r) => r.startsWith('POST')).length, 2);
    },
  );

  test(
    'missing location migration fails clearly without creating an unmapped pond',
    () async {
      var writes = 0;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'public-test',
        httpClient: MockClient((request) async {
          if (request.method == 'GET') {
            return http.Response('[]', 200, request: request);
          }
          writes++;
          return http.Response(
            '{"code":"PGRST202","message":"Missing function"}',
            404,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      await expectLater(
        QuickInputRepository(demo: false, client: client).createPond(
          id: 'pond',
          farmId: 'farm',
          name: 'Pond 1',
          area: 2,
          depth: 5,
          location: PondLocation(16, 81),
        ),
        throwsFormatException,
      );
      expect(writes, 1);
    },
  );
}
