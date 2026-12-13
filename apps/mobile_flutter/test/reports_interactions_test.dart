import 'dart:async';

import 'package:aqualedger_mobile/core/domain/cycle_report.dart';
import 'package:aqualedger_mobile/features/farmer/reports/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reports_edit_test.dart' as home;
import 'reports_saved_filters_test.dart' show savedFilters;

class ControlledReportsRepository extends home.EditReportsRepository {
  Completer<void>? generationGate;
  bool failGeneration = false;
  int generationCalls = 0;

  @override
  Future<CycleReportResult> generate({
    required ReportCatalog catalog,
    required Iterable<String> cycleIds,
    SavedCycleReport? saved,
  }) async {
    generationCalls++;
    await generationGate?.future;
    if (failGeneration) {
      throw const FormatException('The report could not be loaded. Try again.');
    }
    return super.generate(catalog: catalog, cycleIds: cycleIds, saved: saved);
  }
}

Future<void> openActions(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Report actions'));
  await tester.pumpAndSettle();
}

Future<void> chooseSavedAction(
  WidgetTester tester,
  String id,
  String action,
) async {
  await home.tapKey(tester, 'saved-report-options-$id');
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
}

Future<void> confirmName(WidgetTester tester, String value) async {
  await tester.enterText(
    find.byKey(const ValueKey('report-selection-name')),
    value,
  );
  await tester.tap(
    find.descendant(of: find.byType(AlertDialog), matching: find.text('Save')),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Manrope',
    )..addFont(rootBundle.load('assets/fonts/Manrope-Variable.ttf'))).load();
    await (FontLoader('Noto Sans')
          ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf')))
        .load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WidgetController.hitTestWarningShouldBeFatal = true;
  });

  testWidgets(
    'Cobalt saved rows show cycle scope, pond names and update dates',
    (tester) async {
      final repo = home.EditReportsRepository();
      final saved = await repo.save(
        farm: 'farm',
        name: 'January review',
        cycleIds: ['c1', 'c2'],
      );
      await home.launch(tester, repo);
      final card = find.byKey(ValueKey('saved-report-card-${saved.id}'));
      final labels = tester
          .widgetList<Text>(
            find.descendant(of: card, matching: find.byType(Text)),
          )
          .toList();
      expect(
        labels.map((text) => text.data),
        containsAll([
          'January review',
          '2 cycles · 2 ponds',
          'Pond 01, Pond 02',
        ]),
      );
      expect(
        labels.where((text) => text.data!.startsWith('Updated ')),
        hasLength(1),
      );
      expect(
        find.descendant(
          of: card,
          matching: find.byIcon(Icons.description_outlined),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('saved-report-options-${saved.id}')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final systemBack in [false, true]) {
    testWidgets(
      'opening saved report then ${systemBack ? 'system' : 'toolbar'} Back returns directly to Reports',
      (tester) async {
        final repo = home.EditReportsRepository();
        final saved = await repo.save(
          farm: 'farm',
          name: 'January review',
          cycleIds: ['c1', 'c2'],
        );
        await home.launch(tester, repo);
        await home.tapKey(tester, 'saved-report-${saved.id}');
        expect(
          find.byKey(const ValueKey('report-tab-overview')),
          findsOneWidget,
        );
        expect(
          find.byType(ReportCyclePickerScreen, skipOffstage: false),
          findsNothing,
        );
        if (systemBack) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.byTooltip('Back'));
        }
        await tester.pumpAndSettle();
        expect(find.text('Saved reports'), findsOneWidget);
        expect(find.text('Edit Report'), findsNothing);
        expect(
          find.byType(CycleReportScreen, skipOffstage: false),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'explicit Edit Report uses the latest saved name, ID and filters',
    (tester) async {
      final repo = home.EditReportsRepository();
      final saved = await repo.save(
        farm: 'farm',
        name: 'January review',
        cycleIds: ['c1', 'c2'],
        filters: savedFilters(),
        searchQuery: 'Pond',
      );
      await home.launch(tester, repo);
      await home.tapKey(tester, 'saved-report-${saved.id}');
      await home.tapKey(tester, 'save-cycle-report');
      await confirmName(tester, 'Updated January review');
      await openActions(tester);
      await tester.tap(find.text('Edit Report'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Report'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('report-cycle-search')),
            )
            .controller!
            .text,
        'Pond',
      );
      await home.tapKey(tester, 'generate-cycle-report');
      await home.tapKey(tester, 'save-cycle-report');
      final input = tester.widget<TextField>(
        find.byKey(const ValueKey('report-selection-name')),
      );
      expect(input.controller!.text, 'Updated January review');
      await confirmName(tester, input.controller!.text);
      final stored = (await repo.saved('farm')).single;
      expect(stored.id, saved.id);
      expect(stored.filters!.toJson(), savedFilters().toJson());
      expect(stored.searchQuery, 'Pond');
      expect(stored.name, 'Updated January review');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed saved report opens with retry and Back never exposes an editor',
    (tester) async {
      final repo = ControlledReportsRepository(), key = GlobalKey();
      final saved = await repo.save(
        farm: 'farm',
        name: 'January review',
        cycleIds: ['c1'],
      );
      repo.failGeneration = true;
      await home.launch(tester, repo, capture: key);
      await home.tapKey(tester, 'saved-report-${saved.id}');
      expect(
        find.text('The report could not be loaded. Try again.'),
        findsOneWidget,
      );
      expect(find.text('Edit Report'), findsNothing);
      expect(find.byKey(const ValueKey('report-cycle-list')), findsNothing);
      await home.capture(tester, key, 'saved-open-error');
      repo.failGeneration = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(repo.generationCalls, 2);
      expect(find.byKey(const ValueKey('report-tab-overview')), findsOneWidget);
      await home.capture(tester, key, 'saved-open-result');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Saved reports'), findsOneWidget);
      await home.capture(tester, key, 'saved-open-back');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'leaving a loading saved report prevents a late result from opening',
    (tester) async {
      final repo = ControlledReportsRepository(), key = GlobalKey();
      final saved = await repo.save(
        farm: 'farm',
        name: 'January review',
        cycleIds: ['c1'],
      );
      repo.generationGate = Completer<void>();
      await home.launch(tester, repo, capture: key);
      await tester.tap(find.byKey(ValueKey('saved-report-${saved.id}')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Edit Report'), findsNothing);
      await home.capture(tester, key, 'saved-open-loading');
      await tester.binding.handlePopRoute();
      await tester.pump();
      repo.generationGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Saved reports'), findsOneWidget);
      expect(find.byType(CycleReportScreen, skipOffstage: false), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Select All toggles all matching cycles and retains hidden selections',
    (tester) async {
      final repo = home.EditReportsRepository(), key = GlobalKey();
      await home.launch(tester, repo, capture: key);
      await home.tapKey(tester, 'create-cycle-report');
      final search = find.byKey(const ValueKey('report-cycle-search'));
      await tester.enterText(search, 'Pond 02');
      await tester.pumpAndSettle();
      await home.tapKey(tester, 'report-cycle-c2');
      await tester.enterText(search, 'Pond 01');
      await tester.pumpAndSettle();
      await home.tapKey(tester, 'report-select-all');
      expect(find.text('Deselect All'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      await home.capture(tester, key, 'matching-selected');
      await home.tapKey(tester, 'report-select-all');
      expect(find.text('Select All'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      expect(
        find.text('1 selected cycle is outside this view.'),
        findsOneWidget,
      );
      await tester.enterText(search, 'no matching pond');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextButton>(find.byKey(const ValueKey('report-select-all')))
            .onPressed,
        isNull,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      await tester.enterText(search, '');
      await tester.pumpAndSettle();
      await home.tapKey(tester, 'report-select-all');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      await home.tapKey(tester, 'report-select-all');
      await tester.tap(find.text('Select 100 cycles'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('100'),
        ),
        findsOneWidget,
      );
      expect(find.text('Deselect All'), findsOneWidget);
      await home.capture(tester, key, 'all-selected');
      await home.tapKey(tester, 'report-select-all');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('0'),
        ),
        findsOneWidget,
      );
      expect(find.text('Select All'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('generate-cycle-report')),
            )
            .onPressed,
        isNull,
      );
      expect(find.byType(AlertDialog), findsNothing);
      await home.capture(tester, key, 'all-deselected');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('filter-scoped Deselect All removes only cycles in that scope', (
    tester,
  ) async {
    final repo = home.EditReportsRepository();
    await home.launch(tester, repo);
    await home.tapKey(tester, 'create-cycle-report');
    await home.tapKey(tester, 'report-select-all');
    await tester.tap(find.text('Select 100 cycles'));
    await tester.pumpAndSettle();
    await home.tapKey(tester, 'report-filters');
    await home.tapKey(tester, 'report-select-ponds');
    await home.tapKey(tester, 'report-choice-p1');
    await home.tapKey(tester, 'report-choice-ok');
    await home.tapKey(tester, 'report-apply-filters');
    expect(find.text('Deselect All'), findsOneWidget);
    await home.tapKey(tester, 'report-select-all');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('generate-cycle-report')),
        matching: find.text('99'),
      ),
      findsOneWidget,
    );
    expect(
      find.text('99 selected cycles are outside this view.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('generate-cycle-report')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'saved row menu edits, renames, duplicates and deletes without losing filters',
    (tester) async {
      final repo = home.EditReportsRepository();
      final saved = await repo.save(
        farm: 'farm',
        name: 'January review',
        cycleIds: ['c1', 'c2'],
        filters: savedFilters(),
        searchQuery: 'Pond',
      );
      await home.launch(tester, repo);
      await chooseSavedAction(tester, saved.id, 'Edit Report');
      expect(find.text('Edit Report'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await chooseSavedAction(tester, saved.id, 'Rename');
      await confirmName(tester, 'January harvest');
      expect(find.text('January harvest'), findsOneWidget);
      var rows = await repo.saved('farm');
      expect(rows.single.id, saved.id);
      expect(rows.single.filters!.toJson(), savedFilters().toJson());
      await chooseSavedAction(tester, saved.id, 'Duplicate');
      await confirmName(tester, 'January harvest Copy');
      rows = await repo.saved('farm');
      expect(rows.length, 2);
      final copy = rows.singleWhere((row) => row.id != saved.id);
      expect(copy.cycleIds.toSet(), saved.cycleIds.toSet());
      expect(copy.filters!.toJson(), savedFilters().toJson());
      expect(copy.searchQuery, 'Pond');
      await chooseSavedAction(tester, copy.id, 'Delete');
      await tester.tap(find.text('Keep selection'));
      await tester.pumpAndSettle();
      expect((await repo.saved('farm')).length, 2);
      await chooseSavedAction(tester, copy.id, 'Delete');
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Delete'),
        ),
      );
      await tester.pumpAndSettle();
      expect((await repo.saved('farm')).single.id, saved.id);
      expect(find.text('January harvest Copy'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final config in [
    (const Size(320, 780), 2.0, 'large-text'),
    (const Size(800, 1000), 1.0, 'tablet'),
    (const Size(844, 390), 1.0, 'landscape'),
  ]) {
    testWidgets('bulk selection toggle remains usable on ${config.$3}', (
      tester,
    ) async {
      final repo = home.EditReportsRepository(), key = GlobalKey();
      await home.launch(
        tester,
        repo,
        size: config.$1,
        scale: config.$2,
        capture: key,
      );
      await home.tapKey(tester, 'create-cycle-report');
      await home.tapKey(tester, 'report-select-all');
      await tester.tap(find.text('Select 100 cycles'));
      await tester.pumpAndSettle();
      expect(find.text('Deselect All'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('100'),
        ),
        findsOneWidget,
      );
      await home.capture(tester, key, 'bulk-${config.$3}');
      await home.tapKey(tester, 'report-select-all');
      expect(find.text('Select All'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('0'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'long saved report names and plain counts remain readable at 2x text',
    (tester) async {
      final repo = home.EditReportsRepository(), key = GlobalKey();
      final saved = await repo.save(
        farm: 'farm',
        name: 'North eastern ponds harvest comparison report',
        cycleIds: [for (var i = 1; i <= 100; i++) 'c$i'],
      );
      await home.launch(
        tester,
        repo,
        size: const Size(320, 780),
        scale: 2,
        capture: key,
      );
      await tester.scrollUntilVisible(
        find.byKey(ValueKey('saved-report-${saved.id}')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text(saved.name), findsOneWidget);
      expect(find.text('100 cycles'), findsOneWidget);
      await home.capture(tester, key, 'home-long-name');
      expect(tester.takeException(), isNull);
    },
  );
}
