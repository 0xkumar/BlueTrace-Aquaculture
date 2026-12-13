import 'dart:convert';

import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'demo crop total includes all sessions and excludes older crop feed',
    () async {
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({'id': 'pond-1', 'stocking_date': '2026-10-01'}),
        ],
        QuickInputRepository.feedKey: [
          jsonEncode({
            'pond_id': 'pond-1',
            'feed_date': '2026-09-30',
            'quantity_kg': 9,
          }),
          jsonEncode({
            'pond_id': 'pond-1',
            'feed_date': '2026-10-01',
            'quantity_kg': 2,
          }),
          jsonEncode({
            'pond_id': 'pond-1',
            'feed_date': '2026-10-02',
            'quantity_kg': 3,
          }),
          jsonEncode({
            'pond_id': 'other',
            'feed_date': '2026-10-02',
            'quantity_kg': 12,
          }),
        ],
      });
      final repository = PondOverviewRepository(demo: true);
      expect(await repository.cropTotalFeedKg('pond-1'), 5);
      expect(await repository.cropTotalFeedKg('missing'), isNull);
    },
  );

  test(
    'live crop total filters by current stocking date and sums feed rows',
    () async {
      Uri? feedQuery;
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          final table = request.url.pathSegments.last;
          if (table == 'ponds') {
            return http.Response(
              jsonEncode({'stocking_date': '2026-10-01'}),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          if (table == 'pond_crop_cycles') {
            return http.Response(
              jsonEncode({'id': 'crop-current'}),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          if (table == 'pond_feed_entries') {
            feedQuery = request.url;
            return http.Response(
              jsonEncode([
                {'quantity_kg': 1.25},
                {'quantity_kg': 2.75},
              ]),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          if (table == 'pond_nursery_transfers') {
            return http.Response(
              jsonEncode([
                {
                  'source_pond_id': 'pond-1',
                  'source_crop_id': 'crop-current',
                  'destination_pond_id': 'pond-2',
                  'destination_crop_id': 'crop-target',
                  'inherited_feed_kg': 1.5,
                },
                {
                  'source_pond_id': 'pond-1',
                  'source_crop_id': 'crop-previous',
                  'destination_pond_id': 'pond-3',
                  'destination_crop_id': 'crop-older',
                  'inherited_feed_kg': 20,
                },
              ]),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          throw StateError('Unexpected request: ${request.url}');
        }),
      );
      addTearDown(client.dispose);
      final repository = PondOverviewRepository(demo: false, client: client);
      final breakdown = await repository.cropFeedBreakdown('pond-1');
      expect(breakdown?.actualFeedKg, 4);
      expect(breakdown?.transferredOutKg, 1.5);
      expect(breakdown?.totalKg, 2.5);
      expect(feedQuery?.queryParameters['pond_id'], 'eq.pond-1');
      expect(feedQuery?.queryParameters['feed_date'], 'gte.2026-10-01');
    },
  );

  test(
    'demo transfer conserves crop feed across source and destination',
    () async {
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({'id': 'source', 'stocking_date': '2026-09-01'}),
          jsonEncode({'id': 'destination', 'stocking_date': '2026-10-01'}),
        ],
        QuickInputRepository.feedKey: [
          jsonEncode({
            'pond_id': 'source',
            'feed_date': '2026-09-30',
            'quantity_kg': 100,
          }),
          jsonEncode({
            'pond_id': 'destination',
            'feed_date': '2026-09-30',
            'quantity_kg': 7,
          }),
          jsonEncode({
            'pond_id': 'destination',
            'feed_date': '2026-10-02',
            'quantity_kg': 10,
          }),
        ],
        'aqualedger.demo.nursery_transfers.v1': [
          jsonEncode({
            'source_pond_id': 'source',
            'destination_pond_id': 'destination',
            'shift_date': '2026-10-01',
            'inherited_feed_kg': 20,
            'pl_shifted': 50000,
          }),
        ],
      });
      final repo = PondOverviewRepository(demo: true);
      final source = (await repo.cropFeedBreakdown('source'))!;
      final destination = (await repo.cropFeedBreakdown('destination'))!;
      expect(source.totalKg, 80);
      expect(destination.totalKg, 30);
      expect(source.totalKg + destination.totalKg, 110);
      expect(destination.actualFeedKg, 10);
      expect(destination.carriedInKg, 20);
      expect(await repo.shiftedOutPl('source'), 50000);
      expect(await repo.shiftedOutPl('destination'), 0);
    },
  );
}
