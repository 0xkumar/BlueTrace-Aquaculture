import 'dart:async';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/daily_record_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/widgets/daily_record_date_picker.dart';
import 'package:aqualedger_mobile/features/farmer/record_form_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const pickerPond = QuickPond({
  'id': 'calendar-pond',
  'name': 'Calendar Pond',
  'farm_id': 'calendar-farm',
  'current_cycle_id': 'calendar-current-cycle',
  'stocking_date': '2025-01-10',
  'status': 'ACTIVE',
  'purchased_pl': 10000,
});

class _DatesRepository extends DailyRecordRepository {
  _DatesRepository(this.dates) : super(demo: true);
  List<DateTime> dates;
  int failures = 0, calls = 0;
  Completer<List<DateTime>>? pending;
  QuickPond? requestedPond;
  DailyRecordKind? requestedKind;

  @override
  Future<List<DateTime>> recordedDates(
    QuickPond pond,
    DailyRecordKind kind,
  ) async {
    calls++;
    requestedPond = pond;
    requestedKind = kind;
    if (failures-- > 0) throw StateError('Unavailable');
    return pending?.future ?? dates;
  }
}

class _PickerHarness {
  DateTime? chosen;
  late ProviderContainer container;
}

Future<_PickerHarness> _openCalendar(
  WidgetTester tester, {
  required _DatesRepository repo,
  DailyRecordKind kind = DailyRecordKind.feed,
  DateTime? first,
  DateTime? last,
  DateTime? initial,
  double width = 390,
  double height = 844,
  double scale = 1,
  bool settle = true,
  ThemeData? theme,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final state = _PickerHarness();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [dailyRecordRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        theme: theme ?? AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                state.container = ProviderScope.containerOf(context);
                state.chosen = await showDailyRecordDatePicker(
                  context: context,
                  pond: pickerPond,
                  kind: kind,
                  firstDate: first ?? DateTime(2025, 1, 10),
                  lastDate: last ?? DateTime(2026, 10, 27),
                  initialDate: initial ?? DateTime(2026, 10, 27),
                  currentDate: DateTime(2026, 10, 27),
                );
              },
              child: const Text('Open calendar'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open calendar'));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 400));
  }
  return state;
}

Finder day(String date) => find.byKey(ValueKey('record-date-$date'));
Finder marker(String date) => find.byKey(ValueKey('record-date-marker-$date'));

void main() {
  testWidgets(
    'saved days have visible marks and semantic labels for this scope',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final repo = _DatesRepository([
        DateTime(2026, 10, 23),
        DateTime(2026, 10, 27),
      ]);
      final harness = await _openCalendar(tester, repo: repo);
      expect(repo.requestedPond, same(pickerPond));
      expect(repo.requestedKind, DailyRecordKind.feed);
      expect(marker('2026-10-23'), findsOneWidget);
      expect(marker('2026-10-24'), findsNothing);
      expect(marker('2026-10-27'), findsOneWidget);
      expect(
        tester.getSemantics(day('2026-10-27')).label,
        contains('today, saved feed records'),
      );
      await tester.tap(day('2026-10-23'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(harness.chosen, DateTime(2026, 10, 23));
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );

  testWidgets(
    'unmarked days remain selectable and dates outside bounds do not',
    (tester) async {
      final repo = _DatesRepository([DateTime(2026, 10, 9)]);
      final harness = await _openCalendar(
        tester,
        repo: repo,
        first: DateTime(2026, 10, 10),
      );
      expect(marker('2026-10-09'), findsNothing);
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is IconButton && widget.tooltip == 'Previous month',
              ),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is IconButton && widget.tooltip == 'Next month',
              ),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(day('2026-10-09'));
      await tester.tap(day('2026-10-11'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(harness.chosen, DateTime(2026, 10, 11));
    },
  );

  testWidgets('month navigation and year selection retain bounds and marks', (
    tester,
  ) async {
    final repo = _DatesRepository([
      DateTime(2026, 9, 15),
      DateTime(2025, 1, 10),
    ]);
    final harness = await _openCalendar(tester, repo: repo);
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.text('September 2026'), findsOneWidget);
    expect(marker('2026-09-15'), findsOneWidget);
    await tester.tap(find.text('September 2026'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('record-calendar-year')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2025').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('record-calendar-month')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('January').last);
    await tester.tap(find.text('January').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show month'));
    await tester.pumpAndSettle();
    expect(find.text('January 2025'), findsOneWidget);
    expect(marker('2025-01-10'), findsOneWidget);
    await tester.tap(day('2025-01-10'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(harness.chosen, DateTime(2025, 1, 10));
    expect(tester.takeException(), isNull);
  });

  testWidgets('manual entry validates bounds and preserves direct date input', (
    tester,
  ) async {
    final harness = await _openCalendar(
      tester,
      repo: _DatesRepository([]),
      first: DateTime(2026, 10, 10),
    );
    await tester.tap(find.byTooltip('Enter date'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '10/09/2026');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(DailyRecordDatePickerDialog), findsOneWidget);
    expect(harness.chosen, isNull);
    await tester.enterText(find.byType(TextFormField), '10/11/2026');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(harness.chosen, DateTime(2026, 10, 11));
    expect(tester.takeException(), isNull);
  });

  testWidgets('loading marks never blocks selecting a date', (tester) async {
    final repo = _DatesRepository([])..pending = Completer<List<DateTime>>();
    final harness = await _openCalendar(tester, repo: repo, settle: false);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(day('2026-10-24'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(harness.chosen, DateTime(2026, 10, 24));
    repo.pending!.complete([]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed mark loading can retry and refreshed saved days update', (
    tester,
  ) async {
    final repo = _DatesRepository([DateTime(2026, 10, 23)])..failures = 1;
    final harness = await _openCalendar(
      tester,
      repo: repo,
      kind: DailyRecordKind.tray,
    );
    expect(find.text('Saved dates could not load.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(repo.calls, 2);
    expect(repo.requestedKind, DailyRecordKind.tray);
    expect(marker('2026-10-23'), findsOneWidget);
    repo.dates = [DateTime(2026, 10, 24)];
    harness.container.invalidate(
      dailyRecordDatesProvider((pond: pickerPond, kind: DailyRecordKind.tray)),
    );
    await tester.pumpAndSettle();
    expect(marker('2026-10-23'), findsNothing);
    expect(marker('2026-10-24'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(harness.chosen, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'record form theme keeps calendar and month actions usable on a small phone',
    (tester) async {
      final harness = await _openCalendar(
        tester,
        repo: _DatesRepository([DateTime(2026, 9, 15)]),
        theme: RecordFormDesign.theme(AquaTheme.light),
        width: 320,
        height: 568,
        scale: 1.4,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('OK').hitTestable(), findsOneWidget);
      expect(
        tester.getSize(find.widgetWithText(FilledButton, 'OK')).width,
        lessThan(280),
      );

      await tester.tap(find.text('October 2026'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Show month').hitTestable(), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('record-calendar-month')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('September').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('September').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show month'));
      await tester.pumpAndSettle();
      expect(find.text('September 2026'), findsOneWidget);
      await tester.ensureVisible(day('2026-09-15'));
      await tester.tap(day('2026-09-15'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(harness.chosen, DateTime(2026, 9, 15));
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Open calendar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Enter date'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '10/11/2026');
      expect(find.text('OK').hitTestable(), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(harness.chosen, DateTime(2026, 10, 11));
      expect(tester.takeException(), isNull);
    },
  );

  for (final kind in DailyRecordKind.values) {
    testWidgets('${kind.name} calendar fits a narrow phone with larger text', (
      tester,
    ) async {
      await _openCalendar(
        tester,
        repo: _DatesRepository([DateTime(2026, 10, 23)]),
        kind: kind,
        width: 320,
        height: 568,
        scale: 1.4,
      );
      expect(marker('2026-10-23'), findsOneWidget);
      expect(find.text('OK').hitTestable(), findsOneWidget);
      await tester.ensureVisible(day('2026-10-23'));
      await tester.tap(day('2026-10-23'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
