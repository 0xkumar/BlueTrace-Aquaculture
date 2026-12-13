import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/core/data/reports_repository.dart';
import 'package:aqualedger_mobile/core/domain/cycle_report.dart';
import 'package:aqualedger_mobile/core/domain/pond_organization.dart';
import 'package:aqualedger_mobile/features/farmer/reports/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'reports_widgets_test.dart' show pumpReports, TestReportsRepository;

ReportCatalog groupedCatalog({bool onePond = false}) => ReportCatalog.fromJson({
  'farm': {'id': 'farm', 'name': 'Blue Pond Farm'},
  'ponds': [
    for (var i = 1; i <= (onePond ? 1 : 28); i++)
      {'id': 'p$i', 'name': 'Pond ${i.toString().padLeft(2, '0')}'},
  ],
  'cycles': [
    if (onePond)
      for (var i = 1; i <= 100; i++)
        {'id': 'c$i', 'pond_id': 'p1', 'stocking_date': '${1926 + i}-01-15'}
    else
      for (var pond = 1, id = 0; pond <= 28; pond++)
        for (var slot = 0; slot < (pond <= 16 ? 4 : 3); slot++)
          {
            'id': 'c${++id}',
            'pond_id': 'p$pond',
            'stocking_date': [
              '2025-01-15',
              '2025-06-10',
              '2026-01-12',
              '2026-06-15',
            ][slot],
            'closed_at': slot == 3 && pond % 4 == 0
                ? null
                : '2026-10-28T00:00:00Z',
          },
  ],
});

List<PondBlock> groupedBlocks() => [
  PondBlock(
    id: 'north',
    name: 'North block',
    pondIds: {for (var i = 1; i <= 14; i++) 'p$i'},
  ),
  PondBlock(
    id: 'south',
    name: 'South block',
    pondIds: {for (var i = 15; i <= 28; i++) 'p$i'},
  ),
];

Future<void> tapGroupKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('report-cycle-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
  }
  await Scrollable.ensureVisible(
    tester.element(finder),
    alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
  );
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> search(WidgetTester tester, String value) async {
  final finder = find.byKey(const ValueKey('report-cycle-search'));
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      -300,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('report-cycle-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.enterText(finder, value);
  await tester.pumpAndSettle();
}

Future<void> captureGroup(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  if (Platform.environment['CAPTURE_YEAR_SECTIONS'] != '1') return;
  await tester.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory =
        Platform.environment['REPORT_GROUP_CAPTURE_DIR'] ??
        '../../preview/choose-cycles-soft-lagoon-implemented';
    final file = File('$directory/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    await (FontLoader('Noto Sans')
          ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf')))
        .load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() => WidgetController.hitTestWarningShouldBeFatal = true);

  testWidgets(
    'all ponds start open and manual collapse preserves newest-first cycle selections',
    (tester) async {
      await pumpReports(
        tester,
        ReportCyclePickerScreen(
          workspace: ReportsWorkspace(groupedCatalog(), groupedBlocks()),
        ),
      );
      expect(find.text('28 ponds · 100 cycles'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('report-cycle-c4'))).height,
        inInclusiveRange(48, 52),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('report-pond-p1'))).height,
        inInclusiveRange(54, 62),
      );
      final header = find.byKey(const ValueKey('report-pond-p1'));
      expect(tester.widget(header), isA<TextButton>());
      expect(
        find.descendant(of: header, matching: find.byType(Checkbox)),
        findsNothing,
      );
      final year2026 = find.byKey(const ValueKey('report-pond-year-p1-2026'));
      final year2025 = find.byKey(const ValueKey('report-pond-year-p1-2025'));
      expect(
        tester.getTopLeft(year2026).dy,
        lessThan(tester.getTopLeft(year2025).dy),
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('report-cycle-c4'))).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey('report-cycle-c3'))).dy,
        ),
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('report-cycle-c4')),
            )
            .checkboxSemanticLabel,
        contains('2026'),
      );
      await tapGroupKey(tester, 'report-cycle-c4');
      await tapGroupKey(tester, 'report-pond-p1');
      expect(find.byKey(const ValueKey('report-cycle-c4')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      expect(find.text('1 selected'), findsOneWidget);
      // Pond 2 is open without tapping its header, including after a rebuild.
      await tapGroupKey(tester, 'report-cycle-c8');
      expect(find.byKey(const ValueKey('report-cycle-c4')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      // The last pond also starts open when its lazy rows enter the viewport.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('report-cycle-c100')),
        600,
        maxScrolls: 100,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('report-cycle-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.byKey(const ValueKey('report-cycle-c100')), findsOneWidget);
      await search(tester, 'Pond 01 Cycle 2 2026');
      expect(find.text('1 pond · 1 cycle'), findsOneWidget);
      expect(
        find.text('1 selected cycle is outside this view.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('report-cycle-c4')),
            )
            .value,
        isTrue,
      );
      await tapGroupKey(tester, 'report-cycle-c4');
      await search(tester, 'Pond 02');
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('report-cycle-c8')),
            )
            .value,
        isTrue,
      );
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('generate-cycle-report')),
            )
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a hundred years in one pond stay lazy and selected cycles survive folding',
    (tester) async {
      final repo = TestReportsRepository();
      await pumpReports(
        tester,
        ReportCyclePickerScreen(
          workspace: ReportsWorkspace(groupedCatalog(onePond: true), const []),
        ),
        repository: repo,
      );
      expect(find.byType(CheckboxListTile).evaluate().length, lessThan(100));
      await tapGroupKey(tester, 'report-cycle-c100');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('report-cycle-c1')),
        600,
        maxScrolls: 100,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('report-cycle-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tapGroupKey(tester, 'report-cycle-c1');
      await search(tester, 'Pond 01');
      await tapGroupKey(tester, 'report-pond-p1');
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      await tapGroupKey(tester, 'generate-cycle-report');
      expect(repo.generated.toSet(), {'c1', 'c100'});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Edit Report restores date and pond filters and preserves hidden selected cycles',
    (tester) async {
      await pumpReports(
        tester,
        ReportCyclePickerScreen(
          workspace: ReportsWorkspace(groupedCatalog(), groupedBlocks()),
          saved: SavedCycleReport(
            id: 'saved',
            name: 'January review',
            cycleIds: const ['c1', 'c4', 'c8'],
            updatedAt: DateTime(2026, 11, 18),
            filters: ReportFilters(from: DateTime(2026), ponds: const {'p1'}),
          ),
        ),
      );
      expect(find.text('Edit Report'), findsOneWidget);
      expect(find.text('1 pond · 2 cycles'), findsOneWidget);
      expect(
        find.text('2 selected cycles are outside this view.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('report-pond-year-p1-2025')),
        findsNothing,
      );
      await tapGroupKey(tester, 'report-cycle-c3');
      await tapGroupKey(tester, 'report-pond-p1');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('4'),
        ),
        findsOneWidget,
      );
      await tapGroupKey(tester, 'report-pond-p1');
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('report-cycle-c4')),
            )
            .value,
        isTrue,
      );
      await tapGroupKey(tester, 'report-filters');
      expect(find.text('01 Jan 2026'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final config in [
    (const Size(390, 844), 1.0, 'phone'),
    (const Size(800, 1000), 1.0, 'tablet'),
    (const Size(320, 780), 2.0, 'large-text'),
    (const Size(844, 390), 1.0, 'landscape'),
  ]) {
    testWidgets(
      'Compact Groups ${config.$3} keeps search, rows, filters and Generate usable',
      (tester) async {
        final key = GlobalKey();
        await pumpReports(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => ReportCyclePickerScreen(
                      workspace: ReportsWorkspace(
                        groupedCatalog(),
                        groupedBlocks(),
                      ),
                    ),
                  ),
                ),
                child: const Text('Open Choose Cycles'),
              ),
            ),
          ),
          size: config.$1,
          scale: config.$2,
          capture: key,
        );
        await tester.tap(find.text('Open Choose Cycles'));
        await tester.pumpAndSettle();
        await search(tester, 'Pond 01');
        await tapGroupKey(tester, 'report-cycle-c4');
        await search(tester, 'Pond 02');
        await tapGroupKey(tester, 'report-cycle-c8');
        await search(tester, '');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        final generate = find.byKey(const ValueKey('generate-cycle-report'));
        final arrow = find.descendant(
          of: generate,
          matching: find.byIcon(Icons.arrow_forward),
        );
        expect(arrow, findsOneWidget);
        final label = tester.renderObject<RenderParagraph>(
          find
              .descendant(
                of: find.byKey(const ValueKey('generate-cycle-report-label')),
                matching: find.byType(RichText),
              )
              .first,
        );
        final labelEnd = label
            .getBoxesForSelection(
              const TextSelection(baseOffset: 0, extentOffset: 15),
            )
            .last;
        final countRect = tester.getRect(
          find.byKey(const ValueKey('report-selected-count')),
        );
        expect(
          countRect.left - label.localToGlobal(Offset(labelEnd.right, 0)).dx,
          closeTo(8 * config.$2, 1),
        );
        expect(tester.getRect(arrow).left, greaterThan(countRect.right));
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('generate-cycle-report')),
            matching: find.text('2'),
          ),
          findsOneWidget,
        );
        if (config.$3 == 'phone') {
          expect(
            tester
                .getBottomRight(find.byKey(const ValueKey('report-pond-p2')))
                .dy,
            lessThan(
              tester
                  .getTopLeft(
                    find.byKey(const ValueKey('generate-cycle-report')),
                  )
                  .dy,
            ),
          );
        }
        expect(
          tester
              .getBottomRight(
                find.byKey(const ValueKey('generate-cycle-report')),
              )
              .dy,
          lessThanOrEqualTo(config.$1.height),
        );
        await captureGroup(tester, key, config.$3);
        await tapGroupKey(tester, 'report-pond-p1');
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('generate-cycle-report')),
            matching: find.text('2'),
          ),
          findsOneWidget,
        );
        await captureGroup(tester, key, '${config.$3}-collapsed');
        await tapGroupKey(tester, 'report-pond-p1');
        await tapGroupKey(tester, 'report-filters');
        expect(find.text('Filter Cycles'), findsOneWidget);
        await captureGroup(tester, key, '${config.$3}-filters');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
