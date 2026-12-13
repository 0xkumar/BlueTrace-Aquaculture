import 'dart:convert';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.now();
  final thisMonth = DateTime(now.year, now.month);
  final lastMonth = DateTime(now.year, now.month, 0);
  String date(DateTime value) => value.toIso8601String().substring(0, 10);
  const pond = QuickPond({
    'id': 'a',
    'farm_id': 'farm',
    'name': 'Pond A',
    'status': 'ACTIVE',
    'stocking_date': '2020-01-01',
    'current_crop_id': 'crop',
    'purchased_pl': 10000,
    'bonus_pl': 0,
    'area_square_meters': 4000,
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode(pond.data),
        jsonEncode({...pond.data, 'id': 'other', 'farm_id': 'other-farm'}),
      ],
      QuickInputRepository.cyclesKey: [
        jsonEncode({
          'id': 'crop',
          'pond_id': 'a',
          'stocking_date': '2020-01-01',
          'total_pl_price_rupees': 1000,
          'transportation_other_expenses_rupees': 100,
        }),
      ],
    });
  });

  test(
    'date correction moves expense between months and leaves stock and cost unchanged',
    () async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Probiotics',
          name: 'Bio',
          quantity: 10,
          unit: 'kg',
          packageWeight: 1,
          packageUnit: 'packets',
          price: 500,
          recordDate: lastMonth,
        ),
        'receipt',
      );
      final product = (await repo.stock('farm')).single;
      final saved = (await repo.saveRecordEntries(pond, [
        PondRecordEntry(
          id: 'app',
          date: thisMonth,
          name: 'Bio',
          quantity: 1,
          inventoryProductId: product.id,
        ),
      ], feed: false)).single;
      expect(
        (await repo.monthlyConsumption(
          farmId: 'farm',
          month: date(thisMonth),
        )).total,
        50,
      );
      await repo.saveRecordEntries(pond, [
        PondRecordEntry(
          id: 'app',
          date: lastMonth,
          name: 'Bio',
          quantity: 1,
          inventoryProductId: product.id,
          expectedRevision: saved.revision,
        ),
      ], feed: false);
      final december = await repo.monthlyConsumption(
        farmId: 'farm',
        month: date(thisMonth),
      );
      final november = await repo.monthlyConsumption(
        farmId: 'farm',
        month: date(DateTime(now.year, now.month - 1)),
        pondId: 'a',
      );
      expect(december.total, 0);
      expect(december.month, date(thisMonth));
      expect(december.months, contains(date(thisMonth)));
      expect(november.total, 50);
      expect(november.entries.single.date, lastMonth);
      expect(november.entries.single.amount, 50);
      expect((await repo.stock('farm')).single.remaining, 9);
      await repo.deleteRecordEntry(
        pond,
        (await repo.recordEntries(pond, feed: false)).single,
        feed: false,
      );
      expect(
        (await repo.monthlyConsumption(
          farmId: 'farm',
          month: date(DateTime(now.year, now.month - 1)),
        )).total,
        0,
      );
    },
  );

  test(
    'all expense types, preparation, closed history, credits and unknown prices reconcile once',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.cyclesKey, [
        jsonEncode({
          'id': 'old',
          'pond_id': 'a',
          'stocking_date': '2026-10-01',
          'closed_at': '2026-12-01',
          'total_pl_price_rupees': 1000,
          'transportation_other_expenses_rupees': 100,
        }),
        jsonEncode({
          'id': 'new',
          'pond_id': 'a',
          'stocking_date': '2026-12-01',
        }),
      ]);
      await prefs.setStringList(QuickInputRepository.feedKey, [
        jsonEncode({
          'id': 'f',
          'pond_id': 'a',
          'feed_date': '2026-12-01',
          'quantity_kg': 2,
          'inventory_product_id': 'f',
          'cost_snapshot': 100,
        }),
      ]);
      await prefs.setStringList('aqualedger.demo.applications.v1', [
        jsonEncode({
          'id': 'prep',
          'pond_id': 'a',
          'treatment_date': '2026-09-30',
          'preparation_id': 'prep',
          'inventory_product_id': 'bio',
          'amount': 30,
          'quantity': 1,
          'unit': 'L',
        }),
        jsonEncode({
          'id': 'unknown',
          'pond_id': 'a',
          'treatment_date': '2026-12-01',
          'amount': 999,
          'quantity': 1,
          'unit': 'kg',
        }),
      ]);
      await prefs.setStringList('aqualedger.demo.daily_other_expenses.v1', [
        jsonEncode({
          'id': 'expense',
          'pond_id': 'a',
          'expense_date': '2026-12-02',
          'amount': 40,
          'description': 'Electricity',
        }),
        jsonEncode({
          'id': 'credit',
          'pond_id': 'a',
          'expense_date': '2026-12-03',
          'amount': -10,
          'description': 'Correction',
        }),
        jsonEncode({
          'id': 'deleted',
          'pond_id': 'a',
          'expense_date': '2026-12-02',
          'amount': 500,
          'deleted': true,
        }),
        jsonEncode({
          'id': 'otherfarm',
          'pond_id': 'other',
          'expense_date': '2026-12-02',
          'amount': 800,
        }),
      ]);
      await prefs.setStringList('aqualedger.demo.nursery_transfers.v1', [
        jsonEncode({
          'source_pond_id': 'a',
          'destination_pond_id': 'other',
          'shift_date': '2026-12-02',
          'pl_cost_rupees': 500,
          'feed_cost_rupees': 50,
        }),
      ]);
      final repo = InventoryRepository(demo: true);
      final december = await repo.monthlyConsumption(
        farmId: 'farm',
        month: '2026-12-01',
        pondId: 'a',
      );
      expect(december.total, 130);
      expect(december.entries, hasLength(4));
      expect(
        december.entries
            .map((e) => e.amount)
            .whereType<double>()
            .fold<double>(0, (a, b) => a + b),
        december.total,
      );
      expect(december.hasUnpriced, isTrue);
      expect(
        december.entries
            .singleWhere((e) => e.id == 'application:unknown')
            .amount,
        isNull,
      );
      expect(
        (await repo.monthlyConsumption(
          farmId: 'farm',
          month: '2026-10-01',
        )).total,
        1100,
      );
      expect(
        (await repo.monthlyConsumption(
          farmId: 'farm',
          month: '2026-09-01',
        )).total,
        30,
      );
      expect(december.months, contains('2026-09-01'));
    },
  );

  test(
    'live RPC sends farm, normalized month and pond and preserves permission state',
    () async {
      final client = SupabaseClient(
        'https://monthly.invalid',
        'anon',
        httpClient: MockClient((request) async {
          expect(
            request.url.path,
            '/rest/v1/rpc/get_store_monthly_consumption',
          );
          expect(jsonDecode(request.body), {
            'p_farm_id': 'farm',
            'p_month': '2026-11-01',
            'p_pond_id': 'pond',
          });
          return http.Response(
            jsonEncode({
              'month': '2026-11-01',
              'months': ['2026-11-01'],
              'can_view_financials': false,
              'partial_access': true,
              'ponds': [],
              'entries': [],
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final report = await InventoryRepository(
        demo: false,
        client: client,
      ).monthlyConsumption(farmId: 'farm', month: '2026-11-01', pondId: 'pond');
      expect(report.canViewFinancials, isFalse);
      expect(report.partialAccess, isTrue);
    },
  );
}
