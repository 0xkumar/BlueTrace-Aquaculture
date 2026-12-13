import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('pond summary carries its saved check tray count into history UI', () async {
    Uri? pondQuery;
    final client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        final table = request.url.pathSegments.last;
        Object rows = <Map<String, Object?>>[];
        if (table == 'ponds') {
          pondQuery = request.url;
          rows = [
            {
              'id': 'pond-1',
              'farm_id': 'farm-1',
              'name': 'Pond Number 6',
              'species': 'VANNAMEI',
              'status': 'ACTIVE',
              'stocking_date': '2026-09-01',
              'purchased_pl': 100000,
              'bonus_pl': 0,
              'check_tray_count': 3,
              'boundary_geojson': null,
              'area_square_meters': null,
              'location_updated_at': null,
            },
          ];
        }
        return http.Response(
          jsonEncode(rows),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);

    final ponds = await SupabaseAppRepository(client).farmerPonds();
    expect(pondQuery?.queryParameters['select'], contains('check_tray_count'));
    expect(ponds.single.checkTrayCount, 3);
  });
}
