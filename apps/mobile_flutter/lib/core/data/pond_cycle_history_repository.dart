import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../domain/store_product_name.dart';
import '../models/models.dart';
import 'pond_overview_repository.dart';
import 'quick_input_repository.dart';
import 'session_provider.dart';
import 'demo_store_transfers.dart';

typedef PondCycleKey = ({String pondId, String cycleId});

final pondCycleHistoryRepositoryProvider = Provider((ref) {
  ref.watch(authUserIdProvider);
  return PondCycleHistoryRepository();
});

final pondCycleHistoryProvider = FutureProvider.autoDispose
    .family<PondCycleArchive, PondCycleKey>((ref, key) {
      return ref
          .watch(pondCycleHistoryRepositoryProvider)
          .load(key.pondId, key.cycleId);
    }, retry: (_, _) => null);

/// A selected crop's recorded facts. No current pond metrics or market prices
/// are used to reconstruct a completed crop.
class PondCycleArchive {
  const PondCycleArchive({
    required this.cycle,
    required this.history,
    this.transfers = const [],
    this.totalExpenditure,
    this.costsComplete = true,
    this.revenueComplete = true,
  });
  final PondCycle cycle;
  final PondHistory history;
  final List<Map<String, dynamic>> transfers;
  final double? totalExpenditure;
  final bool costsComplete, revenueComplete;
  double get totalHarvestKg =>
      cycle.totalHarvestKg ??
      history.harvestRecords
          .where((entry) => !entry.revenueExcludedFromEstimate)
          .fold<double>(0, (sum, entry) => sum + entry.weightKg);
  double get totalFeedUsed =>
      cycle.totalFeedKg ??
      cycle.previousFeedKg +
          history.feedEntries
              .where(
                (entry) =>
                    cycle.previousFeedThrough == null ||
                    entry.date.isAfter(cycle.previousFeedThrough!),
              )
              .fold<double>(0, (sum, entry) => sum + entry.quantityKg) +
          history.feedTransfers.fold<double>(
            0,
            (sum, entry) =>
                sum + (entry.incoming ? entry.feedKg : -entry.feedKg),
          );

  factory PondCycleArchive.fromJson(
    Map<String, dynamic> data,
    String pondId, {
    bool includeRecordedFeedPrices = false,
  }) {
    final cycleRow = Map<String, dynamic>.from(data['cycle'] as Map);
    final cycle = PondCycle.fromRow(cycleRow);
    List<Map<String, dynamic>> rows(String key) => (data[key] as List? ?? [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    double number(Object? value) {
      final result = value is num
          ? value.toDouble()
          : value is String
          ? double.tryParse(value)
          : null;
      if (result == null || !result.isFinite) {
        throw const FormatException(
          'A saved cycle value could not be verified. Please try again.',
        );
      }
      return result;
    }

    double? optional(Object? value) => value == null ? null : number(value);
    String? storeName(Map<String, dynamic> row, String? name) =>
        row['inventory_product_id'] == null || name == null
        ? name
        : formatStoreProductName(name);
    DateTime date(Object? value) => DateTime.parse(value as String);
    final transfers = rows('transfers');
    final feedTransfers = transfers.map((row) {
      final incoming = row['destination_pond_id'] == pondId;
      return PondFeedTransferHistoryEntry(
        date: date(row['shift_date']),
        otherPondName:
            row['other_pond_name'] as String? ??
            (incoming
                    ? row['source_pond_name'] ?? row['source_name_snapshot']
                    : row['destination_pond_name'] ??
                          row['destination_name_snapshot'])
                as String? ??
            'Another pond',
        incoming: incoming,
        feedKg: number(row['inherited_feed_kg']),
        cropId: cycle.id,
        shiftedPl: (row['pl_shifted'] as num?)?.toInt(),
        sourceRemainingPlBefore: (row['source_remaining_pl_before'] as num?)
            ?.toInt(),
      );
    }).toList();
    final finances = data['financials'] is Map
        ? Map<String, dynamic>.from(data['financials'] as Map)
        : null;
    final costsComplete =
        finances?['costs_complete'] == true &&
        !rows('feeds').any(
          (row) =>
              number(row['quantity_kg']) > 0 &&
              (row['inventory_product_id'] == null ||
                  row['cost_snapshot'] == null),
        ) &&
        !rows('applications').any(
          (row) => row['inventory_product_id'] == null || row['amount'] == null,
        );
    final expenses = rows('expenses')
        .map(
          (row) => PondExpenseHistoryEntry(
            date: date(row['expense_date'] ?? row['date']),
            category: row['category'] as String? ?? 'Other',
            description: row['description'] as String?,
            dailyInputType: row['daily_input_type'] as String?,
            amountRupees: number(row['amount'] ?? row['amount_rupees']),
          ),
        )
        .toList();
    final stocks = rows('stockings')
        .map(
          (row) => PondStockingHistoryEntry(
            stockingDate: date(row['stocking_date']),
            supplierName:
                row['supplier_name'] as String? ??
                cycle.hatchery ??
                'Not recorded',
            sourceKind: row['source_kind'] as String? ?? 'MANUAL',
            purchasedPl: (row['purchased_pl'] as num?)?.toInt() ?? 0,
            bonusPl: (row['bonus_pl'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();
    return PondCycleArchive(
      cycle: cycle,
      transfers: transfers,
      costsComplete: costsComplete,
      revenueComplete: finances?['has_unpriced_harvests'] != true,
      totalExpenditure: finances == null
          ? null
          : optional(finances['total_expenditure']),
      history: PondHistory(
        currentCropStartDate: cycle.stockingDate,
        currentCultureOriginDate: cycle.cultureOriginDate,
        cropCycles: [
          PondCropHistoryEntry(
            stockingDate: cycle.stockingDate,
            cultureOriginDate: cycle.cultureOriginDate,
            closedAt: cycle.closedAt,
            batchMonth: cycle.batchMonth,
            stockings: stocks,
          ),
        ],
        feedEntries: rows('feeds').map((row) {
          final product = row['feed_products'];
          return PondFeedHistoryEntry(
            date: date(row['feed_date']),
            session: (row['session_number'] as num).toInt(),
            quantityKg: number(row['quantity_kg']),
            label: row['session_label'] as String?,
            productName: storeName(
              row,
              row['display_name_snapshot'] as String? ??
                  row['product_name'] as String? ??
                  (product is Map
                      ? [
                          product['brand'],
                          product['product_name'],
                        ].whereType<String>().join(' ')
                      : null),
            ),
            unitPriceRupees: row['inventory_product_id'] == null
                ? null
                : optional(row['unit_price_snapshot']),
            costRupees:
                row['inventory_product_id'] == null &&
                    !includeRecordedFeedPrices
                ? null
                : optional(row['cost_snapshot']),
          );
        }).toList(),
        applications: rows('applications')
            .map(
              (row) => PondApplicationHistoryEntry(
                id: row['id'] as String?,
                date: date(row['treatment_date'] ?? row['application_date']),
                name: storeName(
                  row,
                  row['display_name_snapshot'] as String? ??
                      row['display_name'] as String? ??
                      'Treatment product',
                )!,
                quantity: optional(row['quantity']),
                unit: row['unit'] as String? ?? '',
                amount: row['inventory_product_id'] == null
                    ? null
                    : optional(row['amount']),
                productType: row['product_type'] as String?,
                category:
                    row['category_snapshot'] as String? ??
                    row['category'] as String?,
                notes: row['notes'] as String?,
              ),
            )
            .toList(),
        counts: rows('counts')
            .map(
              (row) => PondCountHistoryEntry(
                date: date(row['sample_date']),
                count: number(row['count_value']),
                sampleWeight: optional(row['sample_weight']),
                sampleQuantity: optional(row['sample_quantity']),
                notes: row['notes'] as String?,
              ),
            )
            .toList(),
        feedDays: rows('feed_days')
            .map(
              (row) => PondFeedDayHistoryEntry(
                date: date(row['feed_date']),
                feedingTime: row['feeding_time'] as String?,
                fasting: row['fasting'] == true,
                notes: row['notes'] as String? ?? '',
              ),
            )
            .toList(),
        feedTransfers: feedTransfers,
        trayChecks: rows('trays')
            .where((row) => row['deleted'] != true)
            .map(PondTrayHistoryEntry.fromJson)
            .toList(),
        waterReports: rows('water_reports')
            .map(
              (row) => PondWaterHistoryEntry(
                date: date(row['report_date']),
                measurements: {
                  for (final entry in row.entries)
                    if (_waterNumbers.contains(entry.key) && entry.value is num)
                      entry.key: number(entry.value),
                },
                notes: row['notes'] as String? ?? '',
                daysOfCulture: (row['days_of_culture'] as num?)?.toInt(),
                shrimpDistress: row['shrimp_distress'] as bool?,
                ammoniaBasis: row['ammonia_basis'] as String?,
                nitriteBasis: row['nitrite_basis'] as String?,
              ),
            )
            .toList(),
        vibrioReports: rows('microbiology_reports')
            .map(
              (row) => PondVibrioHistoryEntry(
                date: date(row['report_date']),
                yellowColonies: number(row['yellow_colonies']),
                greenColonies: number(row['green_colonies']),
                totalVibrioCount: number(
                  row['total_vibrio_count'] ??
                      number(row['yellow_colonies']) +
                          number(row['green_colonies']),
                ),
                totalBacteriaCount: optional(row['total_bacteria_count']),
                notes: row['notes'] as String? ?? '',
              ),
            )
            .toList(),
        harvestRecords: rows('harvests')
            .map(
              (row) => PondHarvestHistoryEntry(
                id: row['id'] as String?,
                revision: row['updated_at'] as String?,
                cropId: row['crop_id'] as String?,
                date: date(row['harvest_date']),
                createdAt: DateTime.tryParse(
                  row['created_at'] as String? ?? '',
                ),
                isPartial: row['is_partial'] == true,
                weightKg: number(row['weight_kg']),
                countPerKg: number(row['count_per_kg']),
                pricePerKg: optional(row['price_per_kg']),
                totalPriceRupees: optional(row['total_price']),
                buyerName: row['buyer_name'] as String?,
                notes: row['notes'] as String? ?? '',
                source: row['source'] as String? ?? 'POND_RECORD',
                status: row['status'] as String?,
                revenueExcludedFromEstimate:
                    row['revenue_excluded_from_estimate'] == true,
              ),
            )
            .toList(),
        financials: finances == null
            ? null
            : PondFinancialHistory(
                seedAndTransportRupees: number(
                  finances['seed_and_transport_rupees'],
                ),
                otherManualExpensesRupees: number(
                  finances['other_manual_expenses_rupees'],
                ),
                totalFeedKg: number(finances['total_feed_kg']),
                totalFeedCostRupees: number(finances['total_feed_cost_rupees']),
                applicationExpensesRupees: number(
                  finances['application_expenses_rupees'],
                ),
                realizedHarvestRevenueRupees: number(
                  finances['realized_harvest_revenue_rupees'],
                ),
                expenses: expenses,
                costsComplete: costsComplete,
                revenueComplete: finances['has_unpriced_harvests'] == null
                    ? null
                    : finances['has_unpriced_harvests'] != true,
                feedCostTransferRupees: number(
                  finances['feed_cost_transfer_rupees'] ?? 0,
                ),
                applicationCostTransferRupees: number(
                  finances['application_cost_transfer_rupees'] ?? 0,
                ),
                seedAndTransportTransferRupees: number(
                  finances['seed_and_transport_transfer_rupees'] ?? 0,
                ),
                otherExpenseTransferRupees: number(
                  finances['other_expense_transfer_rupees'] ?? 0,
                ),
                countPrices: const {},
              ),
      ),
    );
  }
}

const _waterNumbers = {
  'ph',
  'ph_morning',
  'ph_evening',
  'dissolved_oxygen',
  'salinity',
  'temperature',
  'total_alkalinity',
  'carbonates',
  'bicarbonates',
  'calcium',
  'magnesium',
  'total_hardness',
  'potassium',
  'sodium',
  'chloride',
  'total_ammonia',
  'ionised_ammonia',
  'un_ionised_ammonia',
  'nitrites',
  'nitrates',
  'total_green_colonies',
  'total_yellow_colonies',
  'pond_area_acres',
  'water_depth_feet',
};

class PondCycleHistoryRepository {
  PondCycleHistoryRepository({bool? demo, this.client})
    : demo = demo ?? AppConfig.demoMode;
  final bool demo;
  final SupabaseClient? client;

  Future<PondCycleArchive> load(String pondId, String cycleId) async {
    try {
      final data = demo
          ? await _demo(pondId, cycleId)
          : await (client ?? Supabase.instance.client)
                .rpc(
                  'get_pond_cycle_history',
                  params: {'p_pond': pondId, 'p_crop': cycleId},
                )
                .timeout(const Duration(seconds: 30));
      if (data is! Map ||
          data['cycle'] is! Map ||
          (data['cycle'] as Map)['id'] != cycleId ||
          (data['cycle'] as Map)['pond_id'] != pondId) {
        throw const FormatException('This cycle could not be found.');
      }
      return PondCycleArchive.fromJson(Map<String, dynamic>.from(data), pondId);
    } on TimeoutException {
      throw const FormatException(
        'Cycle history is taking too long to load. Please try again.',
      );
    } on PostgrestException catch (error) {
      if (error.code == '42501') {
        throw const FormatException(
          'You do not have access to this pond cycle.',
        );
      }
      if ({
        'PGRST202',
        'PGRST204',
        'PGRST205',
        '42P01',
        '42703',
      }.contains(error.code)) {
        throw const FormatException(
          'Apply the latest database update to view cycle history.',
        );
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _demo(String pondId, String cycleId) async {
    final prefs = await SharedPreferences.getInstance();
    List<Map<String, dynamic>> saved(String key) =>
        (prefs.getStringList(key) ?? [])
            .map((raw) => jsonDecode(raw) as Map<String, dynamic>)
            .toList();
    final cycles = await PondOverviewRepository(demo: true).cycles(pondId);
    final cycle = cycles.where((row) => row.id == cycleId).firstOrNull;
    if (cycle == null) {
      throw const FormatException('This cycle could not be found.');
    }
    final cycleRow =
        saved(QuickInputRepository.cyclesKey)
            .where((row) => row['pond_id'] == pondId && row['id'] == cycleId)
            .firstOrNull ??
        saved(
          QuickInputRepository.pondsKey,
        ).where((row) => row['id'] == pondId).firstOrNull ??
        {};
    final nextStarts =
        cycles
            .where((row) => row.stockingDate.isAfter(cycle.stockingDate))
            .map((row) => row.stockingDate)
            .toList()
          ..sort();
    final start = cycle.stockingDate.toIso8601String().substring(0, 10);
    final end = cycle.closedAt?.toIso8601String().substring(0, 10);
    final next = nextStarts.firstOrNull?.toIso8601String().substring(0, 10);
    bool belongs(Map<String, dynamic> row, String dateKey) {
      if (row['pond_id'] != pondId) return false;
      if (row['crop_id'] != null) return row['crop_id'] == cycleId;
      if (row['preparation_id'] != null) return false;
      final day =
          ((row[dateKey] ??
                      (dateKey == 'feeding_date' ? row['checking_at'] : null))
                  as String?)
              ?.substring(0, 10);
      return day != null &&
          day.compareTo(start) >= 0 &&
          (end == null || day.compareTo(end) <= 0) &&
          (next == null || day.compareTo(next) < 0);
    }

    List<Map<String, dynamic>> select(String key, String day) => saved(
      key,
    ).where((row) => row['deleted'] != true && belongs(row, day)).toList();
    final feeds = select(QuickInputRepository.feedKey, 'feed_date');
    final applications = saved('aqualedger.demo.applications.v1')
        .where(
          (row) => belongs(
            row,
            row['treatment_date'] == null
                ? 'application_date'
                : 'treatment_date',
          ),
        )
        .toList();
    // Preserve category metadata separately from the operational demo ledger.
    // A later catalog edit must not rewrite an already viewed cycle category.
    const categoryKey = 'aqualedger.demo.cycle.application_categories.v1';
    final categorySnapshots = Map<String, dynamic>.from(
      jsonDecode(prefs.getString(categoryKey) ?? '{}') as Map,
    );
    final inventory =
        jsonDecode(
              prefs.getString('aqualedger.demo.inventory.v1') ??
                  '{"products":[]}',
            )
            as Map;
    final products = (inventory['products'] as List? ?? []).whereType<Map>();
    var changedSnapshots = false;
    final categorizedApplications = applications.map((row) {
      if (row.containsKey('category_snapshot')) return row;
      final id = row['id'] as String?;
      if (id == null) return row;
      final inventoryId = row['inventory_product_id'] as String?;
      final previous = categorySnapshots[id];
      if (previous is! Map || previous['inventory_product_id'] != inventoryId) {
        final product = products
            .where((item) => item['id'] == inventoryId)
            .firstOrNull;
        categorySnapshots[id] = {
          'inventory_product_id': inventoryId,
          'category': product?['category'],
        };
        changedSnapshots = true;
      }
      final snapshot = categorySnapshots[id] as Map;
      return {...row, 'category_snapshot': snapshot['category']};
    }).toList();
    if (changedSnapshots) {
      await prefs.setString(categoryKey, jsonEncode(categorySnapshots));
    }
    final harvests = select(
      'aqualedger.demo.pond_harvest_records.v1',
      'harvest_date',
    );
    final transfers = demoStoreTransfers(prefs)
        .where(
          (row) =>
              row['source_crop_id'] == cycleId ||
              row['destination_crop_id'] == cycleId,
        )
        .toList();
    double sum(List<Map<String, dynamic>> rows, String key) =>
        rows.fold<double>(
          0,
          (total, row) => total + (row[key] as num? ?? 0).toDouble(),
        );
    double carried(String key) => transfers.fold<double>(
      0,
      (sum, row) =>
          sum +
          (row['destination_crop_id'] == cycleId ? 1 : -1) *
              (row[key] as num? ?? 0).toDouble(),
    );
    final feedCost =
        sum(
          feeds.where((row) => row['inventory_product_id'] != null).toList(),
          'cost_snapshot',
        ) +
        carried('feed_cost_rupees');
    final treatmentCost =
        sum(
          applications
              .where((row) => row['inventory_product_id'] != null)
              .toList(),
          'amount',
        ) +
        carried('application_cost_rupees');
    final pl = (cycleRow['total_pl_price_rupees'] as num?)?.toDouble() ?? 0;
    final transport =
        (cycleRow['transportation_other_expenses_rupees'] as num?)
            ?.toDouble() ??
        0;
    final openingFeed = (cycleRow['previous_feed_kg'] as num?)?.toDouble() ?? 0;
    final through = cycleRow['previous_feed_through'] as String?;
    final postOpeningFeeds = feeds
        .where(
          (row) =>
              through == null ||
              (row['feed_date'] as String).compareTo(through) > 0,
        )
        .toList();
    final transferredFeed = transfers.fold<double>(
      0,
      (total, row) =>
          total +
          (row['destination_crop_id'] == cycleId ? 1 : -1) *
              (row['inherited_feed_kg'] as num? ?? 0).toDouble(),
    );
    final totalFeedKg =
        openingFeed + sum(postOpeningFeeds, 'quantity_kg') + transferredFeed;
    final dailyExpenses = saved('aqualedger.demo.daily_other_expenses.v1')
        .where(
          (row) =>
              row['pond_id'] == pondId &&
              row['crop_id'] == cycleId &&
              row['deleted'] != true,
        )
        .toList();
    final dailyExpenseTotal = sum(dailyExpenses, 'amount');
    final expenses = [
      ...dailyExpenses,
      if (pl != 0)
        {'expense_date': start, 'category': 'PL purchase', 'amount': pl},
      if (transport != 0)
        {
          'expense_date': start,
          'category': 'Transportation',
          'amount': transport,
        },
    ];
    return {
      'cycle': {
        ...cycleRow,
        'id': cycle.id,
        'pond_id': pondId,
        'cycle_number': cycle.number,
        'stocking_date': start,
        'closed_at': cycle.closedAt?.toIso8601String(),
        'harvest_date': cycle.harvestDate?.toIso8601String(),
        'total_seed': cycle.totalSeed,
        'total_feed_kg': totalFeedKg,
        'total_harvest_kg': sum(harvests, 'weight_kg'),
      },
      'feeds': feeds,
      'applications': categorizedApplications,
      'counts': select('aqualedger.demo.counts.v1', 'sample_date'),
      'feed_days': select('aqualedger.demo.feed_details.v1', 'feed_date'),
      'trays': select('aqualedger.demo.pond_tray_checks.v1', 'feeding_date'),
      'water_reports': select(
        'aqualedger.demo.pond_water_reports.v1',
        'report_date',
      ),
      'microbiology_reports': select(
        'aqualedger.demo.pond_vibrio_reports.v1',
        'report_date',
      ),
      'harvests': harvests,
      'transfers': transfers,
      'expenses': expenses,
      'stockings': saved('aqualedger.demo.seed.stocks.v1')
          .where(
            (row) =>
                row['pond_id'] == pondId &&
                (row['crop_id'] == cycleId ||
                    (row['crop_id'] == null && row['stocking_date'] == start)),
          )
          .toList(),
      'financials': {
        'costs_complete':
            !demoOpeningFeedUnpriced(cycleRow, feeds) &&
            !transfers.any((row) => row['store_costs_complete'] != true) &&
            !feeds.any(
              (row) =>
                  (row['inventory_product_id'] == null ||
                      row['cost_snapshot'] == null) &&
                  (row['quantity_kg'] as num? ?? 0) > 0,
            ) &&
            !applications.any(
              (row) =>
                  row['inventory_product_id'] == null || row['amount'] == null,
            ),
        'has_unpriced_harvests': harvests.any(
          (row) => row['total_price'] == null,
        ),
        'seed_and_transport_rupees': pl + transport,
        'other_manual_expenses_rupees': dailyExpenseTotal,
        'total_feed_kg': totalFeedKg,
        'total_feed_cost_rupees': feedCost,
        'application_expenses_rupees': treatmentCost,
        'feed_cost_transfer_rupees': carried('feed_cost_rupees'),
        'application_cost_transfer_rupees': carried('application_cost_rupees'),
        'realized_harvest_revenue_rupees': sum(harvests, 'total_price'),
        'total_expenditure':
            pl + transport + feedCost + treatmentCost + dailyExpenseTotal,
      },
    };
  }
}
