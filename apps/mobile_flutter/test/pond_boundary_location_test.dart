import 'dart:convert';
import 'package:aqualedger_mobile/core/data/pond_edit_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/core/domain/pond_measurements.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final outline = PondBoundary(const [
    LatLng(16, 81),
    LatLng(16, 81.001),
    LatLng(16.001, 81.001),
  ]);
  final revised = PondBoundary(const [
    LatLng(17, 82),
    LatLng(17, 82.001),
    LatLng(17.001, 82.001),
  ]);
  Future<String> create(QuickInputRepository repo) => repo.createPond(
    id: 'pond',
    farmId: 'farm',
    name: 'Pond 1',
    area: 2,
    depth: 5,
    mapBoundary: outline,
  );
  PondDetailsDraft edit({PondBoundary? boundary, double area = 2}) =>
      PondDetailsDraft(
        pondId: 'pond',
        name: 'Renamed Pond',
        area: area,
        areaUnit: 'acre',
        depth: 5,
        depthUnit: 'feet',
        mapBoundary: boundary,
      );

  test(
    'location outline comparison handles canonical winding and start point',
    () {
      expect(
        outline.sameOutline(PondBoundary(outline.points.reversed)),
        isTrue,
      );
      expect(
        outline.sameOutline(
          PondBoundary([...outline.points.skip(1), outline.points.first]),
        ),
        isTrue,
      );
      expect(outline.sameOutline(revised), isFalse);
      expect(outline.sameOutline(null), isFalse);
      expect(
        PondBoundary.locationFromRow({
          'boundary_geojson': outline.toGeoJson(),
        })!.sameOutline(outline),
        isTrue,
      );
      expect(
        PondBoundary.locationFromRow({
          'map_boundary_geojson': revised.toGeoJson(),
          'boundary_geojson': outline.toGeoJson(),
        })!.sameOutline(revised),
        isTrue,
      );
    },
  );

  test(
    'demo boundary persists across reload, replacement and size correction',
    () async {
      await create(QuickInputRepository(demo: true));
      final reload = QuickInputRepository(demo: true);
      var row = (await reload.ponds()).single.data;
      expect(PondBoundary.locationFromRow(row)!.sameOutline(outline), isTrue);
      expect(row['boundary_geojson'], isNull);
      expect(
        row['area_square_meters'],
        2 * PondMeasurements.squareMetersPerAcre,
      );
      final edits = PondEditRepository(demo: true);
      await edits.updatePond(edit(area: 3));
      row = (await reload.ponds()).single.data;
      expect(PondBoundary.locationFromRow(row)!.sameOutline(outline), isTrue);
      await edits.updatePond(edit(area: 3, boundary: revised));
      row = (await reload.ponds()).single.data;
      expect(PondBoundary.locationFromRow(row)!.sameOutline(revised), isTrue);
      expect(
        row['area_square_meters'],
        3 * PondMeasurements.squareMetersPerAcre,
      );
      expect(row['pin_latitude'], closeTo(revised.centroid.latitude, 1e-9));
      expect(row['map_boundary_updated_at'], isNotNull);
    },
  );

  test(
    'legacy footprint is retained as location data when its entered size changes',
    () async {
      await create(QuickInputRepository(demo: true));
      final prefs = await SharedPreferences.getInstance();
      final row =
          jsonDecode(prefs.getStringList(QuickInputRepository.pondsKey)!.single)
              as Map<String, dynamic>;
      row.remove('map_boundary_geojson');
      row['boundary_geojson'] = outline.toGeoJson();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(row),
      ]);
      await PondEditRepository(demo: true).updatePond(edit(area: 3));
      final saved = (await QuickInputRepository(
        demo: true,
      ).ponds()).single.data;
      expect(saved['boundary_geojson'], isNull);
      expect(PondBoundary.locationFromRow(saved)!.sameOutline(outline), isTrue);
      expect(saved['area'], 3);
    },
  );

  test('live create and edit each use one atomic boundary RPC', () async {
    final writes = <String>[];
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test',
      httpClient: MockClient((r) async {
        if (r.method == 'GET') return http.Response('[]', 200, request: r);
        writes.add(r.url.path);
        final body = jsonDecode(r.body) as Map;
        if (r.url.path.endsWith('create_pond_with_boundary_location')) {
          expect(body['p_pond']['map_boundary_geojson'], outline.toGeoJson());
          expect(body['p_pond']['area'], 2);
          expect(body['p_pond']['boundary_geojson'], isNull);
        } else {
          expect(
            r.url.path,
            endsWith('edit_pond_details_with_boundary_location'),
          );
          expect(body['p_map_boundary'], revised.toGeoJson());
          expect(body['p_area'], 2);
          expect(body.containsKey('p_pin_latitude'), isFalse);
        }
        return http.Response(
          '"pond"',
          200,
          request: r,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    await create(QuickInputRepository(demo: false, client: client));
    await PondEditRepository(
      demo: false,
      client: client,
    ).updatePond(edit(boundary: revised));
    expect(writes, hasLength(2));
  });

  for (final same in [true, false]) {
    test(
      'retry with ${same ? 'same' : 'changed'} outline ${same ? 'succeeds' : 'fails'} without a second write',
      () async {
        var writes = 0;
        final client = SupabaseClient(
          'https://example.supabase.co',
          'test',
          httpClient: MockClient((r) async {
            if (r.method != 'GET') writes++;
            return http.Response(
              jsonEncode({
                'id': 'pond',
                'map_boundary_geojson':
                    (same ? PondBoundary(outline.points.reversed) : revised)
                        .toGeoJson(),
              }),
              200,
              request: r,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
        addTearDown(client.dispose);
        final operation = create(
          QuickInputRepository(demo: false, client: client),
        );
        if (same) {
          expect(await operation, 'pond');
        } else {
          await expectLater(operation, throwsFormatException);
        }
        expect(writes, 0);
      },
    );
  }

  test(
    'missing boundary migration fails without silently dropping the outline',
    () async {
      var writes = 0;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient((r) async {
          if (r.method == 'GET') return http.Response('[]', 200, request: r);
          writes++;
          return http.Response(
            '{"code":"PGRST202","message":"Missing function"}',
            404,
            request: r,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      await expectLater(
        create(QuickInputRepository(demo: false, client: client)),
        throwsFormatException,
      );
      expect(writes, 1);
    },
  );
}
