import 'dart:convert';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_history_doc.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_harvest.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_tables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

PondHistory _history({DateTime? oldOrigin}) => PondHistory(
  feedEntries: [
    PondFeedHistoryEntry(date: DateTime(2025, 6, 1), session: 1, quantityKg: 5),
  ],
  applications: const [],
  counts: [PondCountHistoryEntry(date: DateTime(2025, 6, 1), count: 40)],
  waterReports: [
    PondWaterHistoryEntry(
      date: DateTime(2025, 6, 1),
      measurements: const {'ph': 7.8},
      notes: '',
    ),
  ],
  vibrioReports: [
    PondVibrioHistoryEntry(
      date: DateTime(2025, 6, 1),
      yellowColonies: 2,
      greenColonies: 1,
      totalVibrioCount: 3,
      totalBacteriaCount: null,
      notes: '',
    ),
  ],
  currentCropStartDate: DateTime(2025, 7, 1),
  cropCycles: [
    PondCropHistoryEntry(
      stockingDate: DateTime(2025, 5, 1),
      cultureOriginDate: oldOrigin ?? DateTime(2025, 4, 1),
      closedAt: DateTime(2025, 6, 10),
      stockings: const [],
    ),
    PondCropHistoryEntry(
      stockingDate: DateTime(2025, 7, 1),
      closedAt: DateTime(2025, 7, 5),
      stockings: const [],
    ),
  ],
);
void main() {
  test('historic nursery crop keeps culture age after later crop starts', () {
    final h = _history();
    expect(pondHistoryCultureDay(h, DateTime(2025, 6, 1)), 61);
    expect(pondHarvestDoc(h, DateTime(2025, 6, 1)), 61);
    expect(
      pondHistoryCultureOrigin(h, DateTime(2025, 5, 1)),
      DateTime.utc(2025, 4, 1),
    );
    expect(pondHistoryCultureDay(h, DateTime(2025, 7, 3)), 2);
  });
  test('unknown or invalid origins never invent DOC', () {
    expect(
      pondHistoryCultureDay(
        const PondHistory(feedEntries: [], applications: [], counts: []),
        DateTime(2025, 6, 1),
      ),
      isNull,
    );
    expect(
      pondHistoryCultureDay(
        _history(oldOrigin: DateTime(2025, 5, 2)),
        DateTime(2025, 6, 1),
      ),
      isNull,
    );
  });
  for (final page in ['sampling', 'water', 'microbiology', 'feed']) {
    testWidgets('historic $page uses the old recorded nursery origin', (
      tester,
    ) async {
      final h = _history();
      final child = switch (page) {
        'sampling' => PondSamplingTable(history: h),
        'water' => PondWaterMatrix(history: h),
        'microbiology' => PondMicrobiologyMatrix(history: h),
        _ => PondFeedWeeklyTables(history: h),
      };
      await tester.pumpWidget(
        MaterialApp(
          theme: AquaTheme.light,
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('DOC 61', findRichText: true), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
  test('live crop history loads biological origins for past cycles', () async {
    final seen = <Uri>[];
    final client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        seen.add(request.url);
        final table = request.url.pathSegments.last;
        if (table == 'get_pond_financials') {
          return http.Response(
            jsonEncode({'code': '42501', 'message': 'Denied'}),
            403,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        final Object rows = switch (table) {
          'ponds' => {'species': 'VANNAMEI'},
          'pond_crop_cycles' => [
            {
              'id': 'new',
              'stocking_date': '2025-07-01',
              'closed_at': '2025-07-05T00:00:00Z',
            },
            {
              'id': 'old',
              'stocking_date': '2025-05-01',
              'culture_origin_date': '2025-04-01',
              'closed_at': '2025-06-10T00:00:00Z',
            },
          ],
          _ => [],
        };
        return http.Response(
          jsonEncode(rows),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    final h = await SupabaseAppRepository(client).pondHistory('pond');
    expect(h.cropCycles.last.cultureOriginDate, DateTime(2025, 4, 1));
    expect(pondHarvestDoc(h, DateTime(2025, 6, 1)), 61);
    expect(
      seen
          .singleWhere((uri) => uri.pathSegments.last == 'pond_crop_cycles')
          .queryParameters['select'],
      contains('culture_origin_date'),
    );
  });
  test('selected archive preserves its saved origin on the crop model', () {
    final archive = PondCycleArchive.fromJson({
      'cycle': {
        'id': 'old',
        'pond_id': 'pond',
        'cycle_number': 1,
        'stocking_date': '2025-05-01',
        'culture_origin_date': '2025-04-01',
        'closed_at': '2025-06-10',
      },
    }, 'pond');
    expect(
      archive.history.cropCycles.single.cultureOriginDate,
      DateTime(2025, 4, 1),
    );
    expect(pondHarvestDoc(archive.history, DateTime(2025, 6, 1)), 61);
  });
}
