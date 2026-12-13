import 'dart:io';

import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/domain/cycle_report.dart';
import 'package:aqualedger_mobile/features/farmer/reports/report_studio_style.dart';
import 'package:aqualedger_mobile/features/farmer/reports/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cycle_report_design_widgets_test.dart'
    show runningPartialReport, longNameReport;
import 'cycle_report_details_widgets_test.dart' show scrollTo;
import 'reports_fixtures.dart';
import 'reports_widgets_test.dart'
    show pumpReports, tapKey, capture, selectReportCycle;

/// Illustrative records matching the approved Studio Teal design preview.
CycleReportResult studioReport() {
  final catalog = ReportCatalog.fromJson({
    'farm': {'id': 'farm', 'name': 'Blue Pond Farm'},
    'ponds': [
      {'id': 'p1', 'name': 'Pond 01'},
      {'id': 'p2', 'name': 'Pond 02'},
    ],
    'cycles': [
      {
        'id': 'p1-c1',
        'pond_id': 'p1',
        'cycle_number': 1,
        'stocking_date': '2026-01-12',
        'closed_at': '2026-05-15T00:00:00Z',
      },
      {
        'id': 'p2-c2',
        'pond_id': 'p2',
        'cycle_number': 2,
        'stocking_date': '2026-05-01',
        'closed_at': '2026-09-01T00:00:00Z',
      },
      {
        'id': 'p1-c2',
        'pond_id': 'p1',
        'cycle_number': 2,
        'stocking_date': '2026-06-15',
        'closed_at': '2026-10-14T00:00:00Z',
      },
    ],
  });
  final fixtures = {
    'p1-c2': (
      feed: [1400, 900, 220],
      costs: [400000, 80000, 35000, 25000],
      pl: 160000,
      harvests: [
        ('2026-10-01', 600, 50, 210000),
        ('2026-10-14', 1200, 35, 510000),
      ],
    ),
    'p1-c1': (
      feed: [1000, 700, 100],
      costs: [280000, 60000, 30000, 20000],
      pl: 120000,
      harvests: [('2026-05-15', 1400, 45, 480000)],
    ),
    'p2-c2': (
      feed: [1200, 800, 160],
      costs: [360000, 70000, 30000, 20000],
      pl: 140000,
      harvests: [('2026-09-01', 1600, 40, 620000)],
    ),
  };
  return CycleReportResult(
    farmId: 'farm',
    farmName: 'Blue Pond Farm',
    generatedAt: DateTime.utc(2026, 11, 20),
    cycles: [
      for (final entry in catalog.cycles)
        (() {
          final f = fixtures[entry.id]!;
          final totalFeed = f.feed.fold<int>(0, (a, b) => a + b);
          return ReportCycleResult(
            entry: entry,
            archive: PondCycleArchive.fromJson({
              'cycle': {
                'id': entry.id,
                'stocking_date': entry.cycle.stockingDate.toIso8601String(),
                'closed_at': entry.id == 'p1-c2'
                    ? '2026-10-14T00:00:00Z'
                    : entry.id == 'p1-c1'
                    ? '2026-05-15T00:00:00Z'
                    : '2026-09-01T00:00:00Z',
                'total_feed_kg': totalFeed,
                'total_harvest_kg': f.harvests.fold<int>(0, (a, b) => a + b.$2),
                'total_seed': f.pl,
              },
              'feeds': [
                for (var i = 0; i < 3; i++)
                  {
                    'inventory_product_id': 'feed-$i',
                    'feed_date': '2026-07-01',
                    'session_number': 1,
                    'quantity_kg': f.feed[i],
                    'display_name_snapshot': [
                      'Grower No. 3',
                      'Finisher No. 4',
                      'Starter No. 1',
                    ][i],
                    'cost_snapshot': f.costs[0] * f.feed[i] / totalFeed,
                  },
              ],
              'harvests': [
                for (var i = 0; i < f.harvests.length; i++)
                  {
                    'harvest_date': f.harvests[i].$1,
                    'weight_kg': f.harvests[i].$2,
                    'count_per_kg': f.harvests[i].$3,
                    'total_price': f.harvests[i].$4,
                    'is_partial': i < f.harvests.length - 1,
                  },
              ],
              'financials': {
                'total_feed_kg': totalFeed,
                'total_feed_cost_rupees': f.costs[0],
                'seed_and_transport_rupees': f.costs[1],
                'application_expenses_rupees': f.costs[2],
                'other_manual_expenses_rupees': f.costs[3],
                'total_expenditure': f.costs.fold<int>(0, (a, b) => a + b),
                'realized_harvest_revenue_rupees': f.harvests.fold<int>(
                  0,
                  (a, b) => a + b.$4,
                ),
                'costs_complete': true,
                'has_unpriced_harvests': false,
              },
            }, entry.pond.id),
          );
        })(),
    ],
  );
}

Finder group(String id) => find.byKey(ValueKey('report-feed-$id'));
Finder productIn(String id) =>
    find.descendant(of: group(id), matching: find.text('Grower No. 3'));

void main() {
  setUpAll(() async {
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  test('Both breakdowns order newest cycles within each pond', () {
    final report = studioReport();
    expect(reportStudioCycles(report).map((c) => c.entry.id), [
      'p1-c2',
      'p1-c1',
      'p2-c2',
    ]);
    expect(report.feedKg, 6480);
    expect(report.balance, 410000);
  });

  testWidgets('Approved summary boxes have no decorative icons', (
    tester,
  ) async {
    await pumpReports(tester, CycleReportScreen(result: studioReport()));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('report-statement-result')),
        matching: find.byType(Icon),
      ),
      findsNothing,
    );
    expect(find.text('₹4,10,000'), findsOneWidget);
    await tapKey(tester, 'report-tab-feed');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('report-studio-feed-summary')),
        matching: find.byType(Icon),
      ),
      findsNothing,
    );
    expect(find.text('6,480 kg', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Every feed group starts open and manual folds persist independently',
    (tester) async {
      await pumpReports(tester, CycleReportScreen(result: studioReport()));
      await tapKey(tester, 'report-tab-feed');
      for (final id in ['p1-c2', 'p1-c1', 'p2-c2']) {
        await scrollTo(tester, group(id), 'feed');
        expect(productIn(id), findsOneWidget);
      }
      await scrollTo(tester, group('p1-c2'), 'feed');
      await tapKey(tester, 'report-feed-toggle-p1-c2');
      expect(productIn('p1-c2'), findsNothing);
      await scrollTo(tester, group('p1-c1'), 'feed');
      expect(productIn('p1-c1'), findsOneWidget);
      await tapKey(tester, 'report-tab-cycles');
      await tapKey(tester, 'report-tab-feed');
      await scrollTo(tester, group('p1-c2'), 'feed');
      expect(productIn('p1-c2'), findsNothing);
      await tapKey(tester, 'report-feed-toggle-p1-c2');
      expect(productIn('p1-c2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'All pond cycles appear as separate consecutive statements without a selector',
    (tester) async {
      await pumpReports(tester, CycleReportScreen(result: studioReport()));
      await tapKey(tester, 'report-tab-cycles');
      expect(find.byType(DropdownButton<String>), findsNothing);
      expect(find.text('Cycle reports'), findsOneWidget);
      for (final id in ['p1-c2', 'p1-c1', 'p2-c2']) {
        await selectReportCycle(tester, id);
        expect(find.byKey(ValueKey('report-details-$id')), findsOneWidget);
      }
      expect(
        find.byKey(const ValueKey('report-cycle-pond-p2')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Capture Studio Teal native layouts and critical states', (
    tester,
  ) async {
    if (Platform.environment['CAPTURE_REPORTS'] != '1') return;
    final key = GlobalKey();
    for (final config in [
      (name: 'phone', size: const Size(390, 844), scale: 1.0),
      (name: 'tablet', size: const Size(800, 1100), scale: 1.0),
      (name: 'landscape', size: const Size(844, 390), scale: 1.0),
      (name: 'large-text', size: const Size(320, 568), scale: 2.0),
    ]) {
      await pumpReports(
        tester,
        CycleReportScreen(result: studioReport()),
        size: config.size,
        scale: config.scale,
        capture: key,
        canPop: true,
      );
      await capture(tester, key, 'overview-${config.name}');
      await tapKey(tester, 'report-tab-feed');
      await capture(tester, key, 'feed-${config.name}');
      await scrollTo(tester, group('p1-c2'), 'feed');
      await capture(tester, key, 'feed-open-${config.name}');
      await tapKey(tester, 'report-feed-toggle-p1-c2');
      await capture(tester, key, 'feed-folded-${config.name}');
      await tapKey(tester, 'report-tab-cycles');
      await capture(tester, key, 'cycles-${config.name}');
      if (config.name == 'phone') {
        await scrollTo(
          tester,
          find.byKey(const ValueKey('report-cycle-result-p1-c2')),
          'cycles',
        );
        await capture(tester, key, 'cycles-boundary-phone');
        await selectReportCycle(tester, 'p2-c2');
        await capture(tester, key, 'cycles-next-pond-phone');
      }
      expect(tester.takeException(), isNull);
    }
    for (final state in [
      (name: 'pending', report: incompleteReportsResult(onlyMissing: true)),
      (name: 'running', report: runningPartialReport()),
      (name: 'loss', report: statementReportsResult(loss: true)),
      (name: 'long', report: longNameReport()),
    ]) {
      await pumpReports(
        tester,
        CycleReportScreen(result: state.report),
        capture: key,
        canPop: true,
        size: state.name == 'long'
            ? const Size(320, 568)
            : const Size(390, 844),
        scale: state.name == 'long' ? 2 : 1,
      );
      await capture(tester, key, 'overview-${state.name}');
      await tapKey(tester, 'report-tab-cycles');
      final id = reportStudioCycles(state.report).first.entry.id;
      await scrollTo(
        tester,
        find.byKey(ValueKey('report-cycle-result-$id')),
        'cycles',
      );
      await capture(tester, key, 'cycle-result-${state.name}');
      expect(tester.takeException(), isNull);
    }
  });
}
