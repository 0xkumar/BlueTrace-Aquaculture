import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/reports_repository.dart';
import 'package:aqualedger_mobile/core/data/session_provider.dart';
import 'package:aqualedger_mobile/core/domain/cycle_report.dart';
import 'package:aqualedger_mobile/features/farmer/reports/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'reports_fixtures.dart';
import 'reports_saved_filters_test.dart'
    show FixtureReportsRepository, savedFilters;

class EditReportsRepository extends FixtureReportsRepository {
  @override
  Future<CycleReportResult> generate({
    required ReportCatalog catalog,
    required Iterable<String> cycleIds,
    SavedCycleReport? saved,
  }) async => CycleReportResult(
    farmId: catalog.farmId,
    farmName: catalog.farmName,
    generatedAt: DateTime(2026, 11, 18),
    name: saved?.name,
    savedId: saved?.id,
    cycles: [
      for (final entry in catalog.cycles.where((c) => cycleIds.contains(c.id)))
        ReportCycleResult(
          entry: entry,
          archive: PondCycleArchive.fromJson(
            reportsArchive(entry.id),
            entry.pond.id,
          ),
        ),
    ],
  );
}

Future<void> launch(
  WidgetTester tester,
  EditReportsRepository repo, {
  Size size = const Size(390, 844),
  double scale = 1,
  GlobalKey? capture,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authUserIdProvider.overrideWithValue(null),
        reportsRepositoryProvider.overrideWithValue(repo),
        reportsWorkspaceProvider.overrideWith(
          (ref) async => ReportsWorkspace(reportsCatalog(), reportsBlocks()),
        ),
      ],
      child: RepaintBoundary(
        key: capture,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const ReportsScreen(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  if (Platform.environment['CAPTURE_COMPACT_REPORTS'] != '1') return;
  await tester.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(
      '../../preview/reports-usability-fixes-implemented/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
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
  for (final config in [
    (const Size(390, 844), 1.0, 'home-phone'),
    (const Size(800, 1000), 1.0, 'home-tablet'),
    (const Size(320, 780), 2.0, 'home-large-text'),
  ]) {
    testWidgets('Cobalt Workspace Reports home ${config.$3} remains usable', (
      tester,
    ) async {
      final repo = EditReportsRepository(), key = GlobalKey();
      for (final report in [
        ('October harvest', 6),
        ('East block review', 4),
        ('September cycles', 8),
        ('West block review', 4),
        ('July harvest', 3),
      ]) {
        await repo.save(
          farm: 'farm',
          name: report.$1,
          cycleIds: [for (var i = 1; i <= report.$2; i++) 'c$i'],
        );
      }
      await launch(
        tester,
        repo,
        size: config.$1,
        scale: config.$2,
        capture: key,
      );
      expect(
        find.text('Feed, costs and harvests in one view.'),
        findsOneWidget,
      );
      expect(find.text('Create'), findsOneWidget);
      if (config.$1.width == 390 && config.$2 == 1) {
        final panel = tester.getSize(
          find.byKey(const ValueKey('reports-create-panel')),
        );
        expect(panel.height, greaterThanOrEqualTo(48));
        final row = tester.getSize(
          find.byKey(
            ValueKey(
              'saved-report-card-${(await repo.saved('farm')).first.id}',
            ),
          ),
        );
        expect(row.height, greaterThan(80));
      }
      await capture(tester, key, config.$3);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('Saved reports'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Saved reports'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('create-cycle-report')),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tapKey(tester, 'create-cycle-report');
      expect(find.text('Choose Cycles'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'saved report restores selected cycles and date/block/pond/search filters, then saves edits to the same ID',
    (tester) async {
      final repo = EditReportsRepository(), key = GlobalKey();
      final saved = await repo.save(
        farm: 'farm',
        name: 'January review',
        cycleIds: ['c1', 'c2'],
        filters: savedFilters(),
        searchQuery: 'Pond',
      );
      await launch(tester, repo, capture: key);
      await tapKey(tester, 'saved-report-${saved.id}');
      await tester.tap(find.byTooltip('Report actions'));
      await tester.pumpAndSettle();
      expect(find.text('Edit cycles'), findsNothing);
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
      expect(find.text('2 ponds · 2 cycles'), findsOneWidget);
      await capture(tester, key, 'edit-restored');
      await tapKey(tester, 'report-filters');
      expect(find.text('01 Jan 2026'), findsOneWidget);
      expect(find.text('31 Jan 2026'), findsOneWidget);
      await capture(tester, key, 'filters-restored');
      await tapKey(tester, 'report-select-blocks');
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('report-choice-north')),
            )
            .value,
        isTrue,
      );
      await tapKey(tester, 'report-choice-ok');
      await tapKey(tester, 'report-select-ponds');
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('report-choice-p1')),
            )
            .value,
        isTrue,
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('report-choice-p2')),
            )
            .value,
        isTrue,
      );
      await tapKey(tester, 'report-choice-ok');
      await tapKey(tester, 'report-apply-filters');
      await tester.enterText(
        find.byKey(const ValueKey('report-cycle-search')),
        'Pond 01',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'generate-cycle-report');
      await tapKey(tester, 'save-cycle-report');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Save'),
        ),
      );
      await tester.pumpAndSettle();
      final reopened = (await EditReportsRepository().saved('farm')).single;
      expect(reopened.id, saved.id);
      expect(reopened.filters!.toJson(), savedFilters().toJson());
      expect(reopened.searchQuery, 'Pond 01');
      expect(reopened.cycleIds.toSet(), {'c1', 'c2'});
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'new report keeps its saved identity when Edit Report is used immediately',
    (tester) async {
      final repo = EditReportsRepository();
      await launch(tester, repo);
      expect(find.text('No saved reports yet'), findsOneWidget);
      await tapKey(tester, 'create-cycle-report');
      await tester.enterText(
        find.byKey(const ValueKey('report-cycle-search')),
        'Pond 01',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('report-cycle-c1')));
      await tester.pumpAndSettle();
      await tapKey(tester, 'generate-cycle-report');
      await tapKey(tester, 'save-cycle-report');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('report-selection-name')),
        'New selection',
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Save'),
        ),
      );
      await tester.pumpAndSettle();
      final id = (await repo.saved('farm')).single.id;
      await tester.tap(find.byTooltip('Report actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit Report'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Report'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('generate-cycle-report')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      await tapKey(tester, 'generate-cycle-report');
      await tapKey(tester, 'save-cycle-report');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Save'),
        ),
      );
      await tester.pumpAndSettle();
      expect((await repo.saved('farm')).single.id, id);
      expect(find.text('Selection saved.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
