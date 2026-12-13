import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/daily_record_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/sampling_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'compact_sampling_harvest_test.dart' show pumpCompact;
import 'record_form_test_support.dart';

final india = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
final today = DateTime(india.year, india.month, india.day);
QuickPond protocolPond({int doc = 87}) => QuickPond({
  'id': 'pond',
  'name': 'Protocol pond',
  'farm_id': 'farm',
  'species': 'VANNAMEI',
  'status': 'ACTIVE',
  'purchased_pl': 125000,
  'stocking_date': seedDate(today.subtract(Duration(days: doc))),
  'previous_feed_kg': 1000,
  'boundary_geojson': {
    'type': 'Polygon',
    'coordinates': [
      [
        [81, 16],
        [81.001, 16],
        [81.001, 16.001],
        [81, 16],
      ],
    ],
  },
  'location_updated_at': today.toIso8601String(),
  'area_square_meters': 10000,
});
Future<void> seedProtocol({int doc = 87}) async {
  SharedPreferences.setMockInitialValues({
    QuickInputRepository.pondsKey: [jsonEncode(protocolPond(doc: doc).data)],
    QuickInputRepository.feedKey: [
      jsonEncode({
        'id': 'feed',
        'pond_id': 'pond',
        'feed_date': seedDate(today),
        'session_number': 1,
        'quantity_kg': 48.6,
      }),
    ],
  });
}

void main() {
  test(
    'sampling removal excludes latest and previous samples from insights and growth',
    () async {
      await seedProtocol();
      final repo = SamplingRepository(QuickInputRepository(demo: true));
      final pond = protocolPond();
      Future<Map<String, dynamic>> sample(String id, int age, double count) =>
          repo.save(
            pond: pond,
            id: id,
            date: today.subtract(Duration(days: age)),
            count: count,
            notes: 'Measured',
          );
      final oldest = await sample('oldest', 4, 200);
      final middle = await sample('middle', 2, 100);
      final latest = await sample('latest', 0, 50);
      final app = DemoAppRepository();
      final before = await app.pondInsights('pond');
      expect(before.averageBodyWeightG, 20);
      expect(before.estimatedBiomassKg, closeTo(2000, .0001));
      expect(before.weeklyGrowthG, 35);
      await repo.delete(pond, middle);
      final withoutMiddle = await app.pondInsights('pond');
      expect(withoutMiddle.weeklyGrowthG, 26.25);
      expect(withoutMiddle.estimatedBiomassKg, before.estimatedBiomassKg);
      final edited = await repo.save(
        pond: pond,
        id: 'latest',
        date: today,
        count: 40,
        notes: 'Corrected',
        original: latest,
      );
      final corrected = await app.pondInsights('pond');
      expect(corrected.averageBodyWeightG, 25);
      expect(corrected.weeklyGrowthG, 35);
      expect(
        corrected.fcr,
        closeTo(
          corrected.totalFeedKg! / corrected.estimatedBiomassKg!,
          .000001,
        ),
      );
      await repo.delete(pond, edited);
      final fallback = await app.pondInsights('pond');
      expect(fallback.averageBodyWeightG, 5);
      expect(fallback.weeklyGrowthG, isNull);
      await repo.delete(pond, oldest);
      final empty = await app.pondInsights('pond');
      expect(empty.averageBodyWeightG, isNull);
      expect(empty.estimatedBiomassKg, isNull);
      expect(empty.estimatedSurvivalPercent, isNull);
      expect(empty.weeklyGrowthG, isNull);
      expect(empty.fcr, isNull);
      expect(empty.totalFeedKg, before.totalFeedKg);
      expect((await app.farmerPonds()).single.doc, 87);
      expect((await app.farmerPonds()).single.latestCount, isNull);
      final daily = DailyRecordRepository(demo: true);
      expect(
        await daily.recordedDates(pond, DailyRecordKind.sampling),
        isEmpty,
      );
      await sample('fresh', 0, 50);
      final restored = await app.pondInsights('pond');
      expect(restored.estimatedBiomassKg, before.estimatedBiomassKg);
      expect(restored.weeklyGrowthG, isNull);
    },
  );

  test(
    'DOC36 without a remaining sample returns to its DOC density model',
    () async {
      await seedProtocol(doc: 36);
      final pond = protocolPond(doc: 36);
      final repo = SamplingRepository(QuickInputRepository(demo: true));
      final app = DemoAppRepository();
      final noSample = await app.pondInsights('pond');
      final added = await repo.save(
        pond: pond,
        id: 'sample',
        date: today,
        count: 50,
        notes: '',
      );
      expect((await app.pondInsights('pond')).averageBodyWeightG, 20);
      await repo.delete(pond, added);
      final after = await app.pondInsights('pond');
      expect(after.averageBodyWeightG, noSample.averageBodyWeightG);
      expect(after.estimatedBiomassKg, noSample.estimatedBiomassKg);
      expect(after.estimatedSurvivalPercent, noSample.estimatedSurvivalPercent);
      expect(after.fcr, noSample.fcr);
      expect(after.weeklyGrowthG, isNull);
    },
  );

  test(
    'stale edits/deletes cannot alter a corrected or recreated sample',
    () async {
      await seedProtocol();
      final pond = protocolPond();
      final repo = SamplingRepository(QuickInputRepository(demo: true));
      final first = await repo.save(
        pond: pond,
        id: 'first',
        date: today,
        count: 50,
        notes: '',
      );
      final updated = await repo.save(
        pond: pond,
        id: 'first',
        date: today,
        count: 40,
        notes: 'Corrected',
        original: first,
      );
      await expectLater(repo.delete(pond, first), throwsFormatException);
      await expectLater(
        repo.save(
          pond: pond,
          id: 'first',
          date: today,
          count: 60,
          notes: '',
          original: first,
        ),
        throwsFormatException,
      );
      await repo.delete(pond, updated);
      await repo.delete(pond, updated);
      await expectLater(
        repo.save(
          pond: pond,
          id: 'first',
          date: today,
          count: 50,
          notes: '',
          original: first,
        ),
        throwsFormatException,
      );
      await repo.save(
        pond: pond,
        id: 'replacement',
        date: today,
        count: 50,
        notes: '',
      );
      await repo.delete(pond, first);
      expect(
        (await DemoAppRepository().pondInsights('pond')).averageBodyWeightG,
        20,
      );
    },
  );

  test(
    'live sampling mutations use the exact observation ID and revision RPCs',
    () async {
      final original = <String, dynamic>{
        'id': 'entry',
        'pond_id': 'pond',
        'sample_date': seedDate(today),
        'count_value': 50,
        'notes': '',
        'updated_at': '2026-10-01T10:00:00Z',
      };
      final saved = {
        ...original,
        'count_value': 40,
        'updated_at': '2026-10-01T11:00:00Z',
      };
      final paths = <String>[];
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          paths.add(request.url.pathSegments.last);
          final body = jsonDecode(request.body) as Map;
          expect(body['p_pond'], 'pond');
          expect(body['p_entry'], 'entry');
          if (request.url.pathSegments.last == 'save_sampling_observation') {
            expect(body['p_expected_revision'], original['updated_at']);
            expect(body['p_count'], 40);
            expect(body['p_date'], seedDate(today));
            return http.Response(
              jsonEncode(saved),
              200,
              request: request,
              headers: {'content-type': 'application/json'},
            );
          }
          expect(body['p_expected_revision'], saved['updated_at']);
          return http.Response(
            'null',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = SamplingRepository(
        QuickInputRepository(demo: false, client: client),
      );
      final result = await repo.save(
        pond: protocolPond(),
        id: 'entry',
        date: today,
        count: 40,
        notes: '',
        original: original,
      );
      await repo.delete(protocolPond(), result);
      expect(paths, [
        'save_sampling_observation',
        'delete_sampling_observation',
      ]);
    },
  );

  test(
    'a missing sampling RPC never falls back to an unprotected write',
    () async {
      var calls = 0;
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          calls++;
          return http.Response(
            jsonEncode({'code': 'PGRST202', 'message': 'Function missing'}),
            404,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = SamplingRepository(
        QuickInputRepository(demo: false, client: client),
      );
      await expectLater(
        repo.save(
          pond: protocolPond(),
          id: 'new',
          date: today,
          count: 50,
          notes: '',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('latest database update'),
          ),
        ),
      );
      expect(calls, 1);
    },
  );

  testWidgets(
    'saved sampling has cancel/edit/delete and permits a fresh addition',
    (tester) async {
      seedRecordPond();
      await pumpCompact(tester, QuickInputKind.sampling);
      final count = find.byKey(const ValueKey('quick-record-count per kg'));
      final save = find.byKey(const ValueKey('save-daily-sampling'));
      await tester.enterText(count, '50');
      await tester.tap(save);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-daily-sampling')));
      await tester.pumpAndSettle();
      await tester.enterText(count, '40');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(count).controller!.text, '50');
      final delete = find.byKey(const ValueKey('delete-sampling-observation'));
      await tester.ensureVisible(delete);
      expect(
        find.ancestor(of: delete, matching: find.byType(ListView)),
        findsOneWidget,
      );
      expect(tester.getRect(delete).right, greaterThan(300));
      await tester.tap(delete);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(count).controller!.text, '50');
      await tester.tap(delete);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-delete-sampling')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(count).controller!.text, isEmpty);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.enterText(count, '60');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(count).enabled, isFalse);
      expect(tester.widget<TextField>(count).controller!.text, '60');
      final prefs = await SharedPreferences.getInstance();
      final live = prefs
          .getStringList(SamplingRepository.demoKey)!
          .map((s) => jsonDecode(s) as Map)
          .where((r) => r['deleted'] != true);
      expect(live, hasLength(1));
      expect(live.single['count_value'], 60);
      expect(tester.takeException(), isNull);
    },
  );
}
