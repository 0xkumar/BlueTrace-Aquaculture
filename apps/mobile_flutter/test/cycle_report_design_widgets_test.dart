import 'dart:io';

import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/domain/cycle_report.dart';
import 'package:aqualedger_mobile/features/farmer/reports/reports_screen.dart';
import 'package:aqualedger_mobile/features/farmer/reports/report_pdf.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cycle_report_details_widgets_test.dart' show scrollTo;
import 'reports_fixtures.dart';
import 'reports_widgets_test.dart'
    show pumpReports, tapKey, capture, selectReportCycle;

CycleReportResult customReport(Map<String, dynamic> data, {String? pondName}) {
  final entry = reportsCatalog(count: 1).cycles.single;
  return CycleReportResult(
    farmId: 'farm',
    farmName: 'Blue Pond Farm',
    generatedAt: DateTime.utc(2026, 11, 18, 12),
    cycles: [
      ReportCycleResult(
        entry: ReportCycle(
          pond: ReportPond(
            id: entry.pond.id,
            name: pondName ?? entry.pond.name,
          ),
          cycle: entry.cycle,
          number: entry.number,
        ),
        archive: PondCycleArchive.fromJson(data, entry.pond.id),
      ),
    ],
  );
}

CycleReportResult longNameReport() {
  final data = reportsArchive('c1');
  data['feeds'] = [
    {
      ...Map<String, dynamic>.from((data['feeds'] as List).single as Map),
      'display_name_snapshot':
          'Premium Vannamei Grower Feed Formula 38 Stage Three',
    },
  ];
  data['financials'] = {
    ...Map<String, dynamic>.from(data['financials'] as Map),
    'other_manual_expenses_rupees': 12345678901,
    'total_expenditure': 12345680501,
  };
  return customReport(
    data,
    pondName: 'North Farm Main Reservoir Production Pond 01',
  );
}

CycleReportResult runningPartialReport({double revenue = 2000}) {
  final data = reportsArchive('c1');
  data['harvests'] = [
    {
      ...Map<String, dynamic>.from((data['harvests'] as List).first as Map),
      'total_price': revenue,
    },
  ];
  data['cycle'] = {
    ...Map<String, dynamic>.from(data['cycle'] as Map),
    'closed_at': null,
    'total_harvest_kg': 10,
  };
  data['financials'] = {
    ...Map<String, dynamic>.from(data['financials'] as Map),
    'realized_harvest_revenue_rupees': revenue,
  };
  return customReport(data);
}

void main() {
  setUpAll(() async {
    final fonts = FontLoader('Noto Sans')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    await fonts.load();
  });

  testWidgets('Overview uses the exact short caption and has no Data notes', (
    tester,
  ) async {
    for (final report in [detailedReportsResult(), incompleteReportsResult()]) {
      await pumpReports(tester, CycleReportScreen(result: report));
      expect(find.text('Based on Recorded Costs'), findsOneWidget);
      expect(
        find.text('Based on recorded costs only. Some costs are missing.'),
        findsNothing,
      );
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-recorded-balance')),
        'overview',
      );
      expect(find.text('Data notes'), findsNothing);
      expect(
        find.byKey(const PageStorageKey('report-data-notes')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'Feed compares reconciled products and keeps their colors across cycles',
    (tester) async {
      await pumpReports(
        tester,
        CycleReportScreen(result: detailedReportsResult()),
      );
      await tapKey(tester, 'report-tab-feed');
      final overview = find.byKey(const ValueKey('report-feed-overview'));
      Color dotColor(Finder group) =>
          (tester
                      .widget<Container>(
                        find.descendant(
                          of: group,
                          matching: find.byKey(
                            const ValueKey('report-feed-dot-Feed X'),
                          ),
                        ),
                      )
                      .decoration!
                  as BoxDecoration)
              .color!;
      final firstColor = dotColor(overview);
      for (final row in [
        (name: 'Feed X', share: '20.0'),
        (name: 'Feed Y', share: '33.3'),
        (name: 'Feed Z', share: '46.7'),
      ]) {
        expect(
          find.descendant(
            of: overview,
            matching: find.text('${row.share}% of total'),
          ),
          findsOneWidget,
        );
      }
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-feed-c1')),
        'feed',
      );
      final first = find.byKey(const ValueKey('report-feed-c1'));
      expect(
        find.descendant(of: first, matching: find.text('1,000 kg')),
        findsOneWidget,
      );
      expect(dotColor(first), firstColor);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Empty and signed feed preserve quantities without fabricated bars',
    (tester) async {
      for (final empty in [false, true]) {
        final data = reportsArchive('c1', transfer: -50);
        if (empty) {
          data['feeds'] = <dynamic>[];
          data['cycle'] = {
            ...Map<String, dynamic>.from(data['cycle'] as Map),
            'total_feed_kg': 0,
          };
          data['financials'] = {
            ...Map<String, dynamic>.from(data['financials'] as Map),
            'total_feed_kg': 0,
            'total_feed_cost_rupees': 0,
            'feed_cost_transfer_rupees': 0,
          };
        }
        await pumpReports(
          tester,
          CycleReportScreen(result: customReport(data)),
        );
        await tapKey(tester, 'report-tab-feed');
        expect(find.byType(FractionallySizedBox), findsNothing);
        if (empty) {
          expect(find.text('No feed use recorded.'), findsWidgets);
          expect(find.text('0 kg'), findsWidgets);
        } else {
          expect(find.text('-50 kg'), findsWidgets);
          expect(find.text('50 kg'), findsWidgets);
          expect(
            find.text('Includes signed nursery feed allocations.'),
            findsWidgets,
          );
        }
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Consecutive cycle statements preserve their scroll across tabs',
    (tester) async {
      await pumpReports(
        tester,
        CycleReportScreen(result: detailedReportsResult()),
      );
      await tapKey(tester, 'report-tab-cycles');
      expect(
        find.byKey(const ValueKey('report-cycle-cost-c1')),
        findsOneWidget,
      );
      expect(find.byType(DropdownButton<String>), findsNothing);
      await selectReportCycle(tester, 'c2');
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-profit-c2')),
        'cycles',
      );
      expect(find.text('₹1,55,000'), findsOneWidget);
      final scrollable = find
          .descendant(
            of: find.byKey(const PageStorageKey('report-cycles-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      final offset = tester.state<ScrollableState>(scrollable).position.pixels;
      expect(offset, greaterThan(0));
      await tapKey(tester, 'report-tab-feed');
      await tapKey(tester, 'report-tab-cycles');
      expect(
        tester.state<ScrollableState>(scrollable).position.pixels,
        closeTo(offset, 1),
      );
      expect(find.byKey(const ValueKey('report-cycle-selector')), findsNothing);
      expect(
        find.byKey(const ValueKey('report-cycle-cost-c2')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Every cycle remains accessible in a 100-cycle report', (
    tester,
  ) async {
    final report = reportsResult(count: 100);
    final lastId = report.cycles.last.entry.id;
    expect(lastId, isNot(report.cycles.first.entry.id));
    await pumpReports(tester, CycleReportScreen(result: report));
    await tapKey(tester, 'report-tab-cycles');
    await selectReportCycle(tester, lastId);
    await scrollTo(
      tester,
      find.byKey(ValueKey('report-profit-$lastId')),
      'cycles',
    );
    expect(
      tester.widget<Text>(find.byKey(ValueKey('report-profit-$lastId'))).data,
      '₹4,200',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Empty harvests and restricted cycle finances stay explicit', (
    tester,
  ) async {
    for (final restricted in [false, true]) {
      final data = reportsArchive('c1', restricted: restricted);
      if (!restricted) {
        data['harvests'] = <dynamic>[];
        data['cycle'] = {
          ...Map<String, dynamic>.from(data['cycle'] as Map),
          'total_harvest_kg': 0,
          'closed_at': null,
        };
        data['financials'] = {
          ...Map<String, dynamic>.from(data['financials'] as Map),
          'realized_harvest_revenue_rupees': 0,
        };
      }
      await pumpReports(tester, CycleReportScreen(result: customReport(data)));
      await tapKey(tester, 'report-tab-cycles');
      if (!restricted) {
        expect(find.text('No harvests recorded yet.'), findsNothing);
        expect(find.text('No harvest revenue recorded yet.'), findsNothing);
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey('report-cycle-harvest-c1')),
              )
              .data,
          '-',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey('report-cycle-revenue-c1')),
              )
              .data,
          '-',
        );
      }
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-profit-c1')),
        'cycles',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('report-profit-c1')))
            .data,
        restricted ? 'Pending' : '-',
      );
      expect(find.text('Profit'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'An ongoing cycle with one partial retains its sale and shows only a dash for the result',
    (tester) async {
      for (final revenue in [2000.0, 1000.0]) {
        final report = runningPartialReport(revenue: revenue);
        expect(report.cycles.single.balance, revenue - 1800);
        await pumpReports(tester, CycleReportScreen(result: report));
        await tapKey(tester, 'report-tab-cycles');
        expect(find.text('Partial 1'), findsOneWidget);
        expect(find.text('Full Harvest'), findsNothing);
        expect(find.text('10 kg'), findsWidgets);
        expect(find.text('100 count/kg'), findsOneWidget);
        expect(find.text('01 Apr 2026'), findsOneWidget);
        await scrollTo(
          tester,
          find.byKey(const ValueKey('report-profit-c1')),
          'cycles',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey('report-cycle-revenue-c1')),
              )
              .data,
          revenue == 2000 ? '₹2,000' : '₹1,000',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('report-profit-c1')))
              .data,
          '-',
        );
        expect(find.text('Recorded balance'), findsNothing);
        expect(find.text('Profit'), findsNothing);
        expect(find.text('Loss'), findsNothing);
        expect(find.text('Financial records incomplete'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'No harvest records show dashes even for closed or stale financial snapshots',
    (tester) async {
      for (final running in [false, true]) {
        final data = reportsArchive('c1');
        data['harvests'] = <dynamic>[];
        data['cycle'] = {
          ...Map<String, dynamic>.from(data['cycle'] as Map),
          if (running) 'closed_at': null,
        };
        await pumpReports(
          tester,
          CycleReportScreen(result: customReport(data)),
        );
        await tapKey(tester, 'report-tab-cycles');
        await scrollTo(
          tester,
          find.byKey(const ValueKey('report-profit-c1')),
          'cycles',
        );
        for (final key in [
          'report-cycle-harvest-c1',
          'report-cycle-revenue-c1',
          'report-profit-c1',
        ]) {
          expect(tester.widget<Text>(find.byKey(ValueKey(key))).data, '-');
        }
        expect(find.text('No harvests recorded yet.'), findsNothing);
        expect(find.text('No harvest revenue recorded yet.'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Long names and large values reflow through the full cycle statement',
    (tester) async {
      for (final config in [
        (size: const Size(390, 844), scale: 1.0),
        (size: const Size(320, 568), scale: 2.0),
        (size: const Size(800, 1100), scale: 1.0),
        (size: const Size(844, 390), scale: 1.0),
      ]) {
        await pumpReports(
          tester,
          CycleReportScreen(result: longNameReport()),
          size: config.size,
          scale: config.scale,
        );
        await tapKey(tester, 'report-tab-feed');
        expect(find.textContaining('Premium Vannamei'), findsWidgets);
        expect(tester.takeException(), isNull);
        await tapKey(tester, 'report-tab-cycles');
        await scrollTo(
          tester,
          find.byKey(const ValueKey('report-profit-c1')),
          'cycles',
        );
        expect(find.text('Loss'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('Capture the redesigned interactions and edge states', (
    tester,
  ) async {
    if (Platform.environment['CAPTURE_REPORTS'] != '1') return;
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    final key = GlobalKey();
    for (final config in [
      (name: 'phone', size: const Size(390, 844), scale: 1.0),
      (name: 'large-text', size: const Size(320, 568), scale: 2.0),
      (name: 'tablet', size: const Size(800, 1100), scale: 1.0),
      (name: 'landscape', size: const Size(844, 390), scale: 1.0),
    ]) {
      await pumpReports(
        tester,
        CycleReportScreen(result: detailedReportsResult()),
        size: config.size,
        scale: config.scale,
        capture: key,
      );
      await tapKey(tester, 'report-tab-feed');
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-feed-c1')),
        'feed',
      );
      await capture(tester, key, 'feed-breakdown-${config.name}');
      await tapKey(tester, 'report-tab-cycles');
      await capture(tester, key, 'balance-sheet-${config.name}');
      await scrollTo(tester, find.text('Harvests & revenue'), 'cycles');
      await capture(tester, key, 'balance-sheet-harvests-${config.name}');
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-cycle-result-c1')),
        'cycles',
      );
      await capture(tester, key, 'balance-sheet-result-${config.name}');
    }
    await pumpReports(
      tester,
      CycleReportScreen(result: incompleteReportsResult(onlyMissing: true)),
      capture: key,
    );
    await tapKey(tester, 'report-tab-cycles');
    await scrollTo(
      tester,
      find.byKey(const ValueKey('report-cycle-result-c1')),
      'cycles',
    );
    await capture(tester, key, 'cycles-pending-phone');
    await pumpReports(
      tester,
      CycleReportScreen(result: longNameReport()),
      size: const Size(320, 568),
      scale: 2,
      capture: key,
    );
    await tapKey(tester, 'report-tab-feed');
    final longFeedOverview = find.byKey(const ValueKey('report-feed-overview'));
    await scrollTo(
      tester,
      find.descendant(
        of: longFeedOverview,
        matching: find.textContaining('Premium Vannamei'),
      ),
      'feed',
    );
    await capture(tester, key, 'feed-long-large-text');
    // The full row is taller than the viewport at 2x. Keep a second frame
    // showing the quantity/share rather than reducing the user's text size.
    await scrollTo(
      tester,
      find
          .descendant(of: longFeedOverview, matching: find.text('100 kg'))
          .first,
      'feed',
    );
    await capture(tester, key, 'feed-long-quantity-large-text');
    await tapKey(tester, 'report-tab-cycles');
    await capture(tester, key, 'cycles-long-large-text');
    await scrollTo(
      tester,
      find.byKey(const ValueKey('report-cycle-result-c1')),
      'cycles',
    );
    await capture(tester, key, 'cycles-long-result-large-text');
    await pumpReports(
      tester,
      CycleReportScreen(result: detailedReportsResult()),
      capture: key,
    );
    await tapKey(tester, 'report-tab-cycles');
    await selectReportCycle(tester, 'c2');
    await capture(tester, key, 'balance-sheet-second-phone');
    for (final state in ['empty', 'signed', 'restricted']) {
      final data = reportsArchive(
        'c1',
        transfer: state == 'signed' ? -50 : 0,
        restricted: state == 'restricted',
      );
      if (state == 'empty') {
        data['feeds'] = <dynamic>[];
        data['harvests'] = <dynamic>[];
        data['cycle'] = {
          ...Map<String, dynamic>.from(data['cycle'] as Map),
          'total_feed_kg': 0,
          'total_harvest_kg': 0,
          'closed_at': null,
        };
        data['financials'] = {
          ...Map<String, dynamic>.from(data['financials'] as Map),
          'total_feed_kg': 0,
          'total_feed_cost_rupees': 0,
          'realized_harvest_revenue_rupees': 0,
          'total_expenditure': 800,
        };
      }
      await pumpReports(
        tester,
        CycleReportScreen(result: customReport(data)),
        capture: key,
      );
      if (state != 'restricted') {
        await tapKey(tester, 'report-tab-feed');
        await capture(tester, key, 'feed-$state-phone');
      }
      if (state != 'signed') {
        await tapKey(tester, 'report-tab-cycles');
        await scrollTo(
          tester,
          state == 'empty'
              ? find.text('Harvests & revenue')
              : find.byKey(const ValueKey('report-cycle-result-c1')),
          'cycles',
        );
        await capture(tester, key, 'cycles-$state-phone');
      }
    }
  });

  testWidgets('Capture approved Balance Sheet availability and native selector', (
    tester,
  ) async {
    if (Platform.environment['CAPTURE_REPORTS'] != '1') return;
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    final key = GlobalKey();
    for (final config in [
      (name: 'phone', size: const Size(390, 844), scale: 1.0),
      (name: 'large-text', size: const Size(320, 568), scale: 2.0),
    ]) {
      final partial = runningPartialReport();
      await pumpReports(
        tester,
        CycleReportScreen(result: partial),
        size: config.size,
        scale: config.scale,
        capture: key,
      );
      await tapKey(tester, 'report-tab-cycles');
      await scrollTo(tester, find.text('Partial 1'), 'cycles');
      await capture(
        tester,
        key,
        'balance-sheet-running-partial-${config.name}',
      );
      await scrollTo(tester, find.text('Harvest Revenue'), 'cycles');
      await capture(tester, key, 'balance-sheet-running-sale-${config.name}');
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-cycle-result-c1')),
        'cycles',
      );
      await capture(tester, key, 'balance-sheet-running-result-${config.name}');

      final data = reportsArchive('c1');
      data['harvests'] = <dynamic>[];
      data['cycle'] = {
        ...Map<String, dynamic>.from(data['cycle'] as Map),
        'closed_at': null,
        'total_harvest_kg': 0,
      };
      data['financials'] = {
        ...Map<String, dynamic>.from(data['financials'] as Map),
        'realized_harvest_revenue_rupees': 0,
      };
      final empty = customReport(data);
      await pumpReports(
        tester,
        CycleReportScreen(result: empty),
        size: config.size,
        scale: config.scale,
        capture: key,
      );
      await tapKey(tester, 'report-tab-cycles');
      await scrollTo(tester, find.text('Harvests & revenue'), 'cycles');
      await capture(tester, key, 'balance-sheet-empty-harvests-${config.name}');
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-cycle-result-c1')),
        'cycles',
      );
      await capture(tester, key, 'balance-sheet-empty-result-${config.name}');
      if (config.name == 'phone') {
        for (final sample in [
          (name: 'running-partial', report: partial),
          (name: 'empty', report: empty),
        ]) {
          final bytes = await buildCycleReportPdf(sample.report);
          await tester.runAsync(
            () async => File(
              '../../docs/reports/screenshots/balance-sheet-${sample.name}.pdf',
            ).writeAsBytes(bytes),
          );
        }
      }
      expect(tester.takeException(), isNull);
    }
    await pumpReports(
      tester,
      CycleReportScreen(result: detailedReportsResult()),
      capture: key,
    );
    await tapKey(tester, 'report-tab-cycles');
    await selectReportCycle(tester, 'c2');
    await capture(tester, key, 'balance-sheet-next-cycle-phone');
    expect(tester.takeException(), isNull);
  });
}
