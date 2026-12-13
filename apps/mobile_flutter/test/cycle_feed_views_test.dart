import 'package:aqualedger_mobile/core/data/running_pond_cycle_provider.dart';
import 'fixtures/running_cycle.dart';
import 'dart:async';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show pondsProvider, pondHistoryProvider;
import 'package:aqualedger_mobile/features/farmer/pond_history_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_tables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

PondHistory _history({DateTime? cultureOrigin}) => PondHistory(
  currentCropStartDate: DateTime(2025, 10, 5),
  currentCultureOriginDate: cultureOrigin,
  cropCycles: [
    PondCropHistoryEntry(
      stockingDate: DateTime(2025, 10, 5),
      closedAt: DateTime(2025, 10, 11),
      stockings: const [],
    ),
  ],
  feedEntries: [
    for (final (session, name, quantity) in [
      (1, 'Avanthi 3S', 6.2),
      (1, 'Avanthi 3P', 3.8),
      (2, 'Avanthi 3S', 8.0),
      (3, 'Avanthi 3P', 9.0),
      (4, 'CP 7703-S', 10.0),
      (5, 'Avanthi 3P', 7.0),
      (0, 'Avanthi 3S', 1.5),
    ])
      PondFeedHistoryEntry(
        date: DateTime(2025, 10, 8),
        session: session,
        quantityKg: quantity,
        productName: name,
        label: session == 0 ? 'Daily balance' : null,
        costRupees: quantity * 75,
      ),
  ],
  feedDays: [
    PondFeedDayHistoryEntry(
      date: DateTime(2025, 10, 10),
      feedingTime: null,
      fasting: true,
      notes: '',
    ),
  ],
  applications: const [],
  counts: const [],
);

Future<void> _show(
  WidgetTester tester,
  Widget child, {
  double width = 390,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 844);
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
          child: Padding(padding: const EdgeInsets.all(14), child: child),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Table _table(WidgetTester tester, String mode, String start) => tester
    .widget<Table>(find.byKey(ValueKey('feed-history-$mode-table-$start')));

List<String> _rowText(WidgetTester tester, TableRow row) => [
  for (final cell in row.children)
    ...tester
        .widgetList<Text>(
          find.descendant(of: find.byWidget(cell), matching: find.byType(Text)),
        )
        .map((text) => text.data ?? ''),
];

List<String> _dayText(WidgetTester tester, Table table, String date) => table
    .children
    .map((row) => _rowText(tester, row))
    .singleWhere((texts) => texts.first == date);

Future<void> _selectCompactView(
  WidgetTester tester, {
  required bool detailed,
}) async {
  await tester.tap(find.byKey(const ValueKey('feed-history-view-filter')));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(
      ValueKey(
        detailed ? 'feed-history-view-detailed' : 'feed-history-view-general',
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _showHistoryScreen(
  WidgetTester tester, {
  required bool selected,
  double width = 390,
  double scale = 1,
}) async {
  final archive = PondCycleArchive(
    cycle: PondCycle.fromRow({
      'id': 'old-crop',
      'pond_id': 'pond-a',
      'cycle_number': 7,
      'stocking_date': '2025-10-05',
      'closed_at': '2025-10-11',
      'harvest_date': '2025-10-11',
      'total_feed_kg': 45.5,
    }),
    history: _history(),
  );
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pondsProvider.overrideWith((ref) async => const []),
        runningPondCycleProvider.overrideWith(
          (ref, id) async => runningArchive(_history()),
        ),
        pondCyclesProvider.overrideWith((ref, id) async => [archive.cycle]),
        pondCycleHistoryProvider.overrideWith((ref, key) async {
          if (!selected) {
            throw StateError('Legacy history must not load an archive');
          }
          return archive;
        }),
        pondHistoryProvider.overrideWith((ref, id) async {
          if (selected) {
            throw StateError(
              'Selected-cycle history must not load latest data',
            );
          }
          return _history();
        }),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        home: PondHistoryDetailScreen(
          pondId: 'pond-a',
          cycleId: selected ? 'old-crop' : null,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'general view shows products, fasting and weekly product totals',
    (tester) async {
      await _show(tester, PondFeedWeeklyTables(history: _history()));
      final table = _table(tester, 'general', '2025-10-05');
      expect(_rowText(tester, table.children.first), [
        'Date / DOC',
        'Feed Name',
        'Total Feed\n(kg)',
      ]);
      expect(_dayText(tester, table, '08 Oct'), [
        '08 Oct',
        'DOC 3',
        'Avanthi 3S\nAvanthi 3P\nCP 7703-S',
        '45.5',
      ]);
      expect(_dayText(tester, table, '09 Oct').sublist(2), ['—', '—']);
      expect(_dayText(tester, table, '10 Oct').sublist(2), ['Fasting', '0']);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('feed-history-week-total-2025-10-05')),
          matching: find.text('45.5 kg'),
        ),
        findsOneWidget,
      );
      expect(find.text('Price'), findsNothing);
      expect(find.text('Feed 5'), findsNothing);
      expect(find.text('DOC 0'), findsOneWidget);
      final summary = find.byKey(
        const ValueKey('feed-history-product-totals-2025-10-05'),
      );
      final first = find.descendant(
        of: summary,
        matching: find.text('Avanthi 3S'),
      );
      final second = find.descendant(
        of: summary,
        matching: find.text('Avanthi 3P'),
      );
      final third = find.descendant(
        of: summary,
        matching: find.text('CP 7703-S'),
      );
      expect(first, findsOneWidget);
      expect(second, findsOneWidget);
      expect(third, findsOneWidget);
      expect(
        tester.getTopLeft(first).dy,
        lessThan(tester.getTopLeft(second).dy),
      );
      expect(tester.getTopLeft(second).dx, tester.getTopLeft(first).dx);
      expect(
        tester.getTopLeft(third).dy,
        greaterThan(tester.getTopLeft(first).dy),
      );
      expect(tester.getTopLeft(third).dx, tester.getTopLeft(first).dx);
      final summaryTable = tester.widget<Table>(
        find.descendant(of: summary, matching: find.byType(Table)),
      );
      expect(
        summaryTable.children.map((row) => _rowText(tester, row)).toList(),
        [
          ['Feed type', 'Total feed (kg)'],
          ['Avanthi 3S', '15.7'],
          ['Avanthi 3P', '19.8'],
          ['CP 7703-S', '10'],
        ],
      );
      final amounts = ['15.7', '19.8', '10']
          .map(
            (value) => find.descendant(of: summary, matching: find.text(value)),
          )
          .toList();
      expect(
        tester.getBottomRight(amounts[0]).dx,
        tester.getBottomRight(amounts[1]).dx,
      );
      expect(
        tester.getBottomRight(amounts[1]).dx,
        tester.getBottomRight(amounts[2]).dx,
      );
      expect(tester.getSize(summary).height, lessThan(150));
      final weeklyAmount = find.descendant(
        of: find.byKey(const ValueKey('feed-history-week-total-2025-10-05')),
        matching: find.text('45.5 kg'),
      );
      expect(
        tester.getBottomRight(weeklyAmount).dx,
        closeTo(tester.getBottomRight(amounts.first).dx, .01),
      );
      expect(
        tester.getBottomRight(summary).dy,
        lessThanOrEqualTo(
          tester
              .getTopLeft(
                find.byKey(
                  const ValueKey('feed-history-week-total-2025-10-05'),
                ),
              )
              .dy,
        ),
      );
      expect(find.text('Feed summary'), findsNothing);
      final heading = find.byKey(
        const ValueKey('feed-history-week-heading-2025-10-05'),
      );
      final card = find.byKey(
        const ValueKey('feed-history-week-table-card-2025-10-05'),
      );
      expect(
        find.descendant(of: card, matching: find.text('Week 1')),
        findsNothing,
      );
      expect(
        tester.getBottomRight(heading).dy,
        lessThanOrEqualTo(tester.getTopLeft(card).dy),
      );
      expect(
        (table.children.first.decoration as BoxDecoration).color,
        AquaColors.informationSoft,
      );
      expect(
        table.children.skip(1).every((row) => row.decoration == null),
        isTrue,
      );
      final footer = tester.widget<Container>(
        find.byKey(const ValueKey('feed-history-week-total-2025-10-05')),
      );
      expect((footer.decoration as BoxDecoration).color, Colors.white);

      expect(tester.takeException(), isNull);
    },
  );

  for (final scale in [1.0, 1.5]) {
    testWidgets(
      'one or two feed names share row height; three expand at ${scale}x text',
      (tester) async {
        final base = _history();
        final history = PondHistory(
          currentCropStartDate: base.currentCropStartDate,
          cropCycles: base.cropCycles,
          feedEntries: [
            for (var count = 1; count <= 3; count++)
              for (var product = 1; product <= count; product++)
                PondFeedHistoryEntry(
                  date: DateTime(2025, 10, 7 + count),
                  session: product,
                  quantityKg: 1,
                  productName: 'CP$product',
                ),
          ],
          applications: const [],
          counts: const [],
        );
        await _show(
          tester,
          PondFeedWeeklyTables(history: history, compactLayout: true),
          scale: scale,
          width: 360,
        );
        final table = _table(tester, 'general', '2025-10-05');
        double height(String date) {
          final row = table.children.singleWhere(
            (row) => _rowText(tester, row).first == date,
          );
          return tester.getSize(find.byWidget(row.children[1])).height;
        }

        expect(height('08 Oct'), closeTo(height('09 Oct'), .01));
        expect(height('10 Oct'), greaterThan(height('09 Oct')));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'detailed totals include mixtures, Feed 5 and balance exactly once',
    (tester) async {
      await _show(tester, PondFeedWeeklyTables(history: _history()));
      await tester.tap(
        find.byKey(const ValueKey('feed-history-view-detailed')),
      );
      await tester.pumpAndSettle();
      final table = _table(tester, 'detailed', '2025-10-05');
      expect(_rowText(tester, table.children.first), [
        'Date / DOC',
        'Feed 1',
        'Feed 2',
        'Feed 3',
        'Feed 4',
        'Total Feed\n(kg)',
      ]);
      expect(_dayText(tester, table, '08 Oct'), [
        '08 Oct',
        'DOC 3',
        '10',
        '8',
        '9',
        '10',
        '45.5',
      ]);
      expect(_dayText(tester, table, '10 Oct').last, '0');
      expect(_dayText(tester, table, '09 Oct').last, '—');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('feed-history-week-total-2025-10-05')),
          matching: find.text('45.5 kg'),
        ),
        findsOneWidget,
      );
      expect(find.text('Avanthi 3S'), findsOneWidget);
      expect(find.text('Feed 5'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('feed-history-view-general')));
      await tester.pumpAndSettle();
      expect(
        _table(tester, 'general', '2025-10-05').children.first.children,
        hasLength(3),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('nursery origin affects DOC without moving weekly boundaries', (
    tester,
  ) async {
    await _show(
      tester,
      PondFeedWeeklyTables(
        history: _history(cultureOrigin: DateTime(2025, 9, 21)),
      ),
    );
    final table = _table(tester, 'general', '2025-10-05');
    expect(table.children, hasLength(8));
    expect(_dayText(tester, table, '05 Oct').sublist(0, 2), [
      '05 Oct',
      'DOC 14',
    ]);
    expect(_dayText(tester, table, '08 Oct')[1], 'DOC 17');
    expect(find.text('Week 1'), findsOneWidget);
    expect(find.text('21 Sep'), findsNothing);
  });

  testWidgets(
    'missing product names stay explicit and week totals stay separate',
    (tester) async {
      final history = PondHistory(
        cropCycles: [
          PondCropHistoryEntry(
            stockingDate: DateTime(2025, 10, 11),
            closedAt: DateTime(2025, 10, 12),
            stockings: const [],
          ),
        ],
        feedEntries: [
          PondFeedHistoryEntry(
            date: DateTime(2025, 10, 11),
            session: 1,
            quantityKg: 2,
          ),
          PondFeedHistoryEntry(
            date: DateTime(2025, 10, 12),
            session: 5,
            quantityKg: 3,
          ),
        ],
        applications: const [],
        counts: const [],
      );
      await _show(tester, PondFeedWeeklyTables(history: history));
      expect(find.text('2 kg'), findsOneWidget);
      expect(find.text('3 kg'), findsOneWidget);
      expect(find.text('Not recorded'), findsNWidgets(4));
      expect(find.text('Avanthi'), findsNothing);
      expect(_table(tester, 'general', '2025-10-11').children, hasLength(2));
      expect(_table(tester, 'general', '2025-10-12').children, hasLength(2));
      expect(find.text('DOC 0'), findsOneWidget);
      expect(find.text('DOC 1'), findsOneWidget);
    },
  );

  testWidgets(
    'legacy records without a stocking date do not invent culture age',
    (tester) async {
      await _show(
        tester,
        PondFeedWeeklyTables(
          history: PondHistory(
            feedEntries: [
              PondFeedHistoryEntry(
                date: DateTime(2025, 10, 8),
                session: 1,
                quantityKg: 6,
                productName: 'Avanthi 3S',
              ),
            ],
            applications: const [],
            counts: const [],
          ),
        ),
      );
      expect(find.text('DOC —'), findsOneWidget);
      expect(find.text('DOC 0'), findsNothing);
      expect(find.text('6 kg'), findsOneWidget);
    },
  );

  testWidgets(
    'both views fit narrow phones with larger text and long product names',
    (tester) async {
      final base = _history();
      final history = PondHistory(
        currentCropStartDate: base.currentCropStartDate,
        cropCycles: base.cropCycles,
        feedEntries: [
          for (final entry in base.feedEntries)
            PondFeedHistoryEntry(
              date: entry.date,
              session: entry.session,
              quantityKg: entry.quantityKg,
              productName:
                  '${entry.productName} a long farmer-entered product name',
            ),
        ],
        applications: const [],
        counts: const [],
      );
      await _show(
        tester,
        PondFeedWeeklyTables(history: history),
        width: 360,
        scale: 1.5,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.byKey(const ValueKey('feed-history-view-detailed')),
      );
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(
          const PageStorageKey('feed-history-detailed-scroll-2025-10-05'),
        ),
        const Offset(-800, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(
        find.textContaining('CP 7703-S a long farmer-entered product name'),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'direct and selected-cycle history share the compact right-side filter',
    (tester) async {
      await _showHistoryScreen(tester, selected: true);
      final filter = find.byKey(const ValueKey('feed-history-view-filter'));
      expect(filter, findsOneWidget);
      expect(find.text('General View'), findsNothing);
      expect(find.text('Detailed View'), findsNothing);
      expect(
        find.byKey(const ValueKey('feed-history-general-table-2025-10-05')),
        findsOneWidget,
      );
      final filterRect = tester.getRect(filter);
      expect(filterRect.right, lessThanOrEqualTo(376));
      expect(filterRect.left, greaterThan(180));
      expect(filterRect.width, lessThanOrEqualTo(180));
      await _selectCompactView(tester, detailed: true);
      expect(
        find.byKey(const ValueKey('feed-history-detailed-table-2025-10-05')),
        findsOneWidget,
      );
      expect(find.text('General View'), findsNothing);
      expect(find.text('Detailed View'), findsNothing);
      await _selectCompactView(tester, detailed: false);
      expect(
        find.byKey(const ValueKey('feed-history-general-table-2025-10-05')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await _showHistoryScreen(tester, selected: false);
      expect(
        find.byKey(const ValueKey('feed-history-view-filter')),
        findsOneWidget,
      );
      expect(find.text('General View'), findsNothing);
      expect(find.text('Detailed View'), findsNothing);
      await _selectCompactView(tester, detailed: true);
      final table = find.byKey(
        const ValueKey('feed-history-detailed-table-2025-10-05'),
      );
      final horizontal = tester
          .widgetList<SingleChildScrollView>(
            find.ancestor(
              of: table,
              matching: find.byType(SingleChildScrollView),
            ),
          )
          .where((view) => view.scrollDirection == Axis.horizontal);
      expect(horizontal, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final (width, scale) in [
    (390.0, 1.0),
    (320.0, 1.0),
    (360.0, 1.5),
    (320.0, 1.5),
  ]) {
    testWidgets(
      'compact tables fit ${width}px at ${scale}x text without sideways scrolling',
      (tester) async {
        await _showHistoryScreen(
          tester,
          selected: true,
          width: width,
          scale: scale,
        );
        for (final detailed in [false, true]) {
          if (detailed) await _selectCompactView(tester, detailed: true);
          final mode = detailed ? 'detailed' : 'general';
          final tableFinder = find.byKey(
            ValueKey('feed-history-$mode-table-2025-10-05'),
          );
          final table = tester.widget<Table>(tableFinder);
          expect(table.children.first.children, hasLength(detailed ? 6 : 3));
          final rect = tester.getRect(tableFinder);
          expect(rect.left, greaterThanOrEqualTo(14));
          expect(rect.right, lessThanOrEqualTo(width - 14));
          for (final cell in table.children.first.children) {
            final cellRect = tester.getRect(find.byWidget(cell));
            expect(cellRect.left, greaterThanOrEqualTo(rect.left - .01));
            expect(cellRect.right, lessThanOrEqualTo(rect.right + .01));
          }
          expect(_dayText(tester, table, '08 Oct').last, '45.5');
          final week = find.byKey(
            const ValueKey('feed-history-week-2025-10-05'),
          );
          final horizontals = tester
              .widgetList<SingleChildScrollView>(
                find.descendant(
                  of: week,
                  matching: find.byType(SingleChildScrollView),
                ),
              )
              .where((view) => view.scrollDirection == Axis.horizontal);
          expect(horizontals, isEmpty);
          expect(tester.takeException(), isNull);
        }
        await tester.ensureVisible(find.text('CP 7703-S'));
        await tester.pumpAndSettle();
        final first = find.text('Avanthi 3S');
        final second = find.text('Avanthi 3P');
        final third = find.text('CP 7703-S');
        expect(
          tester.getTopLeft(first).dy,
          lessThan(tester.getTopLeft(second).dy),
        );
        expect(
          tester.getTopLeft(third).dy,
          greaterThan(tester.getTopLeft(first).dy),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('selected-cycle refresh preserves the chosen Detailed View', (
    tester,
  ) async {
    final archive = PondCycleArchive(
      cycle: PondCycle.fromRow({
        'id': 'old-crop',
        'pond_id': 'pond-a',
        'cycle_number': 7,
        'stocking_date': '2025-10-05',
        'closed_at': '2025-10-11',
        'harvest_date': '2025-10-11',
        'total_feed_kg': 45.5,
      }),
      history: _history(),
    );
    final reload = Completer<PondCycleArchive>();
    var loads = 0;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith((ref) async => const []),
          pondCyclesProvider.overrideWith((ref, id) async => [archive.cycle]),
          pondCycleHistoryProvider.overrideWith((ref, key) async {
            expect(key, (pondId: 'pond-a', cycleId: 'old-crop'));
            loads++;
            return loads == 1 ? archive : reload.future;
          }),
          pondHistoryProvider.overrideWith(
            (ref, pondId) async =>
                throw StateError('Latest-cycle data must not be loaded'),
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const PondHistoryDetailScreen(
            pondId: 'pond-a',
            cycleId: 'old-crop',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _selectCompactView(tester, detailed: true);
    expect(
      find.byKey(const ValueKey('feed-history-detailed-table-2025-10-05')),
      findsOneWidget,
    );
    final refresh = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator).first)
        .onRefresh();
    await tester.pump();
    expect(loads, 2);
    expect(find.byType(PondFeedWeeklyTables), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    reload.complete(archive);
    await refresh;
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('feed-history-detailed-table-2025-10-05')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('feed-history-general-table-2025-10-05')),
      findsNothing,
    );
    expect(find.text('Pond · Cycle 1 · 2025'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('feed-history-week-total-2025-10-05')),
        matching: find.text('45.5 kg'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'feed view choices survive remounts and stay separate from scroll offsets',
    (tester) async {
      final bucket = PageStorageBucket();
      const listKey = PageStorageKey('feed-view-shared-scroll');
      Widget host(String? id) => MaterialApp(
        theme: AquaTheme.light,
        home: Scaffold(
          body: PageStorage(
            bucket: bucket,
            child: id == null
                ? const SizedBox()
                : ListView(
                    key: listKey,
                    children: [
                      PondFeedWeeklyTables(
                        history: _history(),
                        viewStorageId: id,
                      ),
                      const SizedBox(height: 800),
                    ],
                  ),
          ),
        ),
      );
      ScrollPosition position() => tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byKey(listKey),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(host('pond-a:old-crop'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('feed-history-view-detailed')),
      );
      await tester.pumpAndSettle();
      position().jumpTo(96);
      await tester.pumpAndSettle();
      expect(position().pixels, 96);

      await tester.pumpWidget(host(null));
      await tester.pumpAndSettle();
      await tester.pumpWidget(host('pond-a:old-crop'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('feed-history-detailed-table-2025-10-05')),
        findsOneWidget,
      );
      expect(position().pixels, 96);

      await tester.pumpWidget(host('pond-b:old-crop'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('feed-history-general-table-2025-10-05')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('feed-history-detailed-table-2025-10-05')),
        findsNothing,
      );
      expect(position().pixels, 96);

      await tester.pumpWidget(host('pond-a:old-crop'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('feed-history-detailed-table-2025-10-05')),
        findsOneWidget,
      );
      expect(position().pixels, 96);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'selected-cycle screen starts with its saved total and compact transfers',
    (tester) async {
      final archive = PondCycleArchive(
        cycle: PondCycle.fromRow({
          'id': 'old-crop',
          'pond_id': 'pond-a',
          'cycle_number': 7,
          'stocking_date': '2025-10-05',
          'closed_at': '2025-10-11',
          'harvest_date': '2025-10-11',
          'total_feed_kg': 65.5,
          'previous_feed_kg': 10,
        }),
        history: PondHistory(
          currentCropStartDate: _history().currentCropStartDate,
          cropCycles: _history().cropCycles,
          feedEntries: _history().feedEntries,
          applications: const [],
          counts: const [],
          feedTransfers: [
            PondFeedTransferHistoryEntry(
              date: DateTime(2025, 10, 6),
              otherPondName: 'Nursery',
              incoming: true,
              feedKg: 12,
            ),
            PondFeedTransferHistoryEntry(
              date: DateTime(2025, 10, 8),
              otherPondName: 'Pond B',
              incoming: false,
              feedKg: 2,
            ),
          ],
        ),
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondsProvider.overrideWith((ref) async => const []),
            pondCyclesProvider.overrideWith((ref, id) async => [archive.cycle]),
            pondCycleHistoryProvider((
              pondId: 'pond-a',
              cycleId: 'old-crop',
            )).overrideWith((ref) async => archive),
            pondHistoryProvider.overrideWith(
              (ref, pondId) async =>
                  throw StateError('Latest-cycle data must not be loaded'),
            ),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const PondHistoryDetailScreen(
              pondId: 'pond-a',
              cycleId: 'old-crop',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final summary = find.byKey(const ValueKey('cycle-feed-total-summary'));
      expect(
        find.descendant(of: summary, matching: find.text('Total Feed Used')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summary, matching: find.text('65.5 kg')),
        findsOneWidget,
      );
      expect(find.text('Previous feed'), findsOneWidget);
      final amount = find.byKey(const ValueKey('feed-history-total-value'));
      expect(
        tester.getBottomRight(amount).dx,
        closeTo(tester.getBottomRight(summary).dx - 13, .01),
      );
      expect(
        (tester.widget<Container>(summary).decoration as BoxDecoration).color,
        Colors.white,
      );
      expect(
        find.descendant(of: summary, matching: find.text('45.5 kg')),
        findsOneWidget,
      );

      expect(find.text('Transferred from Nursery'), findsOneWidget);
      expect(find.text('Feed recorded in pond'), findsOneWidget);
      expect(find.text('Feed shifted out'), findsOneWidget);
      expect(find.text('Records saved for this cycle'), findsNothing);
      expect(find.text('Feed entries'), findsNothing);
      expect(find.textContaining('weekly tables below'), findsNothing);
      expect(
        tester.getTopLeft(summary).dy,
        lessThan(
          tester
              .getTopLeft(
                find.byKey(const ValueKey('feed-history-view-filter')),
              )
              .dy,
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
