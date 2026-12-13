import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_sharing_repository.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_tables.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_harvest.dart';
import 'package:aqualedger_mobile/features/farmer/pond_sharing_screen.dart';
import 'package:aqualedger_mobile/features/farmer/shared_pond_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pond_sharing_test.dart'
    show TestSharingRepository, sharedFixture, selectSharedRecord;

Map<String, dynamic> designFixture({bool longName = false}) {
  final data = sharedFixture();
  data['pond'] = <String, dynamic>{
    ...Map<String, dynamic>.from(data['pond'] as Map),
    'name': longName
        ? 'Sri Lakshmi Coastal Aquaculture Nursery Number One'
        : 'Pond A1',
    'doc': 42,
    'today_feed_kg': 32,
    'area_square_meters': 4046.8564224,
    'check_tray_count': 4,
  };
  data['insights'] = {
    'average_daily_feed_kg': 30.4,
    'average_body_weight_g': 12.5,
    'estimated_biomass_kg': 1000,
    'estimated_population': 80000,
    'estimated_survival_percent': 80,
    'daily_growth_g': .2,
    'weekly_growth_g': 1.4,
    'fcr': 1.2,
    'count_sample_date': '2026-11-10',
    'estimate_basis_date': '2026-11-12',
  };
  return data;
}

Future<TestSharingRepository> pumpSharedDesign(
  WidgetTester tester, {
  Map<String, dynamic>? data,
  Size size = const Size(390, 844),
  double textScale = 1,
  GlobalKey? captureBoundary,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final repo = TestSharingRepository()
    ..shared = SharedPondCycle.fromJson(data ?? designFixture());
  Widget app = MaterialApp(
    theme: AquaTheme.light,
    debugShowCheckedModeBanner: false,
    home: const SharedPondScreen(code: 'a1b2c3'),
  );
  if (captureBoundary != null) {
    app = RepaintBoundary(key: captureBoundary, child: app);
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [pondSharingRepositoryProvider.overrideWithValue(repo)],
      child: app,
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets(
    'approved overview has the lagoon identity, feed summary and cycle details',
    (tester) async {
      await pumpSharedDesign(tester);
      for (final label in [
        'Overview',
        'Insights',
        'Records',
        'Total feed used this cycle',
        'Today’s recorded feed',
        'Cycle details',
        'Stocked on',
        '01 Oct 2026',
        'Stocked PL',
        '1,00,000',
        '24.7 PL/m²',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('View only · Shared by pond owner'), findsOneWidget);
      expect(find.text('Vannamei · 1.00 acre'), findsOneWidget);
      expect(find.text('1.00 acre'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Pond Economics'), findsNothing);
      expect(find.byIcon(Icons.more_vert), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'shared insights omit average daily feed and retain real estimate dates',
    (tester) async {
      await pumpSharedDesign(tester);
      await tester.tap(find.byKey(const ValueKey('shared-tab-1')));
      await tester.pumpAndSettle();
      for (final label in [
        'Average body weight',
        'Estimated biomass',
        'Estimated population',
        'Estimated survival',
        'Daily growth',
        'Weekly growth',
        'FCR',
        '1.20',
        'Count sampled on',
        '10 Nov 2026',
        'Estimate basis · 12 Nov 2026',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.textContaining('Average daily feed'), findsNothing);
      expect(find.textContaining('30.4'), findsNothing);
      expect(find.text('80,000'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('all seven record categories open their existing viewers', (
    tester,
  ) async {
    final repo = await pumpSharedDesign(tester);
    final types = [
      null,
      PondTreatmentWeeklyTables,
      PondTrayWeeklyTables,
      PondSamplingTable,
      PondWaterMatrix,
      PondMicrobiologyMatrix,
      PondHarvestRecords,
    ];
    for (final (index, record) in SharedPondRecord.values.indexed) {
      await selectSharedRecord(tester, record);
      expect(
        tester
            .widget<AquaDropdownButton<SharedPondRecord>>(
              find.byKey(const ValueKey('shared-record-type')),
            )
            .value,
        record,
      );
      if (types[index] != null) {
        expect(find.byType(types[index]!), findsOneWidget);
      }
      expect(find.text('Edit'), findsNothing);
      expect(tester.takeException(), isNull, reason: record.label);
    }
    expect(repo.visibilityWrites, isEmpty);
    expect(repo.loads, 1);
  });

  testWidgets(
    'missing insights and missing dates never produce invented values',
    (tester) async {
      final data = designFixture();
      data['insights'] = <String, dynamic>{};
      final repository = await pumpSharedDesign(tester, data: data);
      await tester.tap(find.byKey(const ValueKey('shared-tab-1')));
      await tester.pumpAndSettle();
      expect(find.text('Estimate basis · Not recorded'), findsOneWidget);
      expect(find.text('Not recorded'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(7));
      expect(find.textContaining(' kg'), findsNothing);
      data['insights'] = null;
      repository.shared = SharedPondCycle.fromJson(data);
      await tester.tap(find.byTooltip('Refresh shared cycle'));
      await tester.pumpAndSettle();
      expect(find.text('No current insights'), findsNothing);
      expect(find.text('Growth at a glance'), findsOneWidget);
      expect(
        find.textContaining('No feed was recorded today or yesterday'),
        findsOneWidget,
      );
      expect(find.text('Average body weight'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (width, scale) in [
    (320.0, 1.0),
    (320.0, 1.5),
    (360.0, 1.5),
    (430.0, 1.0),
  ]) {
    testWidgets(
      'long names and every main view fit ${width}px at $scale text',
      (tester) async {
        final data = designFixture(longName: true);
        final date = DateUtils.dateOnly(
          DateTime.now(),
        ).toIso8601String().substring(0, 10);
        (data['archive'] as Map)['feeds'] = [
          for (final (index, name) in [
            'Avanti No. 1 Super Premium Shrimp Feed',
            'CP No. 2',
            'Avanti No. 3',
          ].indexed)
            {
              'feed_date': date,
              'session_number': index + 1,
              'quantity_kg': index + 1.5,
              'product_name': name,
            },
        ];
        await pumpSharedDesign(
          tester,
          data: data,
          size: Size(width, 800),
          textScale: scale,
        );
        for (final index in [0, 1, 2]) {
          final tab = find.byKey(ValueKey('shared-tab-$index'));
          final page = tester.widget<CustomScrollView>(
            find.byKey(const PageStorageKey('shared-pond-a1b2c3')),
          );
          page.controller!.jumpTo(0);
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            tab,
            150,
            scrollable: find
                .descendant(
                  of: find.byKey(const PageStorageKey('shared-pond-a1b2c3')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          await tester.tap(tab);
          await tester.pumpAndSettle();
          final list = tester.widget<CustomScrollView>(
            find.byKey(const PageStorageKey('shared-pond-a1b2c3')),
          );
          list.controller!.jumpTo(list.controller!.position.maxScrollExtent);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'tab $index');
        }
      },
    );
  }

  testWidgets(
    'feed is a continuous normal view with descending dates and visible two-column product totals',
    (tester) async {
      final today = DateUtils.dateOnly(DateTime.now());
      final start = today.subtract(const Duration(days: 21));
      String day(DateTime d) => d.toIso8601String().substring(0, 10);
      final weekStart = today.subtract(Duration(days: today.weekday % 7));
      final previousSunday = weekStart.subtract(const Duration(days: 7));
      final fastingDate = previousSunday.add(
        Duration(days: today.weekday % 7 == 0 ? 1 : 0),
      );
      final data = designFixture();
      (data['cycle'] as Map)['stocking_date'] = day(start);
      (data['archive'] as Map)['cycle']['stocking_date'] = day(start);
      (data['archive'] as Map)['feed_days'] = [
        {'feed_date': day(fastingDate), 'fasting': true},
      ];
      (data['archive'] as Map)['feeds'] = [
        {
          'feed_date': day(today),
          'session_number': 1,
          'quantity_kg': 7.5,
          'product_name': 'Feed A',
        },
        {
          'feed_date': day(today),
          'session_number': 5,
          'quantity_kg': 2,
          'product_name': 'Feed B',
        },
        {
          'feed_date': day(today),
          'session_number': 0,
          'quantity_kg': 3,
          'session_label': 'Daily balance',
        },
        {
          'feed_date': day(today.subtract(const Duration(days: 7))),
          'session_number': 1,
          'quantity_kg': 8,
        },
        {
          'feed_date': day(today.add(const Duration(days: 1))),
          'session_number': 1,
          'quantity_kg': 1000,
          'product_name': 'Future feed',
        },
      ];
      (data['archive'] as Map)['cycle']['total_feed_kg'] = 20.5;
      await pumpSharedDesign(tester, data: data);
      await selectSharedRecord(tester, SharedPondRecord.feed);
      expect(find.byTooltip('Previous feed week'), findsNothing);
      expect(find.byTooltip('Next feed week'), findsNothing);
      expect(find.byTooltip('Feed view'), findsNothing);
      expect(find.text('F1'), findsNothing);
      expect(find.byType(ExpansionTile), findsNothing);
      expect(find.text('Future feed'), findsNothing);
      expect(find.text('Feed A\nFeed B\nDaily balance'), findsOneWidget);
      expect(find.text('12.5 kg', findRichText: true), findsOneWidget);
      expect(find.text('20.5 kg', findRichText: true), findsOneWidget);
      final currentTable = tester.widget<Table>(
        find.byKey(ValueKey('shared-feed-table-a1b2c3-${day(weekStart)}')),
      );
      final dates = currentTable.children
          .skip(1)
          .map((row) => (row.key! as ValueKey<String>).value)
          .toList();
      expect(dates, orderedEquals([...dates]..sort((a, b) => b.compareTo(a))));
      expect(dates.first, 'shared-feed-day-${day(today)}');
      final a = find.text('Feed A: 7.5 kg', findRichText: true);
      final b = find.text('Feed B: 2 kg', findRichText: true);
      final c = find.text('Daily balance: 3 kg', findRichText: true);
      await tester.ensureVisible(a);
      await tester.pumpAndSettle();
      expect(a, findsOneWidget);
      expect(b, findsOneWidget);
      expect(c, findsOneWidget);
      expect(tester.getTopLeft(a).dy, closeTo(tester.getTopLeft(b).dy, 1));
      expect(tester.getTopLeft(b).dx, greaterThan(tester.getTopLeft(a).dx));
      expect(tester.getTopLeft(c).dy, greaterThan(tester.getTopLeft(a).dy));
      expect(tester.getTopLeft(c).dx, closeTo(tester.getTopLeft(a).dx, 1));
      final list = find.byKey(const PageStorageKey('shared-pond-a1b2c3'));
      final controller = tester.widget<CustomScrollView>(list).controller!;
      await tester.scrollUntilVisible(
        find.byKey(ValueKey('shared-feed-total-${day(previousSunday)}')),
        250,
        scrollable: find
            .descendant(of: list, matching: find.byType(Scrollable))
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('8 kg', findRichText: true), findsOneWidget);
      expect(find.text('Fasting'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('Not recorded'), findsWidgets);
      expect(find.text('—'), findsWidgets);
      final offset = controller.offset;
      final tabButton = find.byKey(const ValueKey('shared-tab-1'));
      final picker = find.byKey(const ValueKey('shared-record-type'));
      expect(
        tester.getRect(tabButton).overlaps(const Rect.fromLTWH(0, 0, 390, 844)),
        isTrue,
      );
      expect(
        tester.getRect(picker).overlaps(const Rect.fromLTWH(0, 0, 390, 844)),
        isTrue,
      );
      await tester.tap(tabButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shared-tab-2')));
      await tester.pumpAndSettle();
      expect(controller.offset, closeTo(offset, 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('elapsed weeks without feed keep missing days visible', (
    tester,
  ) async {
    final data = designFixture();
    final today = DateUtils.dateOnly(DateTime.now());
    final start = today
        .subtract(const Duration(days: 8))
        .toIso8601String()
        .substring(0, 10);
    (data['cycle'] as Map)['stocking_date'] = start;
    (data['archive'] as Map)['cycle']['stocking_date'] = start;
    (data['archive'] as Map)['feeds'] = <Object>[];
    await pumpSharedDesign(tester, data: data);
    await selectSharedRecord(tester, SharedPondRecord.feed);
    expect(find.text('Not recorded'), findsWidgets);
    expect(find.text('Fasting'), findsNothing);
    expect(find.byType(ExpansionTile), findsNothing);
    expect(find.text('0 kg', findRichText: true), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Total Feed is above the filter and uses the selected cycle total for every category',
    (tester) async {
      final data = designFixture();
      (data['archive'] as Map)['cycle']['total_feed_kg'] = 1234.5;
      await pumpSharedDesign(tester, data: data);
      for (final record in SharedPondRecord.values) {
        await selectSharedRecord(tester, record);
        final label = find.byKey(const ValueKey('shared-total-feed'));
        final picker = find.byKey(const ValueKey('shared-record-type'));
        expect(find.text('Total Feed'), findsOneWidget);
        expect(find.text('1,234.5 kg', findRichText: true), findsOneWidget);
        expect(
          tester.getBottomLeft(label).dy,
          lessThan(tester.getTopLeft(picker).dy),
        );
        expect(find.textContaining('Recorded feed'), findsNothing);
        expect(find.text('Latest week first'), findsNothing);
        expect(tester.takeException(), isNull, reason: record.label);
      }
    },
  );

  testWidgets(
    'missing server snapshot recovers real count-based insights without an extra repository call',
    (tester) async {
      final data = designFixture();
      data['insights'] = null;
      final today = DateUtils.dateOnly(DateTime.now());
      final start = today.subtract(const Duration(days: 40));
      String day(DateTime date) => date.toIso8601String().substring(0, 10);
      (data['cycle'] as Map)['stocking_date'] = day(start);
      (data['archive'] as Map)['cycle']['stocking_date'] = day(start);
      (data['pond'] as Map)['doc'] = 40;
      (data['archive'] as Map)['counts'] = [
        {'sample_date': day(today), 'count_value': 80},
        {
          'sample_date': day(today.subtract(const Duration(days: 7))),
          'count_value': 100,
        },
      ];
      (data['archive'] as Map)['feeds'] = [
        {'feed_date': day(today), 'session_number': 1, 'quantity_kg': 32},
      ];
      final repo = await pumpSharedDesign(tester, data: data);
      await tester.tap(find.byKey(const ValueKey('shared-tab-1')));
      await tester.pumpAndSettle();
      expect(find.text('No current insights'), findsNothing);
      expect(find.text('12.5 g', findRichText: true), findsOneWidget);
      expect(find.textContaining('shared farming records'), findsOneWidget);
      expect(repo.loads, 1);
      expect(repo.visibilityWrites, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Insights remains usable after scrolling far through a long feed history',
    (tester) async {
      final data = designFixture();
      final today = DateUtils.dateOnly(DateTime.now());
      final start = today.subtract(const Duration(days: 365));
      final firstDay = start.toIso8601String().substring(0, 10);
      (data['cycle'] as Map)['stocking_date'] = firstDay;
      (data['archive'] as Map)['cycle']['stocking_date'] = firstDay;
      (data['archive'] as Map)['feeds'] = <Object>[];
      await pumpSharedDesign(tester, data: data);
      await selectSharedRecord(tester, SharedPondRecord.feed);
      final list = find.byKey(const PageStorageKey('shared-pond-a1b2c3'));
      final controller = tester.widget<CustomScrollView>(list).controller!;
      controller.jumpTo(12000);
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(5000));
      await tester.tap(find.byKey(const ValueKey('shared-tab-1')));
      await tester.pumpAndSettle();
      expect(find.text('Growth at a glance'), findsOneWidget);
      expect(find.text('12.5 g', findRichText: true), findsOneWidget);
      expect(controller.offset, 0);
      expect(
        tester
            .getRect(find.text('Growth at a glance'))
            .overlaps(const Rect.fromLTWH(0, 0, 390, 844)),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Total Feed stays above its filter with very large totals and 200 percent text',
    (tester) async {
      final data = designFixture(longName: true);
      (data['archive'] as Map)['cycle']['total_feed_kg'] = 123456789.12;
      await pumpSharedDesign(
        tester,
        data: data,
        size: const Size(320, 800),
        textScale: 2,
      );
      await selectSharedRecord(tester, SharedPondRecord.feed);
      expect(find.text('Total Feed'), findsOneWidget);
      expect(
        tester
            .getBottomLeft(
              find.byKey(const ValueKey('shared-total-feed-amount')),
            )
            .dy,
        lessThanOrEqualTo(
          tester
              .getTopLeft(find.byKey(const ValueKey('shared-record-type')))
              .dy,
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
