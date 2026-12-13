import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_tables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PondHistory _history({
  List<PondVibrioHistoryEntry>? reports,
  DateTime? origin,
  bool legacy = false,
}) => PondHistory(
  feedEntries: const [],
  applications: const [],
  counts: const [],
  vibrioReports: reports ?? _reports(),
  currentCropStartDate: legacy ? null : DateTime(2025, 7, 5),
  currentCultureOriginDate: origin,
  cropCycles: legacy
      ? []
      : [
          PondCropHistoryEntry(
            stockingDate: DateTime(2025, 7, 5),
            closedAt: DateTime(2025, 10, 18),
            stockings: const [],
          ),
        ],
);

List<PondVibrioHistoryEntry> _reports() => [
  PondVibrioHistoryEntry(
    date: DateTime(2025, 10, 14),
    yellowColonies: 10,
    greenColonies: 5,
    totalVibrioCount: 15,
    totalBacteriaCount: 200,
    notes: 'Legacy plate count',
  ),
  PondVibrioHistoryEntry(
    date: DateTime(2025, 10, 18),
    yellowColonies: 0,
    greenColonies: .2,
    totalVibrioCount: .2,
    totalBacteriaCount: null,
    notes: '',
  ),
  PondVibrioHistoryEntry(
    date: DateTime(2025, 10, 18),
    yellowColonies: 3,
    greenColonies: 2,
    totalVibrioCount: 5,
    totalBacteriaCount: 0,
    notes: 'Second report',
  ),
];

Future<void> _show(
  WidgetTester tester,
  PondHistory history, {
  double width = 390,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 1200);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: AquaTheme.light,
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: PondMicrobiologyMatrix(history: history),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _key(String key) => find.byKey(ValueKey('microbiology-history-$key'));
Finder _value(String key, String value) =>
    find.descendant(of: _key(key), matching: find.text(value));

void main() {
  testWidgets('parameter matrix keeps dates, DOC and duplicate reports', (
    tester,
  ) async {
    await _show(tester, _history());
    expect(find.text('Parameter'), findsOneWidget);
    expect(find.text('18 Oct 25\nDOC 105'), findsOneWidget);
    expect(find.text('18 Oct 25 (2)\nDOC 105'), findsOneWidget);
    expect(find.text('14 Oct 25\nDOC 101'), findsOneWidget);
    expect(find.text('Yellow colonies\nCFU/ml'), findsOneWidget);
    expect(find.text('Green colonies\nCFU/ml'), findsOneWidget);
    expect(find.text('Total Vibrio\nCFU/ml'), findsOneWidget);
    expect(find.text('Total bacteria\nCFU/ml'), findsOneWidget);
    expect(_value('reading-0-yellow_colonies', '0'), findsOneWidget);
    expect(_value('reading-0-total_vibrio', '0.2'), findsOneWidget);
    expect(_value('reading-2-yellow_colonies', '10'), findsOneWidget);
    expect(
      tester.getRect(_key('reading-0-yellow_colonies')).top,
      greaterThan(tester.getRect(_key('report-0')).top),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('zero bacteria differs from missing and legacy notes remain', (
    tester,
  ) async {
    await _show(tester, _history());
    expect(_value('reading-0-total_bacteria', '—'), findsOneWidget);
    expect(_value('reading-1-total_bacteria', '0'), findsOneWidget);
    expect(_value('reading-2-total_bacteria', '200'), findsOneWidget);
    await tester.tap(find.text('Report notes'));
    await tester.pumpAndSettle();
    expect(find.text('18 Oct 25 (2): Second report'), findsOneWidget);
    expect(find.text('14 Oct 25: Legacy plate count'), findsOneWidget);
  });

  testWidgets('unused bacteria row is omitted and unknown DOC stays unknown', (
    tester,
  ) async {
    await _show(tester, _history(reports: [_reports()[1]], legacy: true));
    expect(find.textContaining('Total bacteria'), findsNothing);
    expect(find.text('18 Oct 25\nDOC —'), findsOneWidget);
    expect(find.textContaining('DOC 0'), findsNothing);
    expect(find.text('Report notes'), findsNothing);
    expect(find.text('Swipe to compare more report dates'), findsNothing);
  });

  testWidgets('nursery reports continue the original culture DOC', (
    tester,
  ) async {
    await _show(tester, _history(origin: DateTime(2025, 6, 21)));
    expect(find.text('18 Oct 25\nDOC 119'), findsOneWidget);
    expect(find.text('14 Oct 25\nDOC 115'), findsOneWidget);
  });

  for (final (width, scale) in [(390.0, 1.0), (360.0, 1.0), (320.0, 1.5)]) {
    testWidgets('aligned frozen parameters at ${width}px and ${scale}x', (
      tester,
    ) async {
      await _show(tester, _history(), width: width, scale: scale);
      final parameter = _key('parameter-total_bacteria');
      final labelRect = tester.getRect(parameter);
      for (var report = 0; report < 3; report++) {
        final readingRect = tester.getRect(
          _key('reading-$report-total_bacteria'),
        );
        expect(readingRect.top, closeTo(labelRect.top, .01));
        expect(readingRect.bottom, closeTo(labelRect.bottom, .01));
      }
      final scroll = find.byKey(
        const PageStorageKey('microbiology-history-dates'),
      );
      await tester.drag(scroll, const Offset(-800, 0));
      await tester.pumpAndSettle();
      expect(tester.getRect(parameter).left, closeTo(labelRect.left, .01));
      expect(
        tester.getRect(_key('report-2')).right,
        lessThanOrEqualTo(width - 14),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('no microbiology reports has a clear empty state', (
    tester,
  ) async {
    await _show(tester, _history(reports: []));
    expect(find.text('No microbiology reports yet.'), findsOneWidget);
    expect(find.text('Parameter'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
