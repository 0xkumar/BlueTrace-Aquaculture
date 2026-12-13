import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/reports_repository.dart';
import 'package:aqualedger_mobile/core/data/session_provider.dart';
import 'package:aqualedger_mobile/core/domain/cycle_report.dart';
import 'package:aqualedger_mobile/features/farmer/reports/report_filters_sheet.dart';
import 'package:aqualedger_mobile/features/farmer/reports/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'reports_fixtures.dart';

class TestReportsRepository extends ReportsRepository {
  TestReportsRepository() : super(demo: true);
  List<String> generated = [];
  @override
  Future<CycleReportResult> generate({
    required ReportCatalog catalog,
    required Iterable<String> cycleIds,
    SavedCycleReport? saved,
  }) async {
    generated = cycleIds.toList();
    return reportsResult(count: generated.length);
  }
}

Future<void> pumpReports(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(390, 844),
  double scale = 1,
  TestReportsRepository? repository,
  GlobalKey? capture,
  bool canPop = false,
}) async {
  await tester.runAsync(() async {
    final font = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope-Variable.ttf'));
    await font.load();
  });
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authUserIdProvider.overrideWithValue(null),
        if (repository != null)
          reportsRepositoryProvider.overrideWithValue(repository),
      ],
      child: RepaintBoundary(
        key: capture,
        child: MaterialApp(
          key: UniqueKey(),
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: canPop ? const Scaffold() : child,
          initialRoute: canPop ? '/capture-report' : '/',
          routes: {'/capture-report': (_) => child},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Widget filterLauncher({
  ReportFilters? initial,
  void Function(ReportFilters?)? done,
  bool blocks = true,
}) => Scaffold(
  body: Builder(
    builder: (context) => TextButton(
      onPressed: () async {
        final catalog = reportsCatalog();
        final result = await showReportFilters(
          context: context,
          catalog: catalog,
          blocks: blocks ? reportsBlocks() : [],
          initial: initial ?? ReportFilters(),
        );
        done?.call(result);
      },
      child: const Text('Open'),
    ),
  ),
);
Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

Future<void> selectReportCycle(WidgetTester tester, String id) async {
  final scrollable = find
      .descendant(
        of: find.byKey(const PageStorageKey('report-cycles-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
  tester.state<ScrollableState>(scrollable).position.jumpTo(0);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.byKey(ValueKey('report-details-$id')),
    1000,
    maxScrolls: 500,
    scrollable: scrollable,
  );
  await tester.pumpAndSettle();
}

Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  if (Platform.environment['CAPTURE_REPORTS'] != '1') return;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory =
        Platform.environment['REPORT_CAPTURE_DIR'] ??
        '../../docs/reports/screenshots';
    final file = File('$directory/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    final font = FontLoader('Noto Sans')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  setUp(() {
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  testWidgets(
    '100-cycle selection includes offscreen cycles and keeps only Filters control',
    (tester) async {
      final repo = TestReportsRepository();
      await pumpReports(
        tester,
        ReportCyclePickerScreen(
          workspace: ReportsWorkspace(
            reportsCatalog(),
            reportsCatalog().populatedBlocks(reportsBlocks()),
          ),
        ),
        repository: repo,
      );
      expect(find.text('All cycles'), findsNothing);
      expect(find.text('Newest first'), findsNothing);
      expect(find.text('Filters'), findsOneWidget);
      expect(find.text('Select all matching'), findsNothing);
      expect(find.text('No cycles selected'), findsNothing);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('report-selected-count')))
            .data,
        '0',
      );
      final search = tester.getRect(
        find.byKey(const ValueKey('report-cycle-search')),
      );
      final count = tester.getRect(
        find.byKey(const ValueKey('report-cycle-count')),
      );
      final filter = tester.getRect(
        find.byKey(const ValueKey('report-filters')),
      );
      final select = tester.getRect(
        find.byKey(const ValueKey('report-select-all')),
      );
      expect(count.top, greaterThan(search.bottom));
      expect(filter.center.dy, closeTo(search.center.dy, 1));
      expect(count.center.dy, closeTo(select.center.dy, 1));
      expect(select.right, closeTo(370, 1));
      await tester.tap(find.text('Select All'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select 100 cycles'));
      await tester.pumpAndSettle();
      expect(find.text('100 cycles selected'), findsNothing);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('report-selected-count')))
            .semanticsLabel,
        '100 cycles selected',
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('100'),
        ),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('report-cycle-search')),
        'Pond 01',
      );
      await tester.pumpAndSettle();
      expect(find.text('1 pond · 1 cycle'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('100'),
        ),
        findsOneWidget,
      );
      await tapKey(tester, 'generate-cycle-report');
      expect(repo.generated.length, 100);
      expect(find.byKey(const ValueKey('report-tab-overview')), findsOneWidget);
      expect(find.text('Cost distribution'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'active filters can be reset inside the popup without a Clear filters action on Choose Cycles',
    (tester) async {
      await pumpReports(
        tester,
        ReportCyclePickerScreen(
          workspace: ReportsWorkspace(reportsCatalog(), reportsBlocks()),
        ),
      );
      await tapKey(tester, 'report-filters');
      await tapKey(tester, 'report-select-ponds');
      await tapKey(tester, 'report-choice-p1');
      await tapKey(tester, 'report-choice-ok');
      expect(find.text('Show 1 cycle'), findsOneWidget);
      await tapKey(tester, 'report-apply-filters');
      expect(find.text('1 pond · 1 cycle'), findsOneWidget);
      expect(find.text('Clear filters'), findsNothing);
      await tapKey(tester, 'report-filters');
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(find.text('Show 100 cycles'), findsOneWidget);
      await tapKey(tester, 'report-apply-filters');
      expect(find.text('100 ponds · 100 cycles'), findsOneWidget);
      expect(find.text('Clear filters'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'filter sheet stays at 65 percent height while its content scrolls and blocks background gestures',
    (tester) async {
      await pumpReports(
        tester,
        ReportCyclePickerScreen(
          workspace: ReportsWorkspace(reportsCatalog(), reportsBlocks()),
        ),
      );
      final background = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byKey(const ValueKey('report-cycle-list')),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      await tapKey(tester, 'report-filters');
      final sheet = find.byKey(const ValueKey('report-filter-sheet'));
      final initial = tester.getRect(sheet);
      expect(initial.height, closeTo(844 * .65, .1));
      expect(initial.bottom, closeTo(844, .1));
      final offset = background.pixels;
      await tester.drag(
        find.byKey(const ValueKey('report-filter-content')),
        const Offset(0, -180),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(sheet), initial);
      expect(background.pixels, offset);
      await tester.drag(find.text('Filter Cycles'), const Offset(0, 150));
      await tester.pumpAndSettle();
      expect(tester.getRect(sheet), initial);
      await tester.dragFrom(const Offset(180, 220), const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(background.pixels, offset);
      await tapKey(tester, 'report-select-ponds');
      expect(tester.getRect(sheet), initial);
      final choiceList = find.byKey(
        const ValueKey('report-filter-choice-list'),
      );
      final choices = tester
          .state<ScrollableState>(
            find
                .descendant(of: choiceList, matching: find.byType(Scrollable))
                .first,
          )
          .position;
      await tester.drag(choiceList, const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(choices.pixels, greaterThan(0));
      expect(tester.getRect(sheet), initial);
      expect(background.pixels, offset);
      await tapKey(tester, 'report-choice-back');
      await tester.tap(find.byTooltip('Close filters'));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(background.pixels, offset);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    '65 percent sheet includes navigation safe area and caps height above keyboard',
    (tester) async {
      await pumpReports(tester, filterLauncher());
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const ValueKey('report-filter-sheet'));
      expect(tester.getSize(sheet).height, closeTo(844 * .65, .1));
      expect(
        tester
            .getRect(find.byKey(const ValueKey('report-apply-filters')))
            .bottom,
        lessThanOrEqualTo(820),
      );
      await tapKey(tester, 'report-select-ponds');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.getSize(sheet).height, 520);
      expect(tester.getRect(sheet).bottom, 544);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'block picker Back cancels, OK confirms and pond suggestions intersect block',
    (tester) async {
      ReportFilters? result;
      await pumpReports(tester, filterLauncher(done: (v) => result = v));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Empty Block'), findsNothing);
      await tapKey(tester, 'report-select-blocks');
      await tapKey(tester, 'report-choice-north');
      await tapKey(tester, 'report-choice-back');
      await tapKey(tester, 'report-select-blocks');
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('report-choice-north')),
            )
            .value,
        isFalse,
      );
      await tapKey(tester, 'report-choice-north');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'report-select-ponds');
      expect(find.text('Pond 01'), findsOneWidget);
      expect(find.text('Pond 51'), findsNothing);
      await tapKey(tester, 'report-choice-p1');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('report-apply-filters')));
      await tester.pumpAndSettle();
      expect(result!.blocks, {'north'});
      expect(result!.ponds, {'p1'});
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('no populated blocks hides row; reset removes all criteria', (
    tester,
  ) async {
    ReportFilters? result;
    await pumpReports(
      tester,
      filterLauncher(
        blocks: false,
        initial: ReportFilters(from: DateTime(2026, 1, 1), ponds: {'p1'}),
        done: (v) => result = v,
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Select Blocks'), findsNothing);
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('report-apply-filters')));
    await tester.pumpAndSettle();
    expect(result!.hasFilters, isFalse);
  });
  testWidgets(
    'date wheels clamp month days, cancel draft and reject reversed dates',
    (tester) async {
      await pumpReports(
        tester,
        filterLauncher(
          initial: ReportFilters(
            from: DateTime(2026, 1, 31),
            to: DateTime(2026, 11, 15),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'report-stock-from');
      var wheel = tester.widget<ListWheelScrollView>(
        find.byKey(const ValueKey('report-date-month')),
      );
      (wheel.controller! as FixedExtentScrollController).jumpToItem(1);
      await tester.pumpAndSettle();
      expect(find.text('28 Feb 2026'), findsOneWidget);
      await tapKey(tester, 'report-date-cancel');
      expect(find.text('31 Jan 2026'), findsOneWidget);
      await tapKey(tester, 'report-stock-from');
      wheel = tester.widget<ListWheelScrollView>(
        find.byKey(const ValueKey('report-date-month')),
      );
      (wheel.controller! as FixedExtentScrollController).jumpToItem(1);
      await tester.pumpAndSettle();
      await tapKey(tester, 'report-date-ok');
      expect(find.text('28 Feb 2026'), findsOneWidget);
      await tapKey(tester, 'report-stock-to');
      wheel = tester.widget<ListWheelScrollView>(
        find.byKey(const ValueKey('report-date-month')),
      );
      (wheel.controller! as FixedExtentScrollController).jumpToItem(0);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('report-date-ok')))
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('From and To date dialogs stay centered on every screen size', (
    tester,
  ) async {
    for (final entry in [
      (const Size(390, 844), 1.0),
      (const Size(320, 568), 2.0),
      (const Size(800, 1100), 1.0),
      (const Size(844, 390), 1.0),
    ]) {
      await pumpReports(
        tester,
        filterLauncher(),
        size: entry.$1,
        scale: entry.$2,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      for (final endpoint in ['from', 'to']) {
        await tapKey(tester, 'report-stock-$endpoint');
        final dialog = tester.getRect(
          find.byKey(const ValueKey('report-date-popover')),
        );
        expect(dialog.center.dx, closeTo(entry.$1.width / 2, .1));
        expect(dialog.center.dy, closeTo(entry.$1.height / 2, .1));
        await tapKey(tester, 'report-date-cancel');
      }
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets(
    'pond bulk selection includes offscreen ponds and stays staged until OK',
    (tester) async {
      ReportFilters? result;
      await pumpReports(
        tester,
        filterLauncher(done: (value) => result = value),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'report-select-ponds');
      expect(find.byKey(const ValueKey('report-choice-search')), findsNothing);
      expect(find.text('100 ponds'), findsOneWidget);
      expect(find.text('Stocking Date:'), findsNothing);
      final summary = find.byKey(const ValueKey('report-pond-summary'));
      expect(
        tester
            .getRect(find.byKey(const ValueKey('report-available-pond-count')))
            .center
            .dx,
        greaterThan(
          tester
              .getRect(find.byKey(const ValueKey('report-pond-stocking-range')))
              .center
              .dx,
        ),
      );
      expect(
        tester.getRect(summary).bottom,
        lessThanOrEqualTo(
          tester
              .getRect(find.byKey(const ValueKey('report-pond-select-all')))
              .top,
        ),
      );
      await tapKey(tester, 'report-pond-select-all');
      expect(find.text('100 selected'), findsOneWidget);
      expect(find.text('Clear selection'), findsOneWidget);
      await tapKey(tester, 'report-choice-back');
      await tapKey(tester, 'report-select-ponds');
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('report-choice-p1')),
            )
            .value,
        isFalse,
      );
      await tapKey(tester, 'report-pond-select-all');
      await tapKey(tester, 'report-pond-select-all');
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('report-choice-p1')),
            )
            .value,
        isFalse,
      );
      await tapKey(tester, 'report-pond-select-all');
      await tapKey(tester, 'report-choice-ok');
      await tapKey(tester, 'report-apply-filters');
      expect(
        result!.ponds,
        reportsCatalog().ponds.map((pond) => pond.id).toSet(),
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Select All respects block and date narrowing and handles no matching ponds',
    (tester) async {
      ReportFilters? result;
      await pumpReports(
        tester,
        filterLauncher(
          initial: ReportFilters(
            from: DateTime(2026, 1, 1),
            to: DateTime(2026, 3, 1),
            blocks: {'north'},
          ),
          done: (value) => result = value,
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'report-select-ponds');
      expect(find.text('50 ponds'), findsOneWidget);
      expect(find.text('01 Jan – 01 Mar 2026'), findsOneWidget);
      await tapKey(tester, 'report-pond-select-all');
      await tapKey(tester, 'report-choice-ok');
      await tapKey(tester, 'report-apply-filters');
      expect(result!.ponds.length, 50);
      expect(result!.ponds.contains('p1'), isTrue);
      expect(result!.ponds.contains('p51'), isFalse);
      await pumpReports(
        tester,
        filterLauncher(
          initial: ReportFilters(
            from: DateTime(2026, 3, 1),
            to: DateTime(2026, 4, 1),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'report-select-ponds');
      expect(find.text('0 ponds'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(
              find.byKey(const ValueKey('report-pond-select-all')),
            )
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'compact phone, large text, keyboard and tablet layouts do not overflow',
    (tester) async {
      for (final entry in [
        (const Size(320, 568), 2.0),
        (const Size(375, 812), 1.0),
        (const Size(800, 1100), 1.0),
      ]) {
        await pumpReports(
          tester,
          ReportCyclePickerScreen(
            workspace: ReportsWorkspace(reportsCatalog(), reportsBlocks()),
          ),
          size: entry.$1,
          scale: entry.$2,
        );
        expect(tester.takeException(), isNull);
        await tester.enterText(
          find.byKey(const ValueKey('report-cycle-search')),
          'Pond',
        );
        await tester.pumpAndSettle();
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        tester.view.resetViewInsets();
        await pumpReports(
          tester,
          filterLauncher(),
          size: entry.$1,
          scale: entry.$2,
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tapKey(tester, 'report-stock-from');
        expect(tester.takeException(), isNull);
        if (entry.$2 > 1.5) {
          final wheel = tester.widget<ListWheelScrollView>(
            find.byKey(const ValueKey('report-date-month')),
          );
          (wheel.controller! as FixedExtentScrollController).jumpToItem(8);
          await tester.pumpAndSettle();
          expect(find.text('Sep'), findsOneWidget);
          final year = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.byKey(const ValueKey('report-date-year')),
              matching: find.text('2026'),
            ),
          );
          expect(
            year.getMaxIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(year.size.width + .1),
          );
        }
        await tapKey(tester, 'report-date-cancel');
        await tapKey(tester, 'report-select-ponds');
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
      }
    },
  );
  testWidgets(
    'landscape filter pages keep 65 percent height and reachable actions',
    (tester) async {
      final key = GlobalKey();
      await pumpReports(
        tester,
        filterLauncher(),
        size: const Size(844, 390),
        capture: key,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const ValueKey('report-filter-sheet'));
      expect(tester.getSize(sheet).height, closeTo(390 * .65, .1));
      await tapKey(tester, 'report-stock-from');
      await tapKey(tester, 'report-date-cancel');
      await tapKey(tester, 'report-select-ponds');
      expect(tester.getSize(sheet).height, closeTo(390 * .65, .1));
      expect(
        tester
            .getSize(find.byKey(const ValueKey('report-filter-choice-list')))
            .height,
        greaterThanOrEqualTo(48),
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('report-choice-p1')),
        64,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('report-filter-choice-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tapKey(tester, 'report-choice-p1');
      await capture(tester, key, 'filter-landscape-ponds');
      await tapKey(tester, 'report-choice-ok');
      await tapKey(tester, 'report-apply-filters');
      expect(sheet, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('capture native Flutter feature states', (tester) async {
    if (Platform.environment['CAPTURE_REPORTS'] != '1') return;
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    final loader = FontLoader('Noto Sans')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    await loader.load();
    final key = GlobalKey();
    await pumpReports(
      tester,
      ReportCyclePickerScreen(
        workspace: ReportsWorkspace(
          reportsCatalog(),
          reportsCatalog().populatedBlocks(reportsBlocks()),
        ),
      ),
      capture: key,
    );
    await capture(tester, key, 'choose-cycles');
    await tapKey(tester, 'report-filters');
    await capture(tester, key, 'filter-cycles');
    await tapKey(tester, 'report-stock-from');
    await capture(tester, key, 'date-wheel');
    await tapKey(tester, 'report-date-cancel');
    await tapKey(tester, 'report-select-blocks');
    await tapKey(tester, 'report-choice-north');
    await capture(tester, key, 'select-blocks');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'report-select-ponds');
    await capture(tester, key, 'select-ponds');
    await tapKey(tester, 'report-pond-select-all');
    await capture(tester, key, 'select-all-ponds');
    await pumpReports(
      tester,
      CycleReportScreen(result: reportsResult()),
      capture: key,
    );
    await capture(tester, key, 'cycle-report');
    await pumpReports(
      tester,
      filterLauncher(),
      size: const Size(320, 568),
      scale: 2,
      capture: key,
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await capture(tester, key, 'filter-large-text');
    await tapKey(tester, 'report-select-ponds');
    await capture(tester, key, 'select-ponds-large-text');
    await tapKey(tester, 'report-pond-select-all');
    await capture(tester, key, 'select-all-ponds-large-text');
    await tapKey(tester, 'report-choice-back');
    await tapKey(tester, 'report-stock-from');
    final month = tester.widget<ListWheelScrollView>(
      find.byKey(const ValueKey('report-date-month')),
    );
    (month.controller! as FixedExtentScrollController).jumpToItem(8);
    await tester.pumpAndSettle();
    await capture(tester, key, 'date-wheel-large-text');
    await pumpReports(
      tester,
      filterLauncher(),
      size: const Size(800, 1100),
      capture: key,
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await capture(tester, key, 'filter-tablet');
  });
}
