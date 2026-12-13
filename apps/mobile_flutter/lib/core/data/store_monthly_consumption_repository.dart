part of 'inventory_repository.dart';

class StoreConsumptionRevision extends Notifier<int> {
  @override
  int build() => 0;
  void changed() => state++;
}

final storeConsumptionRevisionProvider =
    NotifierProvider<StoreConsumptionRevision, int>(
      StoreConsumptionRevision.new,
    );
typedef StoreMonthQuery = ({String farmId, String? month});
typedef StorePondMonthQuery = ({String farmId, String month, String pondId});
final storeMonthlyConsumptionProvider = FutureProvider.autoDispose
    .family<StoreMonthlyConsumption, StoreMonthQuery>((ref, query) {
      ref.watch(storeConsumptionRevisionProvider);
      return ref
          .watch(inventoryRepositoryProvider)
          .monthlyConsumption(farmId: query.farmId, month: query.month);
    }, retry: (_, _) => null);
final storeMonthlyPondConsumptionProvider = FutureProvider.autoDispose
    .family<StoreMonthlyConsumption, StorePondMonthQuery>((ref, query) {
      ref.watch(storeConsumptionRevisionProvider);
      return ref
          .watch(inventoryRepositoryProvider)
          .monthlyConsumption(
            farmId: query.farmId,
            month: query.month,
            pondId: query.pondId,
          );
    }, retry: (_, _) => null);

extension StoreMonthlyConsumptionRepository on InventoryRepository {
  Future<StoreMonthlyConsumption> monthlyConsumption({
    required String farmId,
    String? month,
    String? pondId,
  }) async {
    if (!demo) {
      try {
        final result = await db
            .rpc(
              'get_store_monthly_consumption',
              params: {
                'p_farm_id': farmId,
                'p_month': month,
                'p_pond_id': pondId,
              },
            )
            .timeout(const Duration(seconds: 30));
        return StoreMonthlyConsumption(
          Map<String, dynamic>.from(result as Map),
        );
      } on PostgrestException catch (error) {
        if (['PGRST202', '42883'].contains(error.code)) {
          throw const FormatException(
            'Monthly Pond Consumption needs the latest database update. Apply the supplied update and retry.',
          );
        }
        rethrow;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    List<Map<String, dynamic>> read(String key) => [
      for (final row in prefs.getStringList(key) ?? <String>[])
        Map<String, dynamic>.from(jsonDecode(row) as Map),
    ];
    final ponds = await QuickInputRepository(demo: true).ponds();
    final names = {
      for (final pond in ponds.where((p) => p.farmId == farmId))
        pond.id: pond.name,
    };
    final products = {
      for (final product in (await _state())['products'] as List)
        product['id']: product,
    };
    final records = <Map<String, dynamic>>[];
    void add(Map<String, dynamic> row) {
      if (names.containsKey(row['pond_id']) && row['date'] != null) {
        records.add({...row, 'pond_name': names[row['pond_id']]});
      }
    }

    for (final row in read(QuickInputRepository.feedKey)) {
      final price = row['inventory_product_id'] == null
          ? null
          : row['cost_snapshot'];
      final product = products[row['inventory_product_id']];
      add({
        'id': 'feed:${row['id']}',
        'pond_id': row['pond_id'],
        'date': row['feed_date'],
        'category': 'Feed',
        'description':
            product?['name'] ?? row['display_name_snapshot'] ?? 'Feed',
        'amount': price,
        'quantity': row['quantity_kg'],
        'unit': 'kg',
        'has_unpriced': price == null,
      });
    }
    for (final row in read('aqualedger.demo.applications.v1')) {
      final timestamp = DateTime.tryParse(
        row['application_date']?.toString() ?? '',
      );
      final applicationDay =
          row['treatment_date'] ??
          (timestamp == null
              ? null
              : seedDate(
                  timestamp.toUtc().add(const Duration(hours: 5, minutes: 30)),
                ));
      final price = row['inventory_product_id'] == null ? null : row['amount'];
      final product = products[row['inventory_product_id']];
      add({
        'id': 'application:${row['id']}',
        'pond_id': row['pond_id'],
        'date': applicationDay,
        'category':
            row['category_snapshot'] ??
            row['preparation_category_snapshot'] ??
            product?['category'] ??
            'Other',
        'description':
            row['display_name_snapshot'] ?? product?['name'] ?? 'Application',
        'amount': price,
        'quantity': row['quantity'],
        'unit': row['unit'],
        'has_unpriced': price == null,
      });
    }
    for (final row in read(
      'aqualedger.demo.daily_other_expenses.v1',
    ).where((r) => r['deleted'] != true)) {
      add({
        'id': 'expense:${row['id']}',
        'pond_id': row['pond_id'],
        'date': row['expense_date'],
        'category': 'Other expenses',
        'description':
            row['description'] ?? row['daily_input_type'] ?? 'Other expense',
        'amount': row['amount'],
        'has_unpriced': row['amount'] == null,
      });
    }
    final cycles = read(QuickInputRepository.cyclesKey);
    for (final pond in ponds.where(
      (p) => names.containsKey(p.id) && p.stockingDate != null,
    )) {
      if (!cycles.any(
        (c) =>
            c['pond_id'] == pond.id &&
            c['stocking_date'] == seedDate(pond.stockingDate!),
      )) {
        cycles.add({...pond.data, 'pond_id': pond.id});
      }
    }
    for (final cycle in cycles) {
      for (final cost in {
        'PL': 'total_pl_price_rupees',
        'Transportation': 'transportation_other_expenses_rupees',
        'Other expenses': 'other_expenses_rupees',
      }.entries) {
        final amount = cycle[cost.value] as num?;
        if (amount == null || amount == 0) continue;
        add({
          'id':
              'initial:${cycle['pond_id']}:${cycle['stocking_date']}:${cost.key}',
          'pond_id': cycle['pond_id'],
          'date': cycle['stocking_date'],
          'category': cost.key,
          'description': cost.key == 'PL'
              ? 'PL stocking cost (including allocated transport)'
              : cost.key,
          'amount': amount,
          'has_unpriced': false,
        });
      }
    }
    final now = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    final current = seedDate(DateTime(now.year, now.month));
    final selectedDate = month == null ? now : DateTime.parse(month);
    final selected = seedDate(DateTime(selectedDate.year, selectedDate.month));
    final months = {
      current,
      selected,
      for (final row in records) '${row['date'].toString().substring(0, 7)}-01',
    }.toList()..sort((a, b) => b.compareTo(a));
    final monthly =
        records
            .where(
              (r) => r['date'].toString().startsWith(selected.substring(0, 7)),
            )
            .toList()
          ..sort(
            (a, b) => b['date'].toString().compareTo(a['date'].toString()),
          );
    final summaries = <String, Map<String, dynamic>>{};
    for (final row in monthly) {
      final pond = summaries.putIfAbsent(
        row['pond_id'] as String,
        () => {
          'pond_id': row['pond_id'],
          'pond_name': row['pond_name'],
          'total_cost': 0.0,
          'entry_count': 0,
          'has_unpriced': false,
        },
      );
      pond['total_cost'] =
          (pond['total_cost'] as num) + (row['amount'] as num? ?? 0);
      pond['entry_count'] = (pond['entry_count'] as int) + 1;
      pond['has_unpriced'] =
          pond['has_unpriced'] == true || row['has_unpriced'] == true;
    }
    final totals = summaries.values.toList()
      ..sort(
        (a, b) =>
            a['pond_name'].toString().compareTo(b['pond_name'].toString()),
      );
    return StoreMonthlyConsumption({
      'month': selected,
      'months': months,
      'can_view_financials': true,
      'partial_access': false,
      'ponds': totals,
      'entries': pondId == null
          ? []
          : monthly.where((r) => r['pond_id'] == pondId).toList(),
    });
  }
}
