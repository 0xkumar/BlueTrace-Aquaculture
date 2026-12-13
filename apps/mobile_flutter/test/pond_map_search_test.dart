import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:aqualedger_mobile/core/data/pond_map_services.dart';
import 'dart:convert';
import 'package:latlong2/latlong.dart';

void main() {
  test(
    'coordinates work offline and are interpreted as latitude, longitude',
    () async {
      final service = PondLocationSearch(
        client: MockClient((_) => throw StateError('No network allowed')),
      );
      addTearDown(service.dispose);
      final found = await service.search('16.54, 81.52');
      expect(found.single.location.latitude, 16.54);
      expect(found.single.location.longitude, 81.52);
      expect(() => service.search('99, 180'), throwsFormatException);
    },
  );
  test('place search uses non-stored WGS84 results', () async {
    final service = PondLocationSearch(
      client: MockClient((request) async {
        expect(request.url.queryParameters['forStorage'], 'false');
        expect(request.url.queryParameters['outSR'], '4326');
        expect(request.url.queryParameters['SingleLine'], 'Bhimavaram');
        return http.Response(
          '{"candidates":[{"address":"Bhimavaram","location":{"x":81.52,"y":16.54}}]}',
          200,
        );
      }),
    );
    addTearDown(service.dispose);
    final found = await service.search(' Bhimavaram ');
    expect(found.single.label, 'Bhimavaram');
    expect(found.single.location.latitude, 16.54);
  });
  test('provider errors offer a manual-navigation fallback', () async {
    final service = PondLocationSearch(
      client: MockClient((_) async => http.Response('{"error":{}}', 200)),
    );
    addTearDown(service.dispose);
    expect(() => service.search('Bhimavaram'), throwsFormatException);
  });

  test(
    'short queries do not call the service; coordinates work offline',
    () async {
      final service = PondLocationSearch(
        client: MockClient((_) => throw StateError('Unexpected network')),
      );
      addTearDown(service.dispose);
      expect(await service.suggest('  Bh '), isEmpty);
      final suggestion = (await service.suggest('16.54, 81.52')).single;
      final found = await service.resolve(suggestion);
      expect(found.location, const LatLng(16.54, 81.52));
      await expectLater(service.suggest('99, 180'), throwsFormatException);
    },
  );

  test(
    'autocomplete returns distinct places and resolves only the selected suggestion',
    () async {
      final paths = <String>[];
      const label = 'భీమవరం, Andhra Pradesh, IND';
      final service = PondLocationSearch(
        client: MockClient((request) async {
          paths.add(request.url.path);
          final query = request.url.queryParameters;
          if (request.url.path.endsWith('/suggest')) {
            expect(query['text'], 'Bhim');
            expect(query['location'], '81.52,16.54');
            expect(query['maxSuggestions'], '5');
            return http.Response(
              jsonEncode({
                'suggestions': [
                  {'text': label, 'magicKey': 'place-1', 'isCollection': false},
                  {
                    'text': label,
                    'magicKey': 'duplicate',
                    'isCollection': false,
                  },
                  {
                    'text': 'Bhimavaram Rural',
                    'magicKey': 'place-2',
                    'isCollection': false,
                  },
                  {
                    'text': 'Shops',
                    'magicKey': 'collection',
                    'isCollection': true,
                  },
                  {'text': 'Missing key'},
                  {'text': '', 'magicKey': 'empty'},
                  null,
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          expect(request.url.path, endsWith('/findAddressCandidates'));
          expect(query['SingleLine'], label);
          expect(query['magicKey'], 'place-1');
          expect(query['forStorage'], 'false');
          expect(query['outSR'], '4326');
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'address': label,
                  'location': {'x': 81.52, 'y': 16.54},
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(service.dispose);
      final suggestions = await service.suggest(
        ' Bhim ',
        near: const LatLng(16.54, 81.52),
      );
      expect(suggestions.map((s) => s.label), [label, 'Bhimavaram Rural']);
      expect(paths, hasLength(1));
      final place = await service.resolve(suggestions.first);
      expect(paths, hasLength(2));
      expect(place.label, label);
      expect(place.location, const LatLng(16.54, 81.52));
    },
  );

  test(
    'autocomplete handles empty and malformed responses with a clear fallback',
    () async {
      for (final response in [
        http.Response('{"error":{}}', 200),
        http.Response('not json', 200),
        http.Response('[]', 200),
        http.Response('{}', 200),
        http.Response('unavailable', 503),
      ]) {
        final service = PondLocationSearch(
          client: MockClient((_) async => response),
        );
        addTearDown(service.dispose);
        await expectLater(service.suggest('Bhim'), throwsFormatException);
      }
      final empty = PondLocationSearch(
        client: MockClient(
          (_) async => http.Response('{"suggestions":[]}', 200),
        ),
      );
      addTearDown(empty.dispose);
      expect(await empty.suggest('Bhim'), isEmpty);
    },
  );

  test(
    'missing or unlocatable suggestions cannot silently choose another location',
    () async {
      final service = PondLocationSearch(
        client: MockClient(
          (_) async => http.Response('{"candidates":[]}', 200),
        ),
      );
      addTearDown(service.dispose);
      await expectLater(
        service.resolve(const MapPlaceSuggestion('Missing')),
        throwsFormatException,
      );
      await expectLater(
        service.resolve(const MapPlaceSuggestion('Empty', magicKey: 'key')),
        throwsFormatException,
      );
    },
  );
}
