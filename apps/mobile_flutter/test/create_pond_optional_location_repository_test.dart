import 'dart:convert';

import 'package:aqualedger_mobile/core/data/pond_edit_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/core/domain/pond_location.dart';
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
  final pin = PondLocation(16.512, 81.471);

  Future<String> create(
    QuickInputRepository repository, {
    String? locationText,
    PondBoundary? mapBoundary,
    PondLocation? location,
  }) => repository.createPond(
    id: 'pond',
    farmId: 'farm',
    name: 'Pond 1',
    area: 2,
    areaUnit: 'acre',
    depth: 5,
    depthUnit: 'feet',
    locationText: locationText,
    mapBoundary: mapBoundary,
    location: location,
  );

  SupabaseClient clientFor(
    Future<http.Response> Function(http.Request) handler,
  ) {
    final client = SupabaseClient(
      'https://example.supabase.co',
      'public-test',
      httpClient: MockClient(handler),
    );
    addTearDown(client.dispose);
    return client;
  }

  http.Response jsonResponse(http.Request request, Object? value) =>
      http.Response(
        jsonEncode(value),
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );

  group('optional written location in demo storage', () {
    for (final text in <String?>[null, '', ' \n\t ']) {
      test(
        'omitting or leaving location blank stores no text: $text',
        () async {
          final repository = QuickInputRepository(demo: true);
          expect(await create(repository, locationText: text), 'pond');
          final pond = (await repository.ponds()).single.data;
          expect(pond['location_text'], isNull);
          expect(pond['stocking_date'], isNull);
          expect(pond['purchased_pl'], 0);
          expect(pond['area'], 2);
          expect(pond['depth'], 5);
        },
      );
    }

    test('trimmed location survives reload and opens in Edit Pond', () async {
      await create(
        QuickInputRepository(demo: true),
        locationText: '  Near east canal, Village Road  ',
      );
      final reloaded = QuickInputRepository(demo: true);
      expect(
        (await reloaded.ponds()).single.data['location_text'],
        'Near east canal, Village Road',
      );
      final context = await PondEditRepository(demo: true).context('pond');
      expect(context.pond['location_text'], 'Near east canal, Village Road');
      expect(context.cycle, isNull);
      expect(context.canEditStocking, isFalse);
    });

    test('maximum-length location is accepted after trimming', () async {
      final text = List.filled(160, 'a').join();
      final repository = QuickInputRepository(demo: true);
      await create(repository, locationText: '  $text  ');
      expect((await repository.ponds()).single.data['location_text'], text);
    });
  });

  group('live create requests', () {
    for (final coordinates in ['none', 'pin', 'boundary']) {
      test('written location saves atomically with $coordinates', () async {
        final writes = <http.Request>[];
        final client = clientFor((request) async {
          if (request.method == 'GET') return jsonResponse(request, []);
          writes.add(request);
          return jsonResponse(request, 'pond');
        });
        await create(
          QuickInputRepository(demo: false, client: client),
          locationText: '  East canal  ',
          mapBoundary: coordinates == 'boundary' ? outline : null,
          location: coordinates == 'pin' ? pin : null,
        );

        expect(writes, hasLength(1));
        expect(
          writes.single.url.path,
          '/rest/v1/rpc/create_pond_with_location_text',
        );
        final payload = jsonDecode(writes.single.body) as Map;
        final pond = payload['p_pond'] as Map;
        expect(pond['location_text'], 'East canal');
        expect(pond['name'], 'Pond 1');
        expect(pond['area'], 2);
        expect(pond['area_unit'], 'acre');
        expect(
          pond['area_square_meters'],
          2 * PondMeasurements.squareMetersPerAcre,
        );
        expect(pond['depth'], 5);
        expect(pond['depth_unit'], 'feet');
        expect(pond['depth_meters'], closeTo(1.524, 1e-9));
        expect(pond['stocking_date'], isNull);
        expect(pond['purchased_pl'], 0);
        expect(pond['boundary_geojson'], isNull);
        expect(
          pond['map_boundary_geojson'],
          coordinates == 'boundary' ? outline.toGeoJson() : isNull,
        );
        if (coordinates == 'pin') {
          expect(pond['pin_latitude'], pin.latitude);
          expect(pond['pin_longitude'], pin.longitude);
        }
        expect(payload.containsKey('p_total_pl_price'), isTrue);
        expect(payload.containsKey('p_transportation_other_expenses'), isTrue);
      });
    }

    for (final coordinates in ['none', 'pin', 'boundary']) {
      test('blank location retains the existing $coordinates RPC', () async {
        final writes = <http.Request>[];
        final client = clientFor((request) async {
          if (request.method == 'GET') return jsonResponse(request, []);
          writes.add(request);
          return jsonResponse(request, 'pond');
        });
        await create(
          QuickInputRepository(demo: false, client: client),
          locationText: ' \n\t ',
          mapBoundary: coordinates == 'boundary' ? outline : null,
          location: coordinates == 'pin' ? pin : null,
        );
        expect(writes, hasLength(1));
        final rpc = switch (coordinates) {
          'boundary' => 'create_pond_with_boundary_location',
          'pin' => 'create_pond_with_location',
          _ => 'create_pond_with_initial_costs',
        };
        expect(writes.single.url.path, '/rest/v1/rpc/$rpc');
        final pond = (jsonDecode(writes.single.body) as Map)['p_pond'] as Map;
        expect(pond.containsKey('location_text'), isFalse);
      });
    }

    test(
      'missing migration reports failure without dropping location',
      () async {
        final writes = <http.Request>[];
        final client = clientFor((request) async {
          if (request.method == 'GET') return jsonResponse(request, []);
          writes.add(request);
          return http.Response(
            '{"code":"PGRST202","message":"Missing function"}',
            404,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        });
        await expectLater(
          create(
            QuickInputRepository(demo: false, client: client),
            locationText: 'East canal',
          ),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              contains('your pond was not created'),
            ),
          ),
        );
        expect(writes, hasLength(1));
        expect(
          writes.single.url.path,
          '/rest/v1/rpc/create_pond_with_location_text',
        );
      },
    );

    for (final savedText in <String?>[' East canal ', 'West road', null]) {
      final matches = savedText?.trim() == 'East canal';
      test(
        'retry with $savedText is read-only and ${matches ? 'succeeds' : 'fails'}',
        () async {
          final requests = <http.Request>[];
          final client = clientFor((request) async {
            requests.add(request);
            return jsonResponse(request, {
              'id': 'pond',
              'location_text': savedText,
              'map_boundary_geojson': outline.toGeoJson(),
            });
          });
          final operation = create(
            QuickInputRepository(demo: false, client: client),
            locationText: '  East canal  ',
            mapBoundary: outline,
          );
          if (matches) {
            expect(await operation, 'pond');
          } else {
            await expectLater(operation, throwsFormatException);
          }
          expect(requests, hasLength(1));
          expect(requests.single.method, 'GET');
          expect(
            requests.single.url.queryParameters['select']!.split(','),
            containsAll(['id', 'location_text', 'map_boundary_geojson']),
          );
        },
      );
    }

    test('overlong location is rejected before any backend request', () async {
      final requests = <http.Request>[];
      final client = clientFor((request) async {
        requests.add(request);
        return jsonResponse(request, []);
      });
      await expectLater(
        create(
          QuickInputRepository(demo: false, client: client),
          locationText: List.filled(161, 'a').join(),
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('160'),
          ),
        ),
      );
      expect(requests, isEmpty);
    });
  });
}
