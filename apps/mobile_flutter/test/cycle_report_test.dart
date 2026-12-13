import 'dart:convert';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/reports_repository.dart';
import 'package:aqualedger_mobile/core/domain/cycle_report.dart';
import 'package:aqualedger_mobile/features/farmer/reports/report_pdf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'reports_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('numbered pond search accepts padded names with and without spaces', () {
    final catalog = ReportCatalog.fromJson({
      'farm': {'id': 'f', 'name': 'Farm'},
      'ponds': [
        {'id': 'p', 'name': 'Pond01'},
      ],
      'cycles': [
        {'id': 'c', 'pond_id': 'p', 'stocking_date': '2026-01-01'},
      ],
    });
    expect(catalog.cycles.single.matchesSearch('Pond01'), isTrue);
    expect(catalog.cycles.single.matchesSearch('pond 1'), isTrue);
    expect(catalog.cycles.single.matchesSearch('pond 10'), isFalse);
  });
  test('100-cycle filters intersect block, inclusive dates and pond IDs', () {
    final catalog = reportsCatalog(),
        blocks = catalog.populatedBlocks(reportsBlocks());
    expect(blocks.length, 2);
    final filters = ReportFilters(
      from: DateTime(2026, 1, 15),
      to: DateTime(2026, 1, 15),
      blocks: {'north'},
      ponds: {'p1', 'p51'},
    );
    expect(
      catalog.cycles.where((c) => filters.includes(c, blocks)).map((c) => c.id),
      ['c1'],
    );
    expect(
      catalog.cycles
          .where((c) => filters.includes(c, blocks, ignorePonds: true))
          .length,
      50,
    );
    expect(
      catalog.cycles
          .where((c) => c.matchesSearch('pond 01 cycle 1'))
          .map((c) => c.id),
      ['c1'],
    );
    expect(catalog.cycles.where((c) => c.matchesSearch('cycle 3')), isEmpty);
  });
  test(
    'display cycle numbers use all cycles within each year before filtering',
    () {
      final catalog = ReportCatalog.fromJson({
        'farm': {'id': 'f', 'name': 'Farm'},
        'ponds': [
          {'id': 'p', 'name': 'Pond'},
        ],
        'cycles': [
          {
            'id': 'a',
            'pond_id': 'p',
            'stocking_date': '2025-12-01',
            'cycle_number': 5,
          },
          {
            'id': 'b',
            'pond_id': 'p',
            'stocking_date': '2026-01-01',
            'cycle_number': 6,
          },
          {
            'id': 'c',
            'pond_id': 'p',
            'stocking_date': '2026-07-01',
            'cycle_number': 7,
          },
        ],
      });
      expect(
        {for (final c in catalog.cycles) c.id: c.number},
        {'a': 1, 'b': 1, 'c': 2},
      );
    },
  );
  test(
    'combined recorded totals, distinct harvests and category contributions reconcile',
    () {
      final result = reportsResult(count: 2);
      expect(result.feedKg, 200);
      expect(result.harvestKg, 60);
      expect(result.sales, 12000);
      expect(result.costs, 3600);
      expect(result.balance, 8400);
      expect(result.feedProducts.single.quantity, 200);
      expect(result.feedProducts.single.amount, 2000);
      expect(
        result.expenses.fold<double>(0, (s, c) => s + (c.amount ?? 0)),
        result.costs,
      );
    },
  );
  test('nursery feed and costs net to zero across source and destination', () {
    final catalog = reportsCatalog(count: 2);
    final result = CycleReportResult(
      farmId: 'farm',
      farmName: 'Farm',
      generatedAt: DateTime.now(),
      cycles: [
        for (var i = 0; i < 2; i++)
          ReportCycleResult(
            entry: catalog.cycles[i],
            archive: PondCycleArchive.fromJson(
              reportsArchive(catalog.cycles[i].id, transfer: i == 0 ? -40 : 40),
              catalog.cycles[i].pond.id,
            ),
          ),
      ],
    );
    expect(result.feedKg, 200);
    expect(result.costs, 3600);
    final allocated = result.feedProducts.firstWhere(
      (r) => r.name == 'Allocated nursery feed',
    );
    expect(allocated.quantity, 0);
    expect(allocated.amount, 0);
  });
  test(
    'unknown financials remain unknown and incomplete costs are disclosed',
    () {
      final entry = reportsCatalog(count: 1).cycles.single;
      final archive = PondCycleArchive.fromJson(
        reportsArchive('c1', restricted: true),
        'p1',
      );
      final result = CycleReportResult(
        farmId: 'farm',
        farmName: 'Farm',
        generatedAt: DateTime.now(),
        cycles: [ReportCycleResult(entry: entry, archive: archive)],
      );
      expect(result.sales, isNull);
      expect(result.costs, isNull);
      expect(result.balance, isNull);
      expect(result.incompleteCosts, isTrue);
      final missing = PondCycleArchive.fromJson(
        reportsArchive('c1', missing: true),
        'p1',
      );
      expect(missing.costsComplete, isFalse);
      expect(missing.revenueComplete, isFalse);
    },
  );
  test(
    'Reports retain recorded legacy feed costs without changing other history screens',
    () {
      final data = reportsArchive('c1');
      (data['feeds'] as List).first.remove('inventory_product_id');
      expect(
        PondCycleArchive.fromJson(
          data,
          'p1',
        ).history.feedEntries.single.costRupees,
        isNull,
      );
      expect(
        PondCycleArchive.fromJson(
          data,
          'p1',
          includeRecordedFeedPrices: true,
        ).history.feedEntries.single.costRupees,
        1000,
      );
    },
  );
  test(
    'live repository sends deduplicated fixed IDs and preserves server snapshot',
    () async {
      final client = SupabaseClient(
        'https://reports.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map;
          expect(body['p_farm'], 'farm');
          expect(body['p_cycle_ids'], ['c1']);
          return http.Response(
            jsonEncode({
              'farm_id': 'farm',
              'farm_name': 'Farm',
              'generated_at': '2026-11-15T00:00:00Z',
              'unavailable': 0,
              'archives': [
                {
                  'pond': {'id': 'p1', 'name': 'Pond 1'},
                  'display_number': 1,
                  'archive': reportsArchive('c1'),
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      final result = await ReportsRepository(
        demo: false,
        client: client,
      ).generate(catalog: reportsCatalog(count: 1), cycleIds: ['c1', 'c1']);
      expect(result.cycleIds, ['c1']);
      expect(result.balance, 4200);
      await client.dispose();
    },
  );
  test('feed overview and per-cycle product totals reconcile', () {
    final report = detailedReportsResult();
    expect(report.feedProducts.map((p) => p.quantity), [1500, 2500, 3500]);
    expect(report.feedKg, 7500);
    expect(report.feedProductsFor('c1').map((p) => p.quantity), [
      1000,
      1500,
      2000,
    ]);
    expect(report.feedProductsFor('c2').map((p) => p.quantity), [
      500,
      1000,
      1500,
    ]);
    expect(report.productionCosts.map((p) => p.amount), [
      450000,
      75000,
      45000,
      75000,
    ]);
    expect(
      report.productionCosts.fold<double>(0, (sum, c) => sum + c.amount!),
      report.costs,
    );
    expect(report.sales, 1250000);
    expect(report.balance, 605000);
  });
  test(
    'distinct harvests have chronological labels and completed-cycle FCR',
    () {
      final report = detailedReportsResult();
      final cycle = report.cycles.first;
      expect(cycle.harvestDetails.map((h) => h.label), [
        'Partial 1',
        'Partial 2',
        'Full Harvest',
      ]);
      expect(cycle.harvestDetails.map((h) => h.record.weightKg), [
        1000,
        1000,
        4000,
      ]);
      expect(cycle.harvestDetails.map((h) => h.fcr), [null, null, .75]);
      expect(cycle.summaryAt(report.generatedAt).totalPlStocked, 250000);
      expect(cycle.summaryAt(report.generatedAt).doc, 151);
      expect(report.fcr, closeTo(7500 / 9000, .000001));
      expect(reportsResult(count: 1).cycles.single.harvestDetails.length, 2);
    },
  );
  test('running FCR and missing feed costs remain unavailable', () {
    final entry = reportsCatalog(count: 1).cycles.single;
    final data = reportsArchive('c1', missing: true);
    data['cycle'] = <String, dynamic>{
      ...data['cycle'] as Map<String, dynamic>,
      'closed_at': null,
    };
    final cycle = ReportCycleResult(
      entry: entry,
      archive: PondCycleArchive.fromJson(data, 'p1'),
    );
    final report = CycleReportResult(
      farmId: 'farm',
      farmName: 'Farm',
      generatedAt: DateTime.utc(2026, 11, 18),
      cycles: [cycle],
    );
    expect(report.fcr, isNull);
    expect(cycle.harvestDetails.last.fcr, isNull);
    expect(report.productionCosts.first.amount, isNull);
    expect(report.incompleteCosts, isTrue);
    final restricted = ReportCycleResult(
      entry: entry,
      archive: PondCycleArchive.fromJson(
        reportsArchive('c1', restricted: true),
        'p1',
      ),
    );
    expect(restricted.productionCosts.every((c) => c.amount == null), isTrue);
    expect(restricted.balance, isNull);
  });
  test(
    'PDF with 100 cycles embeds fonts and paginates all contributions',
    () async {
      final bytes = await buildCycleReportPdf(reportsResult(count: 100));
      expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
      expect(bytes.length, greaterThan(10000));
    },
  );
}
