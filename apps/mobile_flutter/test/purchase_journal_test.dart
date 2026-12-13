import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_purchase_history_provider.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/features/farmer/store_stock_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

StoreStockAddition purchase(
  String id, {
  String name = 'Avanti · No. 5',
  String category = 'Feed',
  double quantity = 80,
  String unit = 'kg',
  double? cost = 5600,
  String? date = '2026-10-28',
  String? recordedAt = '2026-10-29T23:45:00Z',
  String? actor = 'Ravi',
  String? role = 'MANAGER',
  double? before = 200,
  double? after = 280,
  double? packageWeight = 20,
  String? packageUnit = 'bags',
  double? enteredQuantity,
  String? enteredUnit,
}) => StoreStockAddition({
  'id': id,
  'name': name,
  'category': category,
  'quantity': quantity,
  'unit': unit,
  'purchase_quantity':
      enteredQuantity ??
      (unit == 'kg' && packageWeight != null
          ? quantity / packageWeight
          : quantity),
  'purchase_unit':
      enteredUnit ??
      (unit == 'kg' && packageWeight != null ? packageUnit : unit),
  'total_cost': ?cost,
  'record_date': ?date,
  'received_at': ?recordedAt,
  'actor_name': ?actor,
  'actor_role': ?role,
  'previous_quantity': ?before,
  'quantity_after': ?after,
  'package_weight': ?packageWeight,
  'package_unit': ?packageUnit,
});

List<StoreStockAddition> journalPurchases() => [
  purchase('feed-first'),
  purchase(
    'feed-second',
    quantity: 50,
    cost: 3750,
    recordedAt: '2026-10-28T09:00:00Z',
    actor: 'Kumar',
    role: 'OWNER',
    before: 280,
    after: 330,
    packageWeight: 25,
  ),
  purchase(
    'liquid',
    name: 'Liquid mineral',
    category: 'Minerals',
    quantity: 8,
    unit: 'L',
    cost: 1600,
    before: 2,
    after: 10,
    packageWeight: 1,
    packageUnit: 'bottles',
  ),
  purchase(
    'missing-cost',
    name: 'Mineral mix',
    category: 'Minerals',
    quantity: 2,
    unit: 'L',
    cost: null,
    date: '2026-10-27',
    packageWeight: null,
  ),
  purchase(
    'free',
    name: 'Starter feed',
    quantity: 25,
    cost: 0,
    date: '2026-10-27',
    packageWeight: 25,
  ),
  purchase(
    'legacy',
    name: 'Legacy supplement',
    category: 'Supplements',
    quantity: 5,
    unit: 'L',
    cost: null,
    date: null,
    recordedAt: null,
    actor: null,
    role: null,
    before: null,
    after: null,
    packageWeight: null,
    packageUnit: null,
  ),
];

Finder keyed(String value) => find.byKey(ValueKey(value));
Finder receipt(String id) => keyed('purchase-row-$id');
Finder get detailSheet => keyed('purchase-detail-sheet');
Finder get pageScroll => find
    .byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    )
    .first;

String textAt(WidgetTester tester, String key) =>
    tester.widget<Text>(keyed(key)).data!;

Future<void> pumpJournal(
  WidgetTester tester, {
  List<StoreStockAddition>? rows,
  double width = 390,
  double height = 844,
  double textScale = 1,
  bool boldText = false,
  GlobalKey? boundary,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        storePlPurchaseHistoryProvider('farm').overrideWith((ref) async => []),
        // These ledger/detail tests exercise read-only history. Editing has its
        // own repository-backed flow tests and must not load account storage.
        storeAccessProvider('farm').overrideWith(
          (ref) async => const StoreAccess(canAdd: false, canRemove: false),
        ),
        storeStockHistoryProvider(
          'farm',
        ).overrideWith((ref) async => rows ?? journalPurchases()),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              boldText: boldText,
            ),
            child: child!,
          ),
          home: const StoreStockHistoryScreen(
            farm: FarmChoice('farm', 'Bluewater Farm'),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(finder, 180, scrollable: pageScroll);
  } else {
    await tester.ensureVisible(finder);
  }
  await tester.pumpAndSettle();
}

Future<void> top(WidgetTester tester) async {
  await tester.drag(pageScroll, const Offset(0, 4000));
  await tester.pumpAndSettle();
}

Future<void> loadLedgerTypeface(WidgetTester tester) async {
  await tester.runAsync(() async {
    final fonts = FontLoader('Noto Sans');
    for (final weight in ['Regular', 'Bold']) {
      fonts.addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '../../preview/purchase-history-designs/NotoSans-$weight.ttf',
            ).readAsBytes(),
          ),
        ),
      );
    }
    await fonts.load();
  });
}

Future<void> openDates(WidgetTester tester) async {
  await reveal(tester, keyed('purchase-date-picker'));
  await tester.tap(keyed('purchase-date-picker'));
  await tester.pumpAndSettle();
  await tester.tap(keyed('purchase-period-customDate'));
  await tester.pumpAndSettle();
}

Future<void> chooseDay(WidgetTester tester, String date) async {
  await openDates(tester);
  await tester.tap(keyed('purchase-date-$date'));
  await tester.pumpAndSettle();
}

Future<void> chooseCategory(WidgetTester tester, String category) async {
  await reveal(tester, keyed('purchase-category-picker'));
  await tester.tap(keyed('purchase-category-picker'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(keyed('purchase-category-$category'));
  await tester.tap(keyed('purchase-category-$category'));
  await tester.pumpAndSettle();
}

void expectNoPurchaseSummary() {
  for (final key in [
    'purchase-journal-summary',
    'purchase-journal-total',
    'purchase-journal-count',
  ]) {
    expect(keyed(key), findsNothing);
  }
  expect(find.text('Purchase value'), findsNothing);
  expect(find.text('Known purchase value'), findsNothing);
}

void main() {
  testWidgets('stock change shows available stock before this purchase', (
    tester,
  ) async {
    await pumpJournal(
      tester,
      rows: [
        purchase('restock', quantity: 50, before: 20, after: 70),
        purchase(
          'original',
          quantity: 100,
          before: 0,
          after: 100,
          recordedAt: '2026-10-28T09:00:00Z',
        ),
      ],
    );
    await tester.tap(receipt('restock'));
    await tester.pumpAndSettle();
    final detailScroll = find.descendant(
      of: detailSheet,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Available before'),
      180,
      scrollable: detailScroll,
    );
    for (final amount in ['20 kg', '50 kg', '70 kg']) {
      expect(
        find.descendant(of: detailSheet, matching: find.text(amount)),
        findsOneWidget,
      );
    }
    for (final amount in ['100 kg', '150 kg']) {
      expect(
        find.descendant(of: detailSheet, matching: find.text(amount)),
        findsNothing,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'day cards contain their heading, aligned purchases and subtotal',
    (tester) async {
      await loadLedgerTypeface(tester);
      await pumpJournal(tester);
      expectNoPurchaseSummary();
      final date = keyed('purchase-heading-2026-10-28');
      final table = keyed('purchase-ledger-table-2026-10-28');
      final header = keyed('purchase-ledger-header-2026-10-28');
      expect(date, findsOneWidget);
      expect(table, findsOneWidget);
      expect(header, findsOneWidget);
      final dateStyle = tester.widget<Text>(date).style!;
      expect(dateStyle.fontSize, 15);
      expect(dateStyle.fontWeight, FontWeight.w700);
      expect(find.descendant(of: table, matching: date), findsOneWidget);
      expect(tester.getRect(date).top, greaterThan(tester.getRect(table).top));
      expect(tester.getRect(date).bottom, lessThan(tester.getRect(header).top));
      final headerFill =
          tester.widget<Container>(header).decoration! as BoxDecoration;
      expect(headerFill.color, AquaColors.surface);
      expect(
        tester.getSize(receipt('feed-first')).height,
        inInclusiveRange(52, 58),
      );
      final headerLabels = [
        for (final label in ['Product', 'Quantity', 'Amount'])
          find.descendant(of: header, matching: find.text(label)),
      ];
      for (final label in headerLabels) {
        expect(label, findsOneWidget);
        final text = tester.widget<Text>(label);
        final color =
            text.style?.color ??
            DefaultTextStyle.of(tester.element(label)).style.color!;
        final contrast =
            (headerFill.color!.computeLuminance() + .05) /
            (color.computeLuminance() + .05);
        expect(contrast, greaterThanOrEqualTo(4.5));
      }
      expect(
        tester.getCenter(headerLabels[0]).dx,
        lessThan(tester.getCenter(headerLabels[1]).dx),
      );
      expect(
        tester.getCenter(headerLabels[1]).dx,
        lessThan(tester.getCenter(headerLabels[2]).dx),
      );
      expect(
        find.descendant(of: receipt('feed-first'), matching: find.text('Feed')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: receipt('feed-first'),
          matching: find.text('80 kg'),
        ),
        findsOneWidget,
      );
      await reveal(tester, keyed('purchase-day-total-2026-10-28'));
      expect(textAt(tester, 'purchase-day-total-2026-10-28'), '₹10,950.00');
      expect(
        tester.getRect(keyed('purchase-day-total-2026-10-28')).top,
        greaterThanOrEqualTo(tester.getRect(receipt('liquid')).bottom),
      );
      await reveal(tester, keyed('purchase-day-total-2026-10-27'));
      expect(textAt(tester, 'purchase-day-total-2026-10-27'), 'Known ₹0.00');
      await reveal(tester, keyed('purchase-day-total-unknown'));
      expect(textAt(tester, 'purchase-day-total-unknown'), '—');

      await top(tester);
      await chooseCategory(tester, 'Minerals');
      expectNoPurchaseSummary();
      expect(receipt('liquid'), findsOneWidget);
      expect(receipt('missing-cost'), findsOneWidget);
      expect(receipt('feed-first'), findsNothing);
      expect(textAt(tester, 'purchase-day-total-2026-10-28'), '₹1,600.00');
      expect(textAt(tester, 'purchase-day-total-2026-10-27'), '—');
      await chooseDay(tester, '2026-10-28');
      expectNoPurchaseSummary();
      expect(textAt(tester, 'purchase-day-total-2026-10-28'), '₹1,600.00');
      expect(receipt('liquid'), findsOneWidget);
      expect(receipt('missing-cost'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'search, category and date combine without resetting each other',
    (tester) async {
      await pumpJournal(tester);
      await chooseCategory(tester, 'Feed');
      await tester.enterText(keyed('stock-history-search'), 'Avanti');
      await tester.pumpAndSettle();
      await chooseDay(tester, '2026-10-28');
      expectNoPurchaseSummary();
      expect(textAt(tester, 'purchase-day-total-2026-10-28'), '₹9,350.00');
      expect(receipt('feed-first'), findsOneWidget);
      expect(receipt('feed-second'), findsOneWidget);
      expect(receipt('liquid'), findsNothing);
      expect(receipt('free'), findsNothing);

      // Changing category keeps the chosen date and the entered query.
      await chooseCategory(tester, 'Minerals');
      expect(keyed('purchase-history-empty'), findsOneWidget);
      expect(textAt(tester, 'purchase-selected-date'), 'From 28 Oct 2026');
      expect(
        tester
            .widget<TextField>(keyed('stock-history-search'))
            .controller!
            .text,
        'Avanti',
      );
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expectNoPurchaseSummary();
      expect(textAt(tester, 'purchase-day-total-2026-10-28'), '₹1,600.00');
      expect(receipt('liquid'), findsOneWidget);
      expect(receipt('feed-first'), findsNothing);

      // All dates clears only the date, so both mineral receipts return.
      await openDates(tester);
      expect(keyed('purchase-date-dot-2026-10-27'), findsOneWidget);
      await tester.tap(keyed('purchase-history-all-dates'));
      await tester.pumpAndSettle();
      expect(textAt(tester, 'purchase-selected-date'), 'All dates');
      expectNoPurchaseSummary();
      expect(textAt(tester, 'purchase-day-total-2026-10-28'), '₹1,600.00');
      expect(textAt(tester, 'purchase-day-total-2026-10-27'), '—');
      expect(receipt('liquid'), findsOneWidget);
      expect(receipt('missing-cost'), findsOneWidget);
      expect(receipt('feed-first'), findsNothing);

      await tester.enterText(keyed('stock-history-search'), 'mineral');
      await tester.pumpAndSettle();
      await chooseDay(tester, '2026-10-28');
      await openDates(tester);
      await tester.tap(keyed('purchase-history-all-dates'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(keyed('stock-history-search'))
            .controller!
            .text,
        'mineral',
      );
      expectNoPurchaseSummary();
      expect(receipt('liquid'), findsOneWidget);
      expect(receipt('missing-cost'), findsOneWidget);
      expect(textAt(tester, 'purchase-day-total-2026-10-28'), '₹1,600.00');
      expect(textAt(tester, 'purchase-day-total-2026-10-27'), '—');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a recorded zero is a known price and missing prices stay unknown',
    (tester) async {
      await pumpJournal(tester, rows: [purchase('free', cost: 0)]);
      expectNoPurchaseSummary();
      expect(textAt(tester, 'purchase-day-total-2026-10-28'), '₹0.00');
      expect(
        find.descendant(of: receipt('free'), matching: find.text('₹0.00')),
        findsOneWidget,
      );

      // A new provider tree is necessary because this is another history response.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpJournal(tester, rows: [purchase('unknown', cost: null)]);
      expectNoPurchaseSummary();
      expect(textAt(tester, 'purchase-day-total-2026-10-28'), '—');
      expect(
        find.descendant(of: receipt('unknown'), matching: find.text('—')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: receipt('unknown'), matching: find.text('₹0.00')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'purchase details use the entered units and a compact category menu',
    (tester) async {
      await pumpJournal(
        tester,
        rows: [
          purchase(
            'kg-input',
            quantity: 80,
            cost: 5600,
            enteredQuantity: 80,
            enteredUnit: 'kg',
          ),
          purchase(
            'packet-input',
            name: 'Probiotic',
            category: 'Probiotics',
            quantity: 10,
            cost: 3000,
            packageWeight: 2,
            packageUnit: 'packets',
            enteredQuantity: 5,
            enteredUnit: 'packets',
          ),
        ],
      );
      await tester.tap(keyed('purchase-category-picker'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(keyed('purchase-category-Probiotics'), findsOneWidget);
      await tester.tap(keyed('purchase-category-All'));
      await tester.pumpAndSettle();
      await reveal(tester, receipt('kg-input'));
      await tester.tap(receipt('kg-input'));
      await tester.pumpAndSettle();
      expect(tester.getSize(detailSheet).height, closeTo(844 * .62, 2));
      expect(
        find.descendant(
          of: detailSheet,
          matching: find.text('Purchase details'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('Price per kg')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('₹70.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('80 kg')),
        findsWidgets,
      );
      Navigator.of(tester.element(detailSheet)).pop();
      await tester.pumpAndSettle();
      await reveal(tester, receipt('packet-input'));
      await tester.tap(receipt('packet-input'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: detailSheet,
          matching: find.text('Price per packet'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('₹600.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('5 packets')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'same-product receipts open their own historical purchase details',
    (tester) async {
      await pumpJournal(tester);
      await reveal(tester, receipt('feed-first'));
      expect(
        find.descendant(
          of: receipt('feed-first'),
          matching: find.textContaining('80 kg'),
        ),
        findsOneWidget,
      );
      await tester.tap(receipt('feed-first'));
      await tester.pumpAndSettle();
      expect(detailSheet, findsOneWidget);
      expect(
        find.descendant(of: detailSheet, matching: find.text('₹5,600.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('Ravi')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('Manager')),
        findsNothing,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('200 kg')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('280 kg')),
        findsOneWidget,
      );
      // Chosen purchase date and received-at date deliberately differ.
      expect(
        find.descendant(of: detailSheet, matching: find.text('28 Oct 2026')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: detailSheet,
          matching: find.text('30 Oct 2026 · 5:15 AM IST'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('4 bags')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('₹1,400.00')),
        findsOneWidget,
      );
      Navigator.of(tester.element(detailSheet)).pop();
      await tester.pumpAndSettle();

      await reveal(tester, receipt('feed-second'));
      await tester.tap(receipt('feed-second'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: detailSheet, matching: find.text('₹3,750.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('Kumar')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('330 kg')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('₹1,875.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('2 bags')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailSheet, matching: find.text('Ravi')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('liquid receipts and legacy snapshots retain explicit unknowns', (
    tester,
  ) async {
    await pumpJournal(tester);
    await reveal(tester, receipt('liquid'));
    expect(
      find.descendant(
        of: receipt('liquid'),
        matching: find.textContaining('8 L'),
      ),
      findsOneWidget,
    );
    await tester.tap(receipt('liquid'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: detailSheet, matching: find.text('10 L')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: detailSheet, matching: find.textContaining('kg')),
      findsNothing,
    );
    Navigator.of(tester.element(detailSheet)).pop();
    await tester.pumpAndSettle();

    await reveal(tester, receipt('legacy'));
    await tester.tap(receipt('legacy'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: detailSheet,
        matching: find.text('Name not recorded'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: detailSheet,
        matching: find.text('Role not recorded'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: detailSheet,
        matching: find.text('Date not recorded'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: detailSheet, matching: find.text('—')),
      findsNWidgets(2),
    );
    expect(
      find.descendant(
        of: detailSheet,
        matching: find.byKey(const ValueKey('purchase-legacy-balances')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: detailSheet, matching: find.text('0 L')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  for (final layout in [(320.0, 1.5), (390.0, 2.0)]) {
    testWidgets(
      'ledger, filters and details stay readable at ${layout.$1}px and ${layout.$2}x text',
      (tester) async {
        // Use the app typeface for realistic full-value width measurements.
        await loadLedgerTypeface(tester);
        await pumpJournal(
          tester,
          width: layout.$1,
          textScale: layout.$2,
          boldText: layout.$2 == 2,
          rows: [
            purchase(
              'long',
              name: 'Avanti premium shrimp grower feed · No. 5 large package',
              quantity: 25000,
              cost: 98765432.50,
              actor: 'Ravi Kumar farm purchase manager',
              after: 25200,
            ),
          ],
        );
        expectNoPurchaseSummary();
        expect(tester.takeException(), isNull);
        for (final key in [
          'purchase-date-picker',
          'purchase-category-picker',
        ]) {
          await reveal(tester, keyed(key));
          expect(tester.getRect(keyed(key)).left, greaterThanOrEqualTo(0));
          expect(
            tester.getRect(keyed(key)).right,
            lessThanOrEqualTo(layout.$1),
          );
          expect(tester.getSize(keyed(key)).height, greaterThanOrEqualTo(44));
        }
        await openDates(tester);
        expect(keyed('purchase-date-dot-2026-10-28'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(keyed('purchase-date-2026-10-28'));
        await tester.pumpAndSettle();
        await chooseCategory(tester, 'Feed');
        expect(tester.takeException(), isNull);
        await reveal(tester, receipt('long'));
        expect(
          find.descendant(
            of: receipt('long'),
            matching: find.textContaining('25,000 kg'),
          ),
          findsOneWidget,
        );
        final table = keyed('purchase-ledger-table-2026-10-28');
        final horizontal = find.descendant(
          of: table,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.right,
          ),
        );
        expect(horizontal, findsNothing);
        final amount = find.descendant(
          of: receipt('long'),
          matching: find.text('₹9,87,65,432.50'),
        );
        final amountHeading = find.descendant(
          of: receipt('long'),
          matching: find.text('Amount'),
        );
        expect(amount, findsOneWidget);
        expect(amountHeading, findsOneWidget);
        await reveal(tester, amount);
        final viewport =
            Offset.zero &
            (tester.view.physicalSize / tester.view.devicePixelRatio);
        for (final cell in [amountHeading, amount]) {
          final rect = tester.getRect(cell);
          expect(rect.left, greaterThanOrEqualTo(viewport.left));
          expect(rect.right, lessThanOrEqualTo(viewport.right));
          expect(rect.top, greaterThanOrEqualTo(viewport.top));
          expect(rect.bottom, lessThanOrEqualTo(viewport.bottom));
        }
        await tester.tap(amount);
        await tester.pumpAndSettle();
        expect(detailSheet, findsOneWidget);
        expect(
          find.descendant(
            of: detailSheet,
            matching: find.text('₹9,87,65,432.50'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(
          find.descendant(of: detailSheet, matching: find.text('Stock change')),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.descendant(of: detailSheet, matching: find.text('25,200 kg')),
          findsOneWidget,
        );
      },
    );
  }

  if (Platform.environment['BLUETRACE_CAPTURE_PURCHASE_LEDGER'] == '1') {
    testWidgets('capture actual Compact Groups purchase screens', (
      tester,
    ) async {
      // Keep these illustrative receipts aligned with approved design B.
      // Regression tests above deliberately use separate partial-price data.
      final illustrative = [
        purchase(
          'p1',
          name: 'Avanthi · No. 3',
          quantity: 500,
          cost: 35000,
          recordedAt: '2026-10-28T05:12:00Z',
          actor: 'Ravi Kumar',
          role: 'OWNER',
          before: 200,
          after: 700,
          packageWeight: 25,
        ),
        purchase(
          'p2',
          name: 'Mineral mix',
          category: 'Minerals',
          quantity: 50,
          cost: 4500,
          recordedAt: '2026-10-28T05:05:00Z',
          actor: 'Ravi Kumar',
          role: 'OWNER',
          before: 10,
          after: 60,
          packageWeight: 25,
        ),
        purchase(
          'p3',
          name: 'Pond probiotic',
          category: 'Probiotics',
          quantity: 10,
          cost: 6000,
          recordedAt: '2026-10-28T05:00:00Z',
          actor: 'Ravi Kumar',
          role: 'OWNER',
          before: 2,
          after: 12,
          packageWeight: 1,
          packageUnit: 'packs',
        ),
        purchase(
          'p4',
          name: 'Avanthi · No. 3SP',
          quantity: 250,
          cost: 17500,
          date: '2026-10-25',
          recordedAt: '2026-10-25T03:45:00Z',
          actor: 'Ravi Kumar',
          role: 'OWNER',
          before: 100,
          after: 350,
          packageWeight: 25,
        ),
        purchase(
          'p5',
          name: 'CP · No. 7703-S',
          quantity: 100,
          cost: 7000,
          date: '2026-10-25',
          recordedAt: '2026-10-25T03:40:00Z',
          actor: 'Ravi Kumar',
          role: 'OWNER',
          before: 50,
          after: 150,
          packageWeight: 25,
        ),
        purchase(
          'p6',
          name: 'Pond disinfectant',
          category: 'Chemicals',
          quantity: 20,
          unit: 'L',
          cost: 2800,
          date: '2026-10-20',
          recordedAt: '2026-10-20T05:50:00Z',
          actor: 'Ravi Kumar',
          role: 'OWNER',
          before: 5,
          after: 25,
          packageWeight: null,
          packageUnit: null,
        ),
        purchase(
          'p7',
          name: 'Avanthi · No. 2',
          quantity: 200,
          cost: 14000,
          date: '2026-09-30',
          recordedAt: '2026-09-30T03:15:00Z',
          actor: 'Ravi Kumar',
          role: 'OWNER',
          before: 0,
          after: 200,
          packageWeight: 25,
        ),
      ];
      await loadLedgerTypeface(tester);
      await tester.runAsync(() async {
        final icons = FontLoader('MaterialIcons');
        icons.addFont(
          Future.value(
            ByteData.sublistView(
              await File(
                '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
              ).readAsBytes(),
            ),
          ),
        );
        await icons.load();
      });
      final boundary = GlobalKey();
      Future<void> capture(String name) async {
        final renderBoundary =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        void repaint(RenderObject object) {
          object.markNeedsPaint();
          object.visitChildren(repaint);
        }

        repaint(renderBoundary);
        await tester.pump();
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final picture = await renderBoundary.toImage(pixelRatio: 2);
          final bytes = await picture.toByteData(
            format: ui.ImageByteFormat.png,
          );
          final directory = Directory(
            Platform.environment['BLUETRACE_PURCHASE_CAPTURE_DIR'] ??
                '../../preview/store-purchase-compact',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          picture.dispose();
        });
      }

      await pumpJournal(tester, boundary: boundary, rows: illustrative);
      await capture('phone');
      await reveal(tester, receipt('p1'));
      await tester.tap(receipt('p1'));
      await tester.pumpAndSettle();
      await capture('purchase-details');
      Navigator.of(tester.element(detailSheet)).pop();
      await tester.pumpAndSettle();
      await top(tester);
      await tester.tap(keyed('purchase-category-picker'));
      await tester.pumpAndSettle();
      await capture('category-menu');
      await tester.tap(keyed('purchase-category-Minerals'));
      await tester.pumpAndSettle();
      await chooseDay(tester, '2026-10-28');
      await capture('filtered-ledger');
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpJournal(
        tester,
        boundary: boundary,
        rows: illustrative,
        width: 320,
        textScale: 1.5,
      );
      await capture('large-text-ledger');
      for (final layout in [
        (800.0, 1000.0, 1.0, 'tablet'),
        (844.0, 390.0, 1.0, 'landscape'),
        (320.0, 780.0, 2.0, 'large-text'),
      ]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpJournal(
          tester,
          boundary: boundary,
          rows: illustrative,
          width: layout.$1,
          height: layout.$2,
          textScale: layout.$3,
        );
        await capture(layout.$4);
        expect(tester.takeException(), isNull);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
