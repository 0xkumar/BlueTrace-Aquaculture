import 'dart:io';

import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/domain/cycle_report.dart';
import 'package:aqualedger_mobile/features/farmer/reports/report_pdf.dart';
import 'package:aqualedger_mobile/features/farmer/reports/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'reports_fixtures.dart';
import 'reports_widgets_test.dart'
    show pumpReports, tapKey, capture, selectReportCycle;

Future<void> scrollTo(WidgetTester tester, Finder target, String tab) async {
  if (target.evaluate().isEmpty) {
    final view = find
        .descendant(
          of: find.byKey(PageStorageKey('report-$tab-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    tester.state<ScrollableState>(view).position.jumpTo(0);
    await tester.pumpAndSettle();
  }
  await tester.scrollUntilVisible(
    target,
    250,
    scrollable: find
        .descendant(
          of: find.byKey(PageStorageKey('report-$tab-scroll')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    final font = FontLoader('Noto Sans')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    await font.load();
  });

  testWidgets(
    'Overview shows requested costs, revenue and profit without expense links',
    (tester) async {
      await pumpReports(
        tester,
        CycleReportScreen(result: detailedReportsResult()),
      );
      expect(find.text('Cost distribution'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('report-cost-distribution')),
        findsOneWidget,
      );
      expect(find.text('Known costs'), findsNothing);
      expect(find.text('View expense details'), findsNothing);
      expect(find.text('View expenses details'), findsNothing);
      expect(find.text('Production details'), findsOneWidget);
      final statement = find.byKey(const ValueKey('report-single-statement'));
      expect(statement, findsOneWidget);
      for (final label in [
        'Total Feed',
        'PL & Transport',
        'Treatment & Medicine',
        'Other Expenses',
      ]) {
        expect(
          find.descendant(of: statement, matching: find.text(label)),
          findsOneWidget,
        );
      }
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-total-cost')),
        'overview',
      );
      expect(find.text('₹6,45,000'), findsWidgets);
      final overviewScroll = find
          .descendant(
            of: find.byKey(const PageStorageKey('report-overview-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      tester.state<ScrollableState>(overviewScroll).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('0.83'), findsOneWidget);
      expect(find.text('₹12,50,000'), findsOneWidget);
      expect(find.text('₹6,05,000'), findsOneWidget);
      expect(find.text('Profit'), findsOneWidget);
      expect(find.text('1.'), findsNothing);
      final summary = tester.getRect(
        find.byKey(const ValueKey('report-statement-result')),
      );
      final details = tester.getRect(statement);
      expect(summary.left, details.left);
      expect(summary.right, details.right);
      expect(summary.bottom, lessThan(details.top));
      expect(find.byIcon(Icons.trending_up), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Feed tab shows combined quantities and each included cycle', (
    tester,
  ) async {
    await pumpReports(
      tester,
      CycleReportScreen(result: detailedReportsResult()),
    );
    await tapKey(tester, 'report-tab-feed');
    expect(find.text('Feed products'), findsOneWidget);
    expect(find.text('7,500 kg', findRichText: true), findsOneWidget);
    expect(find.text('3,500 kg'), findsOneWidget);
    await scrollTo(
      tester,
      find.byKey(const ValueKey('report-feed-c1')),
      'feed',
    );
    final first = find.byKey(const ValueKey('report-feed-c1'));
    expect(
      find.descendant(of: first, matching: find.text('4,500 kg')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: first, matching: find.text('2,000 kg')),
      findsOneWidget,
    );
    await scrollTo(
      tester,
      find.byKey(const ValueKey('report-feed-c2')),
      'feed',
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('report-feed-c2')),
        matching: find.text('3,000 kg'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Cycles tab includes partial and full harvest details and revenues for every cycle',
    (tester) async {
      await pumpReports(
        tester,
        CycleReportScreen(result: detailedReportsResult()),
      );
      await tapKey(tester, 'report-tab-cycles');
      expect(find.text('PL Stocked'), findsOneWidget);
      expect(find.text('2,50,000'), findsOneWidget);
      expect(find.text('151 days'), findsOneWidget);
      expect(find.text('01 Apr 2026'), findsOneWidget);
      expect(find.text('01 May 2026'), findsOneWidget);
      expect(find.text('01 Jun 2026'), findsOneWidget);
      expect(find.text('100 count/kg'), findsOneWidget);
      expect(find.text('60 count/kg'), findsOneWidget);
      expect(find.text('FCR 0.75'), findsOneWidget);
      expect(find.text('6,000 kg'), findsOneWidget);
      expect(find.text('₹1,50,000'), findsOneWidget);
      expect(find.text('₹2,00,000'), findsOneWidget);
      expect(find.text('₹5,00,000'), findsOneWidget);
      expect(find.text('₹8,50,000'), findsOneWidget);
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-profit-c1')),
        'cycles',
      );
      expect(find.text('₹4,50,000'), findsOneWidget);
      await selectReportCycle(tester, 'c2');
      expect(find.byKey(const ValueKey('report-details-c2')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'missing financials stay unavailable and losses show their amount',
    (tester) async {
      final entry = reportsCatalog(count: 1).cycles.single;
      CycleReportResult result(Map<String, dynamic> data) => CycleReportResult(
        farmId: 'farm',
        farmName: 'Farm',
        generatedAt: DateTime.utc(2026, 11, 18),
        cycles: [
          ReportCycleResult(
            entry: entry,
            archive: PondCycleArchive.fromJson(data, 'p1'),
          ),
        ],
      );
      await pumpReports(
        tester,
        CycleReportScreen(
          result: result(reportsArchive('c1', restricted: true)),
        ),
      );
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-recorded-balance')),
        'overview',
      );
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('Profit'), findsNothing);
      final loss = reportsArchive('c1');
      (loss['financials'] as Map)['total_expenditure'] = 7000;
      (loss['financials'] as Map)['other_manual_expenses_rupees'] = 5400;
      await pumpReports(tester, CycleReportScreen(result: result(loss)));
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-recorded-balance')),
        'overview',
      );
      expect(find.text('Loss'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('report-recorded-balance')))
            .data,
        '₹1,000',
      );
      loss['cycle'] = {
        ...Map<String, dynamic>.from(loss['cycle'] as Map),
        'closed_at': null,
      };
      await pumpReports(tester, CycleReportScreen(result: result(loss)));
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-recorded-balance')),
        'overview',
      );
      expect(find.text('Recorded balance'), findsOneWidget);
      expect(find.text('-₹1,000'), findsOneWidget);
      expect(find.text('Loss'), findsNothing);
      final missingRevenue = reportsArchive('c1');
      (missingRevenue['financials'] as Map)['has_unpriced_harvests'] = true;
      await pumpReports(
        tester,
        CycleReportScreen(result: result(missingRevenue)),
      );
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-recorded-balance')),
        'overview',
      );
      expect(find.text('Recorded Harvest Revenue'), findsOneWidget);
      expect(find.text('Records incomplete'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'incomplete costs retain the recorded-cost bar and preserve unknown semantics',
    (tester) async {
      final semantics = tester.ensureSemantics();
      for (final scenario in [
        (name: 'missing', report: incompleteReportsResult(onlyMissing: true)),
        (name: 'mixed', report: incompleteReportsResult()),
        (name: 'restricted', report: incompleteReportsResult(restricted: true)),
      ]) {
        for (final config in [
          (name: 'phone', size: const Size(390, 844), scale: 1.0),
          (name: 'large-text', size: const Size(320, 568), scale: 2.0),
          (name: 'tablet', size: const Size(800, 1100), scale: 1.0),
          (name: 'landscape', size: const Size(844, 390), scale: 1.0),
        ]) {
          await pumpReports(
            tester,
            CycleReportScreen(result: scenario.report),
            size: config.size,
            scale: config.scale,
          );
          await scrollTo(tester, find.text('Cost distribution'), 'overview');
          final chart = find.byKey(const ValueKey('report-cost-distribution'));
          expect(chart, findsOneWidget);
          expect(tester.getSize(chart).height, 7);
          expect(
            find.byKey(const ValueKey('report-recorded-costs-note')),
            findsOneWidget,
          );
          expect(
            find.textContaining('Cost distribution is unavailable'),
            findsNothing,
          );
          final announcement = tester
              .widget<Semantics>(chart)
              .properties
              .label!;
          expect(
            announcement,
            contains('Some costs are missing and are not included'),
          );
          expect(announcement, contains('percent of recorded costs'));
          final positiveCosts = scenario.report.productionCosts
              .where((cost) => (cost.amount ?? 0) > 0)
              .toList();
          final segments = find.descendant(
            of: chart,
            matching: find.byType(ColoredBox),
          );
          expect(segments, findsNWidgets(positiveCosts.length));
          final widths = segments
              .evaluate()
              .map(
                (element) =>
                    tester.getSize(find.byWidget(element.widget)).width,
              )
              .toList();
          final paintedWidth = widths.fold<double>(
            0,
            (sum, width) => sum + width,
          );
          final recordedTotal = positiveCosts.fold<double>(
            0,
            (sum, cost) => sum + cost.amount!,
          );
          for (var i = 0; i < widths.length; i++) {
            expect(
              widths[i] / paintedWidth,
              closeTo(positiveCosts[i].amount! / recordedTotal, .001),
            );
          }
          expect(find.text('Known costs'), findsNothing);
          if (scenario.name == 'missing') {
            expect(find.text('Not recorded'), findsWidgets);
            expect(announcement, contains('Feed not recorded'));
            expect(announcement, isNot(contains('Feed 0.0 percent')));
          } else {
            expect(
              announcement,
              contains(
                'Feed ${scenario.name == 'restricted' ? '55.6' : '38.5'} percent of recorded costs',
              ),
            );
          }
          await scrollTo(
            tester,
            find.byKey(const ValueKey('report-recorded-balance')),
            'overview',
          );
          expect(find.text('Recorded Production Cost'), findsWidgets);
          expect(find.text('Pending'), findsOneWidget);
          expect(find.text('Profit'), findsNothing);
          expect(find.text('Loss'), findsNothing);
          expect(tester.takeException(), isNull);
        }
      }
      semantics.dispose();
    },
  );

  testWidgets('unknown, zero and signed costs never invent cost shares', (
    tester,
  ) async {
    final entry = reportsCatalog(count: 1).cycles.single;
    CycleReportResult result(Map<String, dynamic> data) => CycleReportResult(
      farmId: 'farm',
      farmName: 'Blue Pond Farm',
      generatedAt: DateTime.utc(2026, 11, 18),
      cycles: [
        ReportCycleResult(
          entry: entry,
          archive: PondCycleArchive.fromJson(data, 'p1'),
        ),
      ],
    );
    for (final scenario in ['unknown', 'zero', 'signed']) {
      final data = reportsArchive('c1', restricted: scenario == 'unknown');
      if (scenario != 'unknown') {
        data['financials'] = {
          ...Map<String, dynamic>.from(data['financials'] as Map),
          'total_feed_cost_rupees': scenario == 'signed' ? -1000 : 0,
          'seed_and_transport_rupees': scenario == 'signed' ? 2000 : 0,
          'application_expenses_rupees': 0,
          'other_manual_expenses_rupees': 0,
          'total_expenditure': scenario == 'signed' ? 1000 : 0,
        };
      }
      await pumpReports(tester, CycleReportScreen(result: result(data)));
      await scrollTo(tester, find.text('Cost distribution'), 'overview');
      expect(
        find.byKey(const ValueKey('report-cost-distribution')),
        findsNothing,
      );
      expect(find.textContaining('%'), findsNothing);
      expect(
        find.text(
          scenario == 'unknown'
              ? 'Cost breakdown unavailable.'
              : scenario == 'zero'
              ? 'No production costs recorded yet.'
              : 'Includes transferred costs. Signed amounts are shown below.',
        ),
        findsOneWidget,
      );
      if (scenario == 'unknown') {
        expect(find.text('Not recorded'), findsWidgets);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'approved statement keeps the cost proportions and paired revenue measures',
    (tester) async {
      await pumpReports(
        tester,
        CycleReportScreen(result: statementReportsResult()),
      );
      final chart = find.byKey(const ValueKey('report-cost-distribution'));
      expect(tester.getSize(chart).height, 7);
      final segments = find.descendant(
        of: chart,
        matching: find.byType(ColoredBox),
      );
      expect(segments, findsNWidgets(4));
      for (final segment in segments.evaluate()) {
        expect(tester.getSize(find.byWidget(segment.widget)).height, 7);
      }
      final widths = segments
          .evaluate()
          .map((element) => tester.getSize(find.byWidget(element.widget)).width)
          .toList();
      final paintedWidth = widths.fold<double>(0, (sum, width) => sum + width);
      for (var i = 0; i < widths.length; i++) {
        expect(
          widths[i] / paintedWidth,
          closeTo([.54, .18, .08, .20][i], .001),
        );
      }
      final proportions = tester.widget<Semantics>(chart).properties.label!;
      for (final percentage in ['54.0', '18.0', '8.0', '20.0']) {
        expect(proportions, contains('$percentage percent'));
      }
      final biomass = tester.getTopLeft(find.text('Harvested'));
      final fcr = tester.getTopLeft(find.text('FCR'));
      expect(biomass.dy, fcr.dy);
      expect(biomass.dx, lessThan(fcr.dx));
      expect(find.text('1.50', findRichText: true), findsOneWidget);
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-recorded-balance')),
        'overview',
      );
      expect(find.text('₹13,60,000'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final config in [
    (name: 'phone', size: const Size(390, 844), scale: 1.0),
    (name: 'large-text', size: const Size(320, 568), scale: 2.0),
    (name: 'tablet', size: const Size(800, 1100), scale: 1.0),
    (name: 'landscape', size: const Size(844, 390), scale: 1.0),
  ]) {
    testWidgets('report tabs fit ${config.name} and preserve navigation', (
      tester,
    ) async {
      await pumpReports(
        tester,
        CycleReportScreen(result: detailedReportsResult()),
        size: config.size,
        scale: config.scale,
      );
      expect(find.text('Download PDF'), findsOneWidget);
      expect(tester.takeException(), isNull);
      for (final tab in ['feed', 'cycles', 'overview']) {
        await tapKey(tester, 'report-tab-$tab');
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('capture report tabs at shipping sizes', (tester) async {
    if (Platform.environment['CAPTURE_REPORTS'] != '1') return;
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    final samplePdf = await buildCycleReportPdf(detailedReportsResult());
    await tester.runAsync(() async {
      final file = File(
        '../../docs/reports/screenshots/cycle-report-sample.pdf',
      );
      await file.writeAsBytes(samplePdf);
    });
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
      await capture(tester, key, 'cycle-overview-${config.name}');
      await scrollTo(tester, find.text('Production details'), 'overview');
      await capture(tester, key, 'cycle-statement-revenue-${config.name}');
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-result-heading')),
        'overview',
      );
      await capture(
        tester,
        key,
        'cycle-statement-result-heading-${config.name}',
      );
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-recorded-balance')),
        'overview',
      );
      await capture(tester, key, 'cycle-overview-results-${config.name}');
      await tapKey(tester, 'report-tab-feed');
      await capture(tester, key, 'cycle-feed-${config.name}');
      await tapKey(tester, 'report-tab-cycles');
      await capture(tester, key, 'cycle-details-${config.name}');
      if (config.name == 'phone') {
        await scrollTo(
          tester,
          find.descendant(
            of: find.byKey(const ValueKey('report-details-c1')),
            matching: find.text('Harvests & revenue'),
          ),
          'cycles',
        );
        await capture(tester, key, 'cycle-details-harvests-phone');
        await scrollTo(
          tester,
          find.descendant(
            of: find.byKey(const ValueKey('report-details-c1')),
            matching: find.byKey(const ValueKey('report-cycle-revenue-c1')),
          ),
          'cycles',
        );
        await capture(tester, key, 'cycle-details-revenue-phone');
      }
      expect(tester.takeException(), isNull);
    }
    for (final scenario in [
      (name: 'missing', report: incompleteReportsResult(onlyMissing: true)),
      (name: 'mixed', report: incompleteReportsResult()),
      (name: 'restricted', report: incompleteReportsResult(restricted: true)),
    ]) {
      for (final config in [
        (name: 'phone', size: const Size(390, 844), scale: 1.0),
        (name: 'large-text', size: const Size(320, 568), scale: 2.0),
        (name: 'tablet', size: const Size(800, 1100), scale: 1.0),
        (name: 'landscape', size: const Size(844, 390), scale: 1.0),
      ]) {
        await pumpReports(
          tester,
          CycleReportScreen(result: scenario.report),
          size: config.size,
          scale: config.scale,
          capture: key,
        );
        await scrollTo(tester, find.text('Cost distribution'), 'overview');
        await capture(
          tester,
          key,
          'cycle-costs-${scenario.name}-${config.name}',
        );
        if (config.name == 'large-text') {
          await scrollTo(tester, find.text('PL & Transport').first, 'overview');
          await capture(
            tester,
            key,
            'cycle-costs-${scenario.name}-legend-large-text',
          );
        }
        await scrollTo(
          tester,
          find.byKey(const ValueKey('report-recorded-costs-note')),
          'overview',
        );
        await capture(
          tester,
          key,
          'cycle-costs-${scenario.name}-note-${config.name}',
        );
        await scrollTo(
          tester,
          find.byKey(const ValueKey('report-recorded-balance')),
          'overview',
        );
        await capture(
          tester,
          key,
          'cycle-pending-${scenario.name}-${config.name}',
        );
        expect(tester.takeException(), isNull);
      }
    }
    await pumpReports(
      tester,
      CycleReportScreen(result: statementReportsResult()),
      capture: key,
    );
    await capture(tester, key, 'single-statement-approved-phone');
    await scrollTo(
      tester,
      find.byKey(const ValueKey('report-recorded-balance')),
      'overview',
    );
    await capture(tester, key, 'single-statement-approved-results-phone');
    await pumpReports(
      tester,
      CycleReportScreen(result: statementReportsResult()),
      size: const Size(390, 1200),
      capture: key,
    );
    await capture(tester, key, 'single-statement-approved-comparison');
    for (final scenario in [
      (name: 'loss', report: statementReportsResult(loss: true)),
      (
        name: 'running',
        report: statementReportsResult(loss: true, running: true),
      ),
    ]) {
      await pumpReports(
        tester,
        CycleReportScreen(result: scenario.report),
        capture: key,
      );
      await scrollTo(
        tester,
        find.byKey(const ValueKey('report-recorded-balance')),
        'overview',
      );
      await capture(tester, key, 'single-statement-${scenario.name}-phone');
    }
    final pendingPdf = await buildCycleReportPdf(incompleteReportsResult());
    await tester.runAsync(() async {
      await File(
        '../../docs/reports/screenshots/cycle-report-pending-sample.pdf',
      ).writeAsBytes(pendingPdf);
    });
  });
}
