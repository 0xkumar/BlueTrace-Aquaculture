import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/demo_store_transfers.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_expenses_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'record_form_test_support.dart' show seedRecordPond, testRecordPond;

void main() {
  setUp(seedRecordPond);

  test(
    'Store FIFO costs alone reach current economics, cycle history and usage reports',
    () async {
      final repo = InventoryRepository(demo: true);
      final pond = testRecordPond();
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day);
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Feed',
          name: 'Avanti',
          brand: 'Avanti',
          feedNumber: 2,
          quantity: 1,
          unit: 'bags',
          packageWeight: 25,
          packageUnit: 'bags',
          price: 1000,
        ),
        'first',
      );
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Feed',
          name: 'Avanti',
          brand: 'Avanti',
          feedNumber: 2,
          quantity: 1,
          unit: 'bags',
          packageWeight: 25,
          packageUnit: 'bags',
          price: 2000,
        ),
        'second',
      );
      final item = (await repo.stock('farm')).single;
      await repo.saveRecordEntries(pond, [
        PondRecordEntry(
          id: 'store',
          date: day,
          name: item.name,
          quantity: 30,
          session: 1,
          inventoryProductId: item.id,
        ),
      ], feed: true);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.cyclesKey, [
        jsonEncode({
          ...pond.data,
          'id': '${pond.id}:${seedDate(pond.stockingDate!)}',
          'pond_id': pond.id,
        }),
      ]);
      await prefs.setStringList(QuickInputRepository.feedKey, [
        ...prefs.getStringList(QuickInputRepository.feedKey)!,
        jsonEncode({
          'id': 'outside',
          'pond_id': 'pond',
          'feed_date': seedDate(day),
          'session_number': 2,
          'quantity_kg': 10,
          'feed_product_id': item.feedProductId,
          'unit_price_snapshot': 999,
          'cost_snapshot': 9990,
          'feed_products': {'brand': 'Avanti', 'product_name': 'Feed 2'},
        }),
      ]);
      await prefs.setStringList('aqualedger.demo.applications.v1', [
        jsonEncode({
          'id': 'outside-treatment',
          'pond_id': 'pond',
          'application_date': seedDate(day),
          'display_name': 'Outside treatment',
          'quantity': 2,
          'unit': 'kg',
          'amount': 5000,
        }),
      ]);
      final rawFeed = prefs.getStringList(QuickInputRepository.feedKey)!;
      final history = await DemoAppRepository().pondHistory('pond');
      expect(history.feedEntries.map((entry) => entry.quantityKg), [30, 10]);
      expect(history.feedEntries.map((entry) => entry.costRupees), [
        1400,
        null,
      ]);
      expect(history.feedEntries.last.unitPriceRupees, isNull);
      expect(history.applications.single.amount, isNull);
      expect(history.financials!.totalFeedKg, 40);
      expect(history.financials!.totalFeedCostRupees, 1400);
      expect(history.financials!.applicationExpensesRupees, 0);
      expect(history.financials!.costsComplete, isFalse);
      final expenses = await PondExpensesRepository(demo: true).load('pond');
      expect(expenses.feedCostRupees, 1400);
      expect(expenses.applicationsCostRupees, 0);
      final report = await repo.cropUsage(
        'pond:${seedDate(pond.stockingDate!)}',
      );
      expect(
        report.where((row) => row['from_inventory'] == true).single['cost'],
        1400,
      );
      expect(
        report
            .where((row) => row['from_inventory'] == false)
            .map((row) => row['cost']),
        everyElement(isNull),
      );
      expect(
        report
            .where((row) => row['from_inventory'] == false)
            .every((row) => row['has_unpriced'] == true),
        isTrue,
      );
      final cycles = await PondOverviewRepository(demo: true).cycles('pond');
      final archive = await PondCycleHistoryRepository(
        demo: true,
      ).load('pond', cycles.single.id);
      expect(archive.history.financials!.totalFeedCostRupees, 1400);
      expect(archive.history.financials!.applicationExpensesRupees, 0);
      expect(archive.costsComplete, isFalse);
      expect((await repo.stock('farm')).single.remaining, 20);
      expect(prefs.getStringList(QuickInputRepository.feedKey), rawFeed);
    },
  );

  test(
    'old transfer allocations and descendants use only Store costs without overwriting raw records',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.feedKey, [
        jsonEncode({
          'pond_id': 'pond',
          'feed_date': '2026-10-01',
          'quantity_kg': 10,
          'inventory_product_id': 'store',
          'cost_snapshot': 100,
        }),
        jsonEncode({
          'pond_id': 'pond',
          'feed_date': '2026-10-01',
          'quantity_kg': 10,
          'cost_snapshot': 900,
        }),
      ]);
      await prefs.setStringList('aqualedger.demo.applications.v1', [
        jsonEncode({
          'pond_id': 'pond',
          'treatment_date': '2026-10-01',
          'inventory_product_id': 'store-treatment',
          'amount': 200,
        }),
        jsonEncode({
          'pond_id': 'pond',
          'treatment_date': '2026-10-01',
          'amount': 1800,
        }),
      ]);
      final raw = [
        jsonEncode({
          'id': 'descendant',
          'source_pond_id': 'second',
          'destination_pond_id': 'third',
          'source_crop_id': 'second-crop',
          'destination_crop_id': 'third-crop',
          'shift_date': '2026-10-03',
          'share_percent': 50,
          'crop_started_on': '2026-10-02',
          'feed_cost_rupees': 250,
          'application_cost_rupees': 500,
        }),
        jsonEncode({
          'id': 'first',
          'source_pond_id': 'pond',
          'destination_pond_id': 'second',
          'source_crop_id': 'first-crop',
          'destination_crop_id': 'second-crop',
          'shift_date': '2026-10-02',
          'share_percent': 50,
          'crop_started_on': '2026-09-01',
          'feed_cost_rupees': 500,
          'application_cost_rupees': 1000,
        }),
      ];
      await prefs.setStringList('aqualedger.demo.nursery_transfers.v1', raw);
      final corrected = demoStoreTransfers(prefs);
      expect(corrected.first['feed_cost_rupees'], 25);
      expect(corrected.first['application_cost_rupees'], 50);
      expect(corrected.last['feed_cost_rupees'], 50);
      expect(corrected.last['application_cost_rupees'], 100);
      expect(
        corrected.every((row) => row['store_costs_complete'] == false),
        isTrue,
      );
      expect(prefs.getStringList('aqualedger.demo.nursery_transfers.v1'), raw);
    },
  );

  test(
    'opening feed uncertainty follows a transfer into a pond with no local usage',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode({
          'id': 'source',
          'name': 'Source',
          'farm_id': 'farm',
          'stocking_date': '2026-09-01',
          'current_crop_id': 'source-crop',
          'purchased_pl': 1000,
          'previous_feed_kg': 10,
          'previous_feed_through': '2026-09-02',
        }),
        jsonEncode({
          'id': 'destination',
          'name': 'Destination',
          'farm_id': 'farm',
          'stocking_date': '2026-09-03',
          'current_crop_id': 'destination-crop',
          'purchased_pl': 500,
        }),
      ]);
      await prefs.setStringList(QuickInputRepository.cyclesKey, [
        jsonEncode({
          'id': 'source-crop',
          'pond_id': 'source',
          'stocking_date': '2026-09-01',
          'total_seed': 1000,
          'previous_feed_kg': 10,
          'previous_feed_through': '2026-09-02',
        }),
        jsonEncode({
          'id': 'destination-crop',
          'pond_id': 'destination',
          'stocking_date': '2026-09-03',
          'total_seed': 500,
        }),
      ]);
      await prefs.setStringList('aqualedger.demo.nursery_transfers.v1', [
        jsonEncode({
          'id': 'shift',
          'source_pond_id': 'source',
          'destination_pond_id': 'destination',
          'source_crop_id': 'source-crop',
          'destination_crop_id': 'destination-crop',
          'shift_date': '2026-09-03',
          'share_percent': 50,
          'inherited_feed_kg': 5,
        }),
      ]);
      final repo = InventoryRepository(demo: true);
      final report = await repo.cropReport('destination:2026-09-03');
      expect(report.rows, isEmpty);
      expect(report.hasUnpriced, isTrue);
      expect(demoStoreTransfers(prefs).single['store_costs_complete'], isFalse);
      final archive = await PondCycleHistoryRepository(
        demo: true,
      ).load('destination', 'destination-crop');
      expect(archive.costsComplete, isFalse);
      await prefs.setStringList(QuickInputRepository.feedKey, [
        jsonEncode({
          'pond_id': 'source',
          'feed_date': '2026-09-02',
          'quantity_kg': 10,
          'inventory_product_id': 'store',
          'cost_snapshot': 400,
        }),
      ]);
      final priced = demoStoreTransfers(prefs).single;
      expect(priced['feed_cost_rupees'], 200);
      expect(priced['store_costs_complete'], isTrue);
      expect(
        (await repo.cropReport('destination:2026-09-03')).hasUnpriced,
        isFalse,
      );
    },
  );
}
