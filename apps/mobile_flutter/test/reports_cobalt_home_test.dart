import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/reports_repository.dart';
import 'package:aqualedger_mobile/core/data/session_provider.dart';
import 'package:aqualedger_mobile/core/domain/cycle_report.dart';
import 'package:aqualedger_mobile/core/widgets/page_navigation.dart';
import 'package:aqualedger_mobile/features/farmer/reports/reports_home.dart';
import 'package:aqualedger_mobile/features/farmer/reports/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reports_edit_test.dart' as editing;

ReportCatalog cobaltCatalog({String firstName = 'Pond A'}) =>
    ReportCatalog.fromJson({
      'farm': {'id': 'farm', 'name': 'Blue Pond Farm'},
      'ponds': [
        for (var i = 0; i < 12; i++)
          {
            'id': 'p$i',
            'name': i == 0 ? firstName : 'Pond ${String.fromCharCode(65 + i)}',
          },
      ],
      'cycles': [
        for (var i = 0; i < 48; i++)
          {
            'id': 'c${i + 1}',
            'pond_id': 'p${i ~/ 4}',
            'stocking_date': [
              '2026-10-08',
              '2026-07-01',
              '2025-09-01',
              '2025-04-01',
            ][i % 4],
            'closed_at': i % 4 == 0 ? null : '2026-11-01T00:00:00Z',
          },
      ],
    });

List<SavedCycleReport> cobaltRows() => [
  for (final row in [
    ('north', 'North farm review', [1, 2, 5, 6, 9, 10, 13, 14], 11, 18),
    ('october', 'October harvest', [2, 3, 6, 7, 10, 11], 11, 14),
    ('west', 'West block costs', [17, 18, 21, 22], 11, 10),
    ('july', 'July harvest', [2, 6, 10], 10, 27),
  ])
    SavedCycleReport(
      id: row.$1,
      name: row.$2,
      cycleIds: [for (final i in row.$3) 'c$i'],
      updatedAt: DateTime(2026, row.$4, row.$5),
    ),
];

class CobaltReportsRepository extends editing.EditReportsRepository {
  CobaltReportsRepository([List<SavedCycleReport>? saved])
    : rows = saved ?? cobaltRows();
  List<SavedCycleReport> rows;
  @override
  Future<List<SavedCycleReport>> saved(String farm) async => rows;
}

Future<void> captureCobalt(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  if (Platform.environment['CAPTURE_COBALT_REPORTS'] != '1') return;
  await tester.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final output = Directory(
      Platform.environment['REPORTS_CAPTURE_DIRECTORY'] ??
          '../../preview/cobalt-workspace-implemented',
    );
    await output.create(recursive: true);
    await File(
      '${output.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> launchCobalt(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double scale = 1,
  CobaltReportsRepository? repository,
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
        reportsRepositoryProvider.overrideWithValue(
          repository ?? CobaltReportsRepository(),
        ),
        reportsWorkspaceProvider.overrideWith(
          (ref) async => ReportsWorkspace(cobaltCatalog(), const []),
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
          home: const PageNavigation(
            path: '/farmer/reports',
            child: ReportsScreen(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> directHome(
  WidgetTester tester, {
  required AsyncValue<List<SavedCycleReport>> saved,
  ReportCatalog? catalog,
  VoidCallback? retry,
  ValueChanged<SavedCycleReport>? open,
  void Function(SavedCycleReport, String)? action,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AquaTheme.light,
      home: Scaffold(
        backgroundColor: ReportsHomeStyle.background,
        body: ReportsHomeContent(
          saved: saved,
          catalog: catalog ?? cobaltCatalog(),
          onCreate: () {},
          onOpen: open ?? (_) {},
          onAction: action ?? (_, _) {},
          onRefresh: () async {},
          onRetry: retry ?? () {},
          errorMessage: (_) => 'Could not load reports.',
        ),
      ),
    ),
  );
  await tester.pump();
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
    (const Size(390, 844), 1.0, 'phone'),
    (const Size(800, 1000), 1.0, 'tablet'),
    (const Size(844, 390), 1.0, 'landscape'),
    (const Size(320, 780), 2.0, 'large-text'),
  ]) {
    testWidgets('App teal native ${config.$3} fits, scrolls and opens Create', (
      tester,
    ) async {
      final key = GlobalKey();
      await launchCobalt(
        tester,
        size: config.$1,
        scale: config.$2,
        capture: key,
      );
      expect(find.text('BlueTrace'), findsOneWidget);
      expect(find.text('12 ponds'), findsOneWidget);
      expect(find.text('48 cycles'), findsOneWidget);
      expect(find.text('Saved reports'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await captureCobalt(tester, key, config.$3);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('saved-report-options-july')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await editing.tapKey(tester, 'saved-report-options-july');
      expect(find.text('Edit Report'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('create-cycle-report')),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await editing.tapKey(tester, 'create-cycle-report');
      expect(find.text('Choose Cycles'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'App teal retains actual scope, names, dates and approved colours',
    (tester) async {
      await launchCobalt(tester);
      expect(find.text('8 cycles · 4 ponds'), findsOneWidget);
      expect(find.text('Pond A, Pond B, Pond C +1'), findsOneWidget);
      expect(find.text('Updated 18 Nov'), findsOneWidget);
      expect(find.byIcon(Icons.description_outlined), findsWidgets);
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('create-cycle-report')),
      );
      expect(
        button.style!.backgroundColor!.resolve({}),
        const Color(0xFF075E73),
      );
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
        const Color(0xFFF7FAFA),
      );
      final search = tester.widget<TextField>(
        find.byKey(const ValueKey('reports-saved-search')),
      );
      expect(
        (search.decoration!.enabledBorder! as OutlineInputBorder)
            .borderSide
            .color,
        const Color(0xFF809293),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'saved-name search trims and ignores case, clears and handles no matches',
    (tester) async {
      final key = GlobalKey();
      await launchCobalt(tester, capture: key);
      final search = find.byKey(const ValueKey('reports-saved-search'));
      final selection = Theme.of(tester.element(search)).textSelectionTheme;
      expect(selection.cursorColor, ReportsHomeStyle.primary);
      expect(selection.selectionHandleColor, ReportsHomeStyle.primary);
      expect(
        selection.selectionColor,
        ReportsHomeStyle.primary.withValues(alpha: .18),
      );
      await tester.enterText(search, '  oCtObEr  ');
      await tester.pumpAndSettle();
      expect(find.text('October harvest'), findsOneWidget);
      expect(find.text('North farm review'), findsNothing);
      expect(find.text('4 saved'), findsOneWidget);
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await captureCobalt(tester, key, 'search');
      await tester.enterText(search, 'missing');
      await tester.pumpAndSettle();
      expect(find.text('No matching reports'), findsOneWidget);
      final clearTheme = Theme.of(tester.element(find.text('Clear search')));
      expect(
        clearTheme.textButtonTheme.style!.foregroundColor!.resolve({}),
        ReportsHomeStyle.primary,
      );
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await captureCobalt(tester, key, 'no-results');
      await tester.tap(
        find.byKey(const ValueKey('reports-saved-search-clear')),
      );
      await tester.pumpAndSettle();
      expect(find.text('North farm review'), findsOneWidget);
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'opening a searched saved report and Back preserves the home query',
    (tester) async {
      await launchCobalt(tester);
      await tester.enterText(
        find.byKey(const ValueKey('reports-saved-search')),
        'October',
      );
      await tester.pumpAndSettle();
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await editing.tapKey(tester, 'saved-report-october');
      expect(find.byKey(const ValueKey('report-tab-overview')), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('reports-saved-search')),
            )
            .controller!
            .text,
        'October',
      );
      expect(find.text('October harvest'), findsOneWidget);
      expect(find.text('North farm review'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'saved scope is derived again after selection or catalog changes',
    (tester) async {
      final first = cobaltRows().first;
      await directHome(tester, saved: AsyncData([first]));
      expect(find.text('8 cycles · 4 ponds'), findsOneWidget);
      final changed = SavedCycleReport(
        id: first.id,
        name: first.name,
        cycleIds: const ['c45', 'c46'],
        updatedAt: first.updatedAt,
      );
      await directHome(tester, saved: AsyncData([changed]));
      expect(find.text('2 cycles · 1 pond'), findsOneWidget);
      expect(find.text('Pond L'), findsOneWidget);
      expect(find.text('Pond A, Pond B, Pond C +1'), findsNothing);
      final renamed = SavedCycleReport(
        id: first.id,
        name: first.name,
        cycleIds: const ['c1'],
        updatedAt: first.updatedAt,
      );
      await directHome(
        tester,
        saved: AsyncData([renamed]),
        catalog: cobaltCatalog(firstName: 'Renamed pond'),
      );
      expect(find.text('Renamed pond'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unavailable saved IDs do not invent pond counts or names', (
    tester,
  ) async {
    await directHome(
      tester,
      saved: AsyncData([
        SavedCycleReport(
          id: 'missing',
          name: 'Older selection',
          cycleIds: const ['c1', 'removed-cycle'],
          updatedAt: DateTime(2025, 11, 18),
        ),
      ]),
    );
    expect(find.text('2 cycles · 1 unavailable'), findsOneWidget);
    expect(find.text('Pond A'), findsOneWidget);
    expect(find.text('Updated 18 Nov 2025'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Cobalt empty, loading and retry states remain usable', (
    tester,
  ) async {
    final key = GlobalKey();
    await launchCobalt(
      tester,
      repository: CobaltReportsRepository([]),
      capture: key,
    );
    expect(find.text('No saved reports yet'), findsOneWidget);
    expect(find.text('0 saved'), findsOneWidget);
    await captureCobalt(tester, key, 'empty');
    await directHome(tester, saved: const AsyncLoading());
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    var retries = 0;
    await directHome(
      tester,
      saved: AsyncError(StateError('offline'), StackTrace.empty),
      retry: () => retries++,
    );
    expect(find.text('Could not load reports.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retries, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Cobalt preserves full long names and options at 2x text', (
    tester,
  ) async {
    const name = 'North block harvest and operating costs — November review';
    final key = GlobalKey();
    await launchCobalt(
      tester,
      size: const Size(320, 780),
      scale: 2,
      repository: CobaltReportsRepository([
        SavedCycleReport(
          id: 'long',
          name: name,
          cycleIds: const ['c1', 'c2', 'c5'],
          updatedAt: DateTime(2026, 11, 18),
        ),
      ]),
      capture: key,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('saved-report-card-long')),
    );
    await tester.pumpAndSettle();
    expect(find.text(name), findsOneWidget);
    expect(tester.widget<Text>(find.text(name)).maxLines, isNull);
    await captureCobalt(tester, key, 'long-name');
    await editing.tapKey(tester, 'saved-report-options-long');
    expect(find.text('Edit Report'), findsOneWidget);
    expect(find.text('Rename'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
