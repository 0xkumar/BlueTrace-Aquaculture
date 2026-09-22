import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:aqualedger_mobile/core/data/pond_map_services.dart';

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
}
