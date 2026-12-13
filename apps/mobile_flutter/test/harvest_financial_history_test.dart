import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/cycle_recorded_financials.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_harvest.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

PondHarvestHistoryEntry harvest(
  int day, {
  bool partial = true,
  double? revenue = 400,
  bool excluded = false,
  DateTime? created,
}) => PondHarvestHistoryEntry(
  date: DateTime(2026, 10, day),
  createdAt: created,
  isPartial: partial,
  weightKg: 100,
  countPerKg: 40,
  pricePerKg: revenue == null ? null : revenue / 100,
  totalPriceRupees: revenue,
  buyerName: partial ? null : 'Coastal Seafoods',
  revenueExcludedFromEstimate: excluded,
  notes: '',
);
PondFinancialHistory finances({
  double seed = 0,
  double feed = 0,
  double applications = 0,
  double other = 0,
  double revenue = 0,
  bool? costsComplete,
  bool? revenueComplete,
  List<PondExpenseHistoryEntry> expenses = const [],
}) => PondFinancialHistory(
  seedAndTransportRupees: seed,
  otherManualExpensesRupees: other,
  totalFeedKg: 0,
  totalFeedCostRupees: feed,
  applicationExpensesRupees: applications,
  realizedHarvestRevenueRupees: revenue,
  expenses: expenses,
  costsComplete: costsComplete,
  revenueComplete: revenueComplete,
  countPrices: const {},
);
PondHistory history({
  List<PondHarvestHistoryEntry> harvests = const [],
  PondFinancialHistory? financial,
  List<PondFeedHistoryEntry> feed = const [],
  List<PondApplicationHistoryEntry> applications = const [],
  bool transfers = false,
  DateTime? currentStart,
  DateTime? origin,
  List<PondCropHistoryEntry> cycles = const [],
}) => PondHistory(
  feedEntries: feed,
  applications: applications,
  counts: const [],
  harvestRecords: harvests,
  financials: financial,
  currentCropStartDate: currentStart,
  currentCultureOriginDate: origin,
  cropCycles: cycles,
  feedTransfers: transfers
      ? [
          PondFeedTransferHistoryEntry(
            date: DateTime(2026, 10, 1),
            otherPondName: 'Nursery',
            incoming: true,
            feedKg: 5,
          ),
        ]
      : const [],
);
Future<void> pump(
  WidgetTester tester,
  Widget child, {
  double width = 390,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: AquaTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: child,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String value(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

void main() {
  testWidgets(
    'only full harvest shows its saved details and no empty partial section',
    (tester) async {
      await pump(
        tester,
        PondHarvestRecords(
          history: history(
            harvests: [harvest(20, partial: false, revenue: 1000)],
            financial: finances(revenue: 1000),
            currentStart: DateTime(2026, 10, 1),
            origin: DateTime(2026, 9, 1),
          ),
        ),
      );
      expect(find.text('Full Harvest'), findsOneWidget);
      expect(find.textContaining('Partial'), findsNothing);
      expect(find.text('20 Oct 2026  ·  DOC 49'), findsOneWidget);
      expect(find.text('Harvest weight'), findsOneWidget);
      expect(find.text('100 kg'), findsOneWidget);
      expect(find.text('40 shrimp/kg'), findsOneWidget);
      expect(find.text('Price per kg'), findsOneWidget);
      expect(find.text('Harvest revenue'), findsOneWidget);
      expect(find.textContaining('Coastal Seafoods'), findsOneWidget);
      expect(find.textContaining('Crop'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'mixed harvests have newest added first and retain chronological partial numbers',
    (tester) async {
      final rows = [
        harvest(5, created: DateTime(2026, 10, 5, 10)),
        harvest(20, partial: false, created: DateTime(2026, 10, 20, 10)),
        harvest(12, created: DateTime(2026, 10, 12, 10)),
      ];
      await pump(tester, PondHarvestRecords(history: history(harvests: rows)));
      final fullY = tester.getTopLeft(find.text('Full Harvest')).dy;
      final secondY = tester.getTopLeft(find.text('Partial Harvest 2')).dy;
      final firstY = tester.getTopLeft(find.text('Partial Harvest 1')).dy;
      expect(fullY, lessThan(secondY));
      expect(secondY, lessThan(firstY));
      expect(find.text('Price per kg'), findsNothing);
      expect(find.text('Harvest revenue'), findsNothing);
      expect(find.textContaining('DOC —'), findsNWidgets(3));
      final backdated = numberedPondHarvests([
        ...rows,
        harvest(8, created: DateTime(2026, 10, 22)),
      ]);
      expect(backdated.first.label, 'Partial Harvest 2');
      expect(backdated.first.harvest.date.day, 8);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'partial-only and no harvest states contain no absent-type placeholders',
    (tester) async {
      await pump(
        tester,
        PondHarvestRecords(history: history(harvests: [harvest(5)])),
      );
      expect(find.text('Partial Harvest 1'), findsOneWidget);
      expect(find.textContaining('Full'), findsNothing);
      expect(find.text('Buyer'), findsNothing);
      await pump(tester, PondHarvestRecords(history: history()));
      expect(
        find.text('No harvests have been recorded for this cycle.'),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'expense ledger itemizes all categories, reconciles transfers once and totals receipts',
    (tester) async {
      PondApplicationHistoryEntry product(
        String name,
        String category,
        double amount,
      ) => PondApplicationHistoryEntry(
        date: DateTime(2026, 10, 10),
        name: name,
        quantity: 2,
        unit: 'kg',
        amount: amount,
        category: category,
      );
      final data = history(
        harvests: [
          harvest(5),
          harvest(12, revenue: 500),
          harvest(20, partial: false, revenue: 1000),
          harvest(20, partial: false, revenue: 1000, excluded: true),
        ],
        transfers: true,
        feed: [
          PondFeedHistoryEntry(
            date: DateTime(2026, 10, 3),
            session: 1,
            quantityKg: 10,
            costRupees: 300,
            productName: 'Starter feed',
          ),
        ],
        applications: [
          product('Bacillus', 'probiotics', 40),
          product('Mineral mix', 'minerals', 30),
          product('Vitamin C', 'supplements', 20),
          product('Lime', 'chemicals', 10),
          product('Legacy treatment', 'other', 5),
        ],
        financial: finances(
          seed: 110,
          feed: 350,
          applications: 95,
          other: 25,
          revenue: 1900,
          expenses: [
            PondExpenseHistoryEntry(
              date: DateTime(2026, 10, 1),
              category: 'PL purchase',
              description: 'PL invoice',
              amountRupees: 100,
            ),
            PondExpenseHistoryEntry(
              date: DateTime(2026, 10, 1),
              category: 'Transportation',
              description: 'Truck hire',
              amountRupees: 20,
            ),
            PondExpenseHistoryEntry(
              date: DateTime(2026, 10, 4),
              category: 'Electricity',
              description: 'Pump power',
              amountRupees: 15,
            ),
            PondExpenseHistoryEntry(
              date: DateTime(2026, 10, 4),
              category: 'Probiotics',
              description: 'Manual probiotic',
              amountRupees: 5,
            ),
          ],
        ),
      );
      await pump(tester, CycleRecordedFinancials(history: data));
      for (final label in [
        'PL & transportation',
        'Feed',
        'Probiotics',
        'Minerals',
        'Supplements',
        'Chemicals',
        'Other expenses',
        'PL invoice',
        'Truck hire',
        'Pump power',
        'Starter feed',
        'Bacillus',
        'Mineral mix',
        'Vitamin C',
        'Lime',
        'Legacy treatment',
        'Manual probiotic',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('Feed costs carried in / out'), findsOneWidget);
      expect(find.text('Treatment costs carried in / out'), findsOneWidget);
      expect(value(tester, 'history-total-expenses'), '₹580.00');
      expect(value(tester, 'history-total-revenue'), '₹1,900.00');
      expect(value(tester, 'history-profit-loss'), '₹1,320.00');
      expect(find.text('Profit'), findsOneWidget);
      expect(find.text('Already included'), findsOneWidget);
      expect(find.text('Partial Harvest 1'), findsOneWidget);
      expect(find.text('Partial Harvest 2'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Partial Harvest 1')).dy,
        lessThan(tester.getTopLeft(find.text('Partial Harvest 2')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Partial Harvest 2')).dy,
        lessThan(tester.getTopLeft(find.text('Full Harvest 1')).dy),
      );
      expect(find.textContaining('pond value'), findsNothing);
      expect(find.textContaining('Miscellaneous'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  test('revenue ordering follows harvest date when entry was added later', () {
    final rows = [
      harvest(20, partial: false, created: DateTime(2026, 10, 20)),
      harvest(5, created: DateTime(2026, 10, 5)),
      harvest(12, created: DateTime(2026, 10, 24)),
    ];
    expect(
      numberedPondHarvests(
        rows,
        newestFirst: false,
      ).map((entry) => entry.label),
      ['Partial Harvest 1', 'Partial Harvest 2', 'Full Harvest'],
    );
    expect(numberedPondHarvests(rows).first.label, 'Partial Harvest 2');
  });
  testWidgets(
    'incomplete costs or receipts cannot produce a definitive profit',
    (tester) async {
      final data = history(
        feed: [
          PondFeedHistoryEntry(
            date: DateTime(2026, 10, 2),
            session: 1,
            quantityKg: 10,
          ),
        ],
        harvests: [harvest(10, revenue: null)],
        financial: finances(),
      );
      await pump(tester, CycleRecordedFinancials(history: data));
      expect(find.text('Known expenses'), findsOneWidget);
      expect(find.text('Known revenue'), findsOneWidget);
      expect(value(tester, 'history-profit-loss'), '—');
      expect(find.text('Profit'), findsNothing);
      expect(find.text('Some harvests have no saved revenue.'), findsOneWidget);
      await pump(
        tester,
        CycleRecordedFinancials(
          history: history(financial: finances()),
          costsComplete: false,
        ),
      );
      expect(value(tester, 'history-profit-loss'), '—');
    },
  );
  testWidgets(
    'saved incomplete opening feed cost prevents profit without any feed rows',
    (tester) async {
      final data = history(
        currentStart: DateTime(2026, 10, 1),
        harvests: [harvest(20, revenue: 500)],
        financial: finances(revenue: 500, costsComplete: false),
      );
      await pump(tester, CycleRecordedFinancials(history: data));
      expect(find.text('Known expenses'), findsOneWidget);
      expect(value(tester, 'history-profit-loss'), '—');
      expect(find.text('Profit'), findsNothing);
      expect(find.text('Break-even'), findsNothing);
      await pump(
        tester,
        CycleRecordedFinancials(history: data, summaryOnly: true),
      );
      expect(find.text('Known expenses'), findsOneWidget);
      expect(find.text('Profit / Loss'), findsOneWidget);
      expect(find.text('Profit'), findsNothing);
    },
  );
  testWidgets(
    'saved incomplete receipt metadata prevents profit without missing visible rows',
    (tester) async {
      await pump(
        tester,
        CycleRecordedFinancials(
          history: history(
            harvests: [harvest(20, revenue: 500)],
            financial: finances(revenue: 500, revenueComplete: false),
          ),
        ),
      );
      expect(find.text('Known revenue'), findsOneWidget);
      expect(value(tester, 'history-profit-loss'), '—');
      expect(find.text('Profit'), findsNothing);
    },
  );
  testWidgets(
    'current-cycle ledger excludes previous crop receipts and missing costs',
    (tester) async {
      final data = history(
        currentStart: DateTime(2026, 10, 1),
        cycles: [
          PondCropHistoryEntry(
            stockingDate: DateTime(2026, 9, 1),
            closedAt: DateTime(2026, 9, 20),
            stockings: const [],
          ),
          PondCropHistoryEntry(
            stockingDate: DateTime(2026, 10, 1),
            closedAt: null,
            stockings: const [],
          ),
        ],
        feed: [
          PondFeedHistoryEntry(
            date: DateTime(2026, 9, 10),
            session: 1,
            quantityKg: 10,
          ),
        ],
        harvests: [
          harvest(10, revenue: 500),
          PondHarvestHistoryEntry(
            date: DateTime(2026, 9, 20),
            isPartial: false,
            weightKg: 10,
            countPerKg: 50,
            totalPriceRupees: 1000,
            notes: '',
          ),
        ],
        financial: finances(revenue: 1500, seed: 100),
      );
      await pump(
        tester,
        CycleRecordedFinancials(history: data, scopeToCurrentCycle: true),
      );
      expect(value(tester, 'history-total-revenue'), '₹500.00');
      expect(value(tester, 'history-profit-loss'), '₹400.00');
      expect(find.textContaining('Full Harvest'), findsNothing);
      expect(find.text('Known expenses'), findsNothing);
    },
  );
  testWidgets('restricted account shows no financial ledger', (tester) async {
    await pump(
      tester,
      CycleRecordedFinancials(history: history(harvests: [harvest(10)])),
    );
    expect(
      find.text('Financial details are unavailable for this account.'),
      findsOneWidget,
    );
    expect(find.text('Harvest revenue'), findsNothing);
    expect(find.textContaining('₹'), findsNothing);
  });
  testWidgets(
    'large text and narrow phones keep records readable without overflow',
    (tester) async {
      final data = history(
        harvests: [harvest(20, partial: false, revenue: 123456789)],
        financial: finances(
          seed: 1000,
          revenue: 123456789,
          expenses: [
            PondExpenseHistoryEntry(
              date: DateTime(2026, 10, 1),
              category: 'Transportation',
              description:
                  'Transportation from a very long supplier name and location',
              amountRupees: 1000,
            ),
          ],
        ),
      );
      for (final scale in [1.5, 1.6]) {
        await pump(
          tester,
          Column(
            children: [
              PondHarvestRecords(history: data),
              CycleRecordedFinancials(history: data),
            ],
          ),
          width: 320,
          scale: scale,
        );
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Coastal Seafoods'), findsOneWidget);
        expect(value(tester, 'history-profit-loss'), '₹12,34,55,789.00');
        final amounts = find.descendant(
          of: find.byType(CycleRecordedFinancials),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is RichText && widget.text.toPlainText().contains('₹'),
          ),
        );
        expect(amounts, findsWidgets);
        for (final element in amounts.evaluate()) {
          final paragraph = element.renderObject! as RenderParagraph;
          final lines = paragraph
              .getBoxesForSelection(
                TextSelection(
                  baseOffset: 0,
                  extentOffset: paragraph.text.toPlainText().length,
                ),
              )
              .map((box) => box.top)
              .toSet();
          expect(
            lines,
            hasLength(1),
            reason:
                'Amount must stay on one line at $scale×: ${paragraph.text.toPlainText()}',
          );
        }
      }
    },
  );
}
