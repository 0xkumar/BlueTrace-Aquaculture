import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/cycle_overview_summary.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

PondHarvestHistoryEntry harvest(
  double kg,
  double count, {
  bool duplicate = false,
}) => PondHarvestHistoryEntry(
  date: DateTime(2026, 10, 21),
  isPartial: true,
  weightKg: kg,
  countPerKg: count,
  notes: '',
  totalPriceRupees: 200,
  revenueExcludedFromEstimate: duplicate,
);
PondApplicationHistoryEntry app(String? category, double? amount) =>
    PondApplicationHistoryEntry(
      date: DateTime(2026, 10, 10),
      name: 'Saved item',
      quantity: 1,
      unit: 'kg',
      amount: amount,
      category: category,
      productType: 'POWDER',
    );
PondFinancialHistory money({
  double feed = 90,
  double apps = 130,
  double revenue = 500,
  double other = 7,
}) => PondFinancialHistory(
  seedAndTransportRupees: 120,
  otherManualExpensesRupees: other,
  totalFeedKg: 1800,
  totalFeedCostRupees: feed,
  applicationExpensesRupees: apps,
  realizedHarvestRevenueRupees: revenue,
  expenses: const [],
  countPrices: const {},
);
PondCycleArchive archive({
  bool closed = true,
  DateTime? origin,
  double harvested = 1500,
  List<PondHarvestHistoryEntry>? harvests,
  List<PondApplicationHistoryEntry>? applications,
  PondFinancialHistory? financial,
  bool allowMoney = true,
  bool costsComplete = true,
  bool revenueComplete = true,
  double? totalExpense,
  List<PondFeedHistoryEntry> feeds = const [],
}) => PondCycleArchive(
  cycle: PondCycle.fromRow({
    'id': 'cycle-a',
    'pond_id': 'pond-a',
    'stocking_date': '2026-10-01',
    'closed_at': closed ? '2026-10-21' : null,
    'harvest_date': '2026-10-21',
    'culture_origin_date': origin?.toIso8601String(),
    'total_seed': 200000,
    'total_feed_kg': 1800,
    'total_harvest_kg': harvested,
  }),
  history: PondHistory(
    feedEntries: feeds,
    applications:
        applications ??
        [
          app('Probiotics', 10),
          app('Minerals', 20),
          app('Chemicals', 30),
          app('Supplements', 40),
          app('Other', 5),
        ],
    counts: const [],
    harvestRecords: harvests ?? [harvest(1000, 100), harvest(500, 80)],
    financials: allowMoney ? financial ?? money() : null,
  ),
  totalExpenditure: totalExpense,
  costsComplete: costsComplete,
  revenueComplete: revenueComplete,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('closed cycle derives actual FCR and count from each harvest size', () {
    final value = CycleOverviewSummary.fromArchive(archive());
    expect(value.stockingDate, DateTime(2026, 10, 1));
    expect(value.harvestDate, DateTime(2026, 10, 21));
    expect(value.doc, 20);
    expect(value.totalPlStocked, 200000);
    expect(value.totalSurvival, 140000);
    expect(value.fcr, 1.2);
  });
  test('partial running harvest count is to date, without a final FCR', () {
    final value = CycleOverviewSummary.fromArchive(
      archive(closed: false),
      today: DateTime(2026, 10, 25),
    );
    expect(value.doc, 24);
    expect(value.totalSurvival, 140000);
    expect(value.fcr, isNull);
  });
  test('nursery DOC uses original culture date, not physical arrival', () {
    final value = CycleOverviewSummary.fromArchive(
      archive(origin: DateTime(2026, 9, 21)),
    );
    expect(value.doc, 30);
    expect(value.stockingDate, DateTime(2026, 10, 1));
  });
  test(
    'duplicate finalized harvest is excluded from weight and shrimp count',
    () {
      final value = CycleOverviewSummary.fromArchive(
        archive(
          harvests: [
            harvest(1000, 100),
            harvest(500, 80),
            harvest(1000, 100, duplicate: true),
          ],
        ),
      );
      expect(value.totalSurvival, 140000);
      expect(value.fcr, 1.2);
    },
  );
  test(
    'missing positive-harvest count and uncovered harvest weight stay unavailable',
    () {
      expect(
        CycleOverviewSummary.fromArchive(
          archive(harvests: [harvest(1500, 0)]),
        ).totalSurvival,
        isNull,
      );
      expect(
        CycleOverviewSummary.fromArchive(
          archive(harvested: 1600),
        ).totalSurvival,
        isNull,
      );
      expect(
        CycleOverviewSummary.fromArchive(archive(harvests: [])).totalSurvival,
        isNull,
      );
      expect(
        CycleOverviewSummary.fromArchive(
          archive(harvested: 0, harvests: []),
        ).fcr,
        isNull,
      );
    },
  );
  test('survival count rounds once after adding all harvests', () {
    final value = CycleOverviewSummary.fromArchive(
      archive(harvested: .5, harvests: [harvest(.25, 1), harvest(.25, 1)]),
    );
    expect(value.totalSurvival, 1);
  });
  test(
    'four saved treatment categories plus residual reconcile expense total',
    () {
      final value = CycleOverviewSummary.fromArchive(archive());
      expect(value.totalFeedCost, 90);
      expect(value.plAndTransportCost, 120);
      expect(value.probioticsCost, 10);
      expect(value.mineralsCost, 20);
      expect(value.chemicalsCost, 30);
      expect(value.supplementsCost, 40);
      expect(value.nurseryTreatmentAdjustment, 25);
      expect(value.otherExpenses, 37);
      expect(value.totalCycleExpenses, 347);
      expect(value.totalHarvestPrice, 500);
      expect(value.profitLoss, 153);
      expect(value.unknownCostCategories, isEmpty);
    },
  );
  test('outgoing treatment cost remains signed and is not charged twice', () {
    final value = CycleOverviewSummary.fromArchive(
      archive(financial: money(apps: 80)),
    );
    expect(value.nurseryTreatmentAdjustment, -25);
    expect(value.otherExpenses, -13);
    expect(value.totalCycleExpenses, 297);
    expect(value.profitLoss, 203);
  });
  test(
    'authoritative cycle expense total takes precedence over a reconstruction',
    () {
      final value = CycleOverviewSummary.fromArchive(
        archive(totalExpense: 355),
      );
      expect(value.totalCycleExpenses, 355);
      expect(value.profitLoss, 145);
    },
  );
  test('powder form or product name never guesses a Store category', () {
    final value = CycleOverviewSummary.fromArchive(
      archive(
        applications: [app(null, 15)],
        financial: money(apps: 15, other: 0),
      ),
    );
    expect(value.probioticsCost, isNull);
    expect(value.mineralsCost, isNull);
    expect(value.chemicalsCost, isNull);
    expect(value.supplementsCost, isNull);
    expect(value.otherExpenses, 15);
    expect(value.hasUnclassifiedTreatments, isTrue);
    expect(value.unknownCostCategories, contains('Other Expenses'));
    expect(value.costsComplete, isTrue);
    expect(value.profitLoss, isNotNull);
  });
  test(
    'unknown treatment price is unavailable and never becomes a fake zero or profit',
    () {
      final value = CycleOverviewSummary.fromArchive(
        archive(
          applications: [app('Probiotics', null), app('Minerals', 20)],
          financial: money(apps: 20),
          costsComplete: false,
        ),
      );
      expect(value.probioticsCost, isNull);
      expect(value.mineralsCost, 20);
      expect(value.costsComplete, isFalse);
      expect(value.profitLoss, isNull);
      expect(value.unknownCostCategories, contains('Total Probiotics Cost'));
    },
  );
  test('unpriced feed and harvest do not manufacture zero totals', () {
    final value = CycleOverviewSummary.fromArchive(
      archive(
        feeds: [
          PondFeedHistoryEntry(
            date: DateTime(2026, 10, 10),
            session: 1,
            quantityKg: 20,
          ),
        ],
        financial: money(feed: 0, revenue: 0),
        costsComplete: false,
        revenueComplete: false,
        harvests: [
          PondHarvestHistoryEntry(
            date: DateTime(2026, 10, 21),
            isPartial: false,
            weightKg: 1500,
            countPerKg: 100,
            notes: '',
          ),
        ],
      ),
    );
    expect(value.totalFeedCost, isNull);
    expect(value.totalHarvestPrice, isNull);
    expect(value.profitLoss, isNull);
  });
  test(
    'financially restricted history never exposes private category amounts',
    () {
      final value = CycleOverviewSummary.fromArchive(
        archive(allowMoney: false, totalExpense: 100000),
      );
      expect(value.hasFinancialAccess, isFalse);
      expect(value.totalFeedCost, isNull);
      expect(value.plAndTransportCost, isNull);
      expect(value.otherExpenses, isNull);
      expect(value.totalCycleExpenses, isNull);
      expect(value.totalHarvestPrice, isNull);
      expect(value.profitLoss, isNull);
      expect(value.nurseryTreatmentAdjustment, 0);
      expect(value.totalSurvival, 140000);
    },
  );
  test('invalid culture origin does not invent DOC', () {
    expect(
      CycleOverviewSummary.fromArchive(
        archive(origin: DateTime(2026, 10, 5)),
      ).doc,
      isNull,
    );
  });
  test(
    'archive categories come from saved metadata and preserve powder form',
    () {
      final value = PondCycleArchive.fromJson({
        'cycle': {
          'id': 'cycle-a',
          'pond_id': 'pond-a',
          'stocking_date': '2026-10-01',
        },
        'applications': [
          {
            'treatment_date': '2026-10-02',
            'quantity': 1,
            'unit': 'kg',
            'amount': 20,
            'product_type': 'POWDER',
            'category_snapshot': 'Probiotics',
            'category': 'Chemicals',
          },
        ],
      }, 'pond-a');
      expect(value.history.applications.single.category, 'Probiotics');
      expect(value.history.applications.single.productType, 'POWDER');
    },
  );
  test(
    'demo treatment captures its category when saved before history is opened',
    () async {
      final now = DateTime.now();
      final date = DateTime(now.year, now.month, now.day);
      final pond = QuickPond({
        'id': 'pond-a',
        'name': 'Pond A',
        'farm_id': 'farm-a',
        'status': 'ACTIVE',
        'purchased_pl': 100000,
        'bonus_pl': 0,
        'stocking_date': date
            .subtract(const Duration(days: 30))
            .toIso8601String()
            .substring(0, 10),
      });
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [jsonEncode(pond.data)],
      });
      final repo = InventoryRepository(demo: true);
      for (final category in ['Probiotics', 'Minerals']) {
        await repo.purchase(
          InventoryPurchase(
            farmId: 'farm-a',
            category: category,
            name: category,
            quantity: 10,
            unit: 'kg',
            packageWeight: 1,
            price: 100,
          ),
          category,
        );
      }
      final products = await repo.stock('farm-a');
      final probiotic = products.firstWhere((p) => p.category == 'Probiotics');
      final mineral = products.firstWhere((p) => p.category == 'Minerals');
      PondRecordEntry entry(String item, double quantity, {String? revision}) =>
          PondRecordEntry(
            id: 'app-a',
            date: date,
            name: 'Saved treatment',
            quantity: quantity,
            inventoryProductId: item,
            expectedRevision: revision,
          );
      var saved = (await repo.saveRecordEntries(pond, [
        entry(probiotic.id, 1),
      ], feed: false)).single;
      final prefs = await SharedPreferences.getInstance();
      Map<String, dynamic> savedRow() => Map<String, dynamic>.from(
        jsonDecode(
          prefs.getStringList('aqualedger.demo.applications.v1')!.single,
        ),
      );
      expect(savedRow()['category_snapshot'], 'Probiotics');
      final state =
          jsonDecode(prefs.getString('aqualedger.demo.inventory.v1')!)
              as Map<String, dynamic>;
      (state['products'] as List).firstWhere(
        (p) => p['id'] == probiotic.id,
      )['category'] = 'Chemicals';
      await prefs.setString('aqualedger.demo.inventory.v1', jsonEncode(state));
      saved = (await repo.saveRecordEntries(pond, [
        entry(probiotic.id, 2, revision: saved.revision),
      ], feed: false)).single;
      expect(savedRow()['category_snapshot'], 'Probiotics');
      await repo.saveRecordEntries(pond, [
        entry(mineral.id, 1, revision: saved.revision),
      ], feed: false);
      expect(savedRow()['category_snapshot'], 'Minerals');
    },
  );
  test(
    'demo metadata survives catalog edits and changes only for another product',
    () async {
      final application = <String, dynamic>{
        'id': 'app-a',
        'pond_id': 'pond-a',
        'crop_id': 'cycle-a',
        'treatment_date': '2026-10-02',
        'quantity': 1,
        'unit': 'kg',
        'amount': 20,
        'inventory_product_id': 'product-a',
        'display_name_snapshot': 'Saved product',
      };
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({
            'id': 'pond-a',
            'name': 'Pond A',
            'stocking_date': '2026-10-01',
          }),
        ],
        QuickInputRepository.cyclesKey: [
          jsonEncode({
            'id': 'cycle-a',
            'pond_id': 'pond-a',
            'stocking_date': '2026-10-01',
            'closed_at': '2026-10-21',
            'total_seed': 100000,
          }),
        ],
        'aqualedger.demo.applications.v1': [jsonEncode(application)],
        'aqualedger.demo.inventory.v1': jsonEncode({
          'products': [
            {'id': 'product-a', 'category': 'Probiotics'},
            {'id': 'product-b', 'category': 'Minerals'},
          ],
        }),
      });
      final repo = PondCycleHistoryRepository(demo: true);
      expect(
        (await repo.load(
          'pond-a',
          'cycle-a',
        )).history.applications.single.category,
        'Probiotics',
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'aqualedger.demo.inventory.v1',
        jsonEncode({
          'products': [
            {'id': 'product-a', 'category': 'Chemicals'},
            {'id': 'product-b', 'category': 'Minerals'},
          ],
        }),
      );
      expect(
        (await repo.load(
          'pond-a',
          'cycle-a',
        )).history.applications.single.category,
        'Probiotics',
      );
      await prefs.setStringList('aqualedger.demo.applications.v1', [
        jsonEncode({...application, 'inventory_product_id': 'product-b'}),
      ]);
      expect(
        (await repo.load(
          'pond-a',
          'cycle-a',
        )).history.applications.single.category,
        'Minerals',
      );
    },
  );
}
