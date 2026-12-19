import 'session_provider.dart';
import 'farm_workspace.dart';
import 'dart:async';
import 'dart:convert';

import '../domain/crop_feed_accounting.dart';
import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../config/app_config.dart';
import '../domain/pond_boundary.dart';
import '../domain/blind_feed.dart';
import '../domain/quick_input.dart';
import '../domain/pond_insights_protocol.dart';
import '../domain/count_protocol.dart';
import '../domain/calculations.dart';
import '../domain/feed_rules.dart';
import '../domain/store_product_name.dart';
import '../domain/pond_economics.dart';
import '../models/models.dart';
import 'hatchery_join_repository.dart';
import 'seed_repository.dart';
import 'demo_store_transfers.dart';
import 'quick_input_repository.dart';
import 'pond_preparation_repository.dart';

abstract interface class AppRepository {
  Future<List<PondSummary>> farmerPonds();
  Future<FarmerIdentity> farmerIdentity();
  Future<void> updateProfileName(String name);
  Future<PondHistory> pondHistory(String pondId);
  Future<List<ActivityEvent>> activity();
  Future<List<BuyerSummary>> buyers();
  Future<List<HatcherySummary>> hatcheries();
  Future<List<DealSummary>> farmerDeals();
  Future<List<DealSummary>> buyerDeals();
  Future<List<SeedAgreementSummary>> seedAgreements();
  Future<List<HarvestSummary>> harvests();
  Future<List<FeedProductInfo>> feedProducts();
  Future<List<ApplicationCatalogInfo>> applicationCatalog();
  Future<Map<int, DailyFeedSession>> dailyFeedSessions(
    String pondId,
    DateTime date,
  );
  Future<PondInsightsData> pondInsights(String pondId);
  Future<void> saveFeed({
    required String pondId,
    required DateTime date,
    required int session,
    required String feedProductId,
    required double quantityKg,
    required String idempotencyKey,
  });
  Future<void> deleteFeed({
    required String pondId,
    required DateTime date,
    required int session,
  });
  Future<void> saveCount({
    required String pondId,
    required DateTime date,
    required double count,
    String? notes,
  });
  Future<void> saveApplication({
    required String pondId,
    required String? catalogItemId,
    required String displayName,
    required double? quantity,
    required String unit,
    required double? amount,
    DateTime? treatmentDate,
    String? productType,
  });
  Future<void> createDeal({
    required String pondId,
    required String buyerId,
    required double expectedCount,
    required double indicativePrice,
    required String paymentType,
  });
  Future<void> respondDeal({required String dealId, required bool accept});
  Future<void> publishBuyerPrices({
    required Species species,
    required Map<int, double?> prices,
  });
  Future<void> submitHarvest({
    required String harvestId,
    required double count,
    required double weightKg,
    required double pricePerKg,
    String? notes,
  });
  Future<void> acceptHarvest({required String harvestId});
  Future<void> confirmSeedAgreement({required String agreementId});
  Future<void> setHatcheryAvailability({
    required Species species,
    required bool available,
  });
  Future<void> withdrawDeal({required String dealId});
  Future<void> startHarvest({required String dealId});
  Future<void> allocateSeed({
    required String agreementId,
    required String pondId,
    required int quantity,
  });
  Future<void> createPond({
    required String name,
    required Species species,
    required DateTime stockingDate,
    required int purchasedPl,
    required int bonusPl,
    required PondBoundary boundary,
    double survivalPercent,
    String? farmId,
    bool prepareOnly,
    double? totalPlPriceRupees,
    double? transportationOtherExpensesRupees,
  });
  Future<String> createFarmInvitation({
    required String mobile,
    required String role,
    String permissionLevel = 'WRITE',
    List<String> pondIds,
    bool canViewFinancials,
    bool canViewMarket,
  });
  Future<void> claimFarmInvitation({required String code});
}

class DailyFeedSession {
  const DailyFeedSession({
    required this.quantityKg,
    required this.createdAt,
    this.label,
  });
  final String? label;
  final double quantityKg;
  final DateTime? createdAt;
  bool get canCorrect => true;
}

String pondApplicationRecordedAtUtc([DateTime? now]) =>
    (now ?? DateTime.now()).toUtc().toIso8601String();

final appRepositoryProvider = Provider<AppRepository>((ref) {
  ref.watch(authUserIdProvider);
  final farm = ref.watch(activeFarmProvider.future);
  if (AppConfig.demoMode) return DemoAppRepository(farm: farm);
  return SupabaseAppRepository(Supabase.instance.client, farm: farm);
});

class SupabaseAppRepository implements AppRepository {
  SupabaseAppRepository(
    this.db, {
    this.farm,
    this.historyFinancialTimeout = const Duration(seconds: 8),
  });
  final SupabaseClient db;
  final Future<FarmChoice?>? farm;
  final Duration historyFinancialTimeout;
  @override
  Future<FarmerIdentity> farmerIdentity() async {
    final user = db.auth.currentUser;
    if (user == null) {
      return const FarmerIdentity(name: 'Farmer', farmName: 'Your farm');
    }
    final profile = await db
        .from('profiles')
        .select('full_name')
        .eq('id', user.id)
        .maybeSingle();
    final selected = farm == null ? null : await farm;
    String? farmName = selected?.name;
    if (farm == null) {
      final ownedFarms = await db
          .from('farms')
          .select('name')
          .eq('owner_user_id', user.id)
          .isFilter('archived_at', null)
          .order('created_at')
          .limit(1);
      farmName = (ownedFarms as List).isEmpty
          ? null
          : ownedFarms.first['name'] as String?;
      if (farmName == null) {
        final memberships = await db
            .from('farm_members')
            .select('farms(name)')
            .eq('user_id', user.id)
            .eq('status', 'ACTIVE')
            .limit(1);
        if ((memberships as List).isNotEmpty) {
          farmName = memberships.first['farms']?['name'] as String?;
        }
      }
    }
    final metadataName = user.userMetadata?['full_name'] as String?;
    return FarmerIdentity(
      name: (profile?['full_name'] as String? ?? metadataName ?? 'Farmer')
          .trim(),
      farmName: farmName?.trim().isNotEmpty == true
          ? farmName!.trim()
          : 'Your farm',
    );
  }

  @override
  Future<void> updateProfileName(String name) async {
    final normalized = name.trim();
    if (normalized.isEmpty) {
      throw const FormatException('Enter your name.');
    }
    final user = db.auth.currentUser;
    if (user == null) throw const AuthException('Sign in again to continue.');
    await db
        .from('profiles')
        .update({'full_name': normalized})
        .eq('id', user.id);
  }

  static const _historyPageSize = 500;

  Future<List<Map<String, dynamic>>> _allHistoryRows(
    Future<List<Map<String, dynamic>>> Function(int, int) page,
  ) async {
    final all = <Map<String, dynamic>>[];
    var offset = 0;
    while (true) {
      final rows = await page(offset, offset + _historyPageSize - 1);
      all.addAll(rows);
      if (rows.length < _historyPageSize) return all;
      offset += _historyPageSize;
    }
  }

  static const _missingHistorySchemaCodes = {
    '42P01', // Undefined table.
    '42703', // Undefined column.
    'PGRST200', // Embedded relationship missing from schema cache.
    'PGRST204', // Column missing from schema cache.
    'PGRST205', // Table missing from schema cache.
  };

  Future<List<Map<String, dynamic>>> _optionalHistoryRows(
    String section,
    Set<String> unavailableSections,
    Future<List<Map<String, dynamic>>> Function(int, int) page,
  ) async {
    try {
      return await _allHistoryRows(page);
    } on PostgrestException catch (error) {
      if (!_missingHistorySchemaCodes.contains(error.code)) rethrow;
      unavailableSections.add(section);
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> _applicationRows(
    String pondId, {
    required bool includeFinancials,
    required Set<String> unavailableSections,
  }) async {
    final amountColumn = includeFinancials ? ',amount' : '';
    try {
      return await _allHistoryRows(
        (start, end) => db
            .from('pond_application_entries')
            .select(
              'id,inventory_product_id,application_date,treatment_date,product_type,display_name_snapshot,quantity,unit,notes$amountColumn',
            )
            .eq('pond_id', pondId)
            .order('application_date', ascending: false)
            .order('id')
            .range(start, end),
      );
    } on PostgrestException catch (error) {
      // Older databases may not yet have the treatment detail columns.
      if (error.code != '42703' && error.code != 'PGRST204') rethrow;
      unavailableSections.add('Treatment dates and types');
      return _allHistoryRows(
        (start, end) => db
            .from('pond_application_entries')
            .select(
              'id,inventory_product_id,application_date,display_name_snapshot,quantity,unit,notes$amountColumn',
            )
            .eq('pond_id', pondId)
            .order('application_date', ascending: false)
            .order('id')
            .range(start, end),
      );
    }
  }

  Future<({Map<String, dynamic>? data, String? error})> _financialSummary(
    String pondId,
  ) async {
    try {
      final result = await db
          .rpc('get_pond_financials', params: {'p_pond': pondId})
          .timeout(historyFinancialTimeout);
      if (result is List && result.isNotEmpty) {
        return (
          data: Map<String, dynamic>.from(result.first as Map),
          error: null,
        );
      }
      if (result is Map) {
        return (data: Map<String, dynamic>.from(result), error: null);
      }
      return (data: null, error: 'Financial data is not available.');
    } on PostgrestException catch (error) {
      // No financial grant is a distinct state from a zero-rupee balance.
      if (error.code == '42501') return (data: null, error: null);
      if (error.code == 'PGRST202') {
        return (
          data: null,
          error: 'Financial history needs the latest database update.',
        );
      }
      return (data: null, error: 'Financial history could not be loaded.');
    } on TimeoutException {
      return (data: null, error: 'Financial history took too long to load.');
    }
  }

  /// Reference inputs only. Running-cycle totals are loaded through the cycle RPC.
  Future<({double? feedPercent, Map<double, double> prices})>
  pondCycleValuation(String pondId, double? count) async {
    final pond = await db
        .from('ponds')
        .select('species')
        .eq('id', pondId)
        .single();
    final species = pond['species'] as String;
    final values = await Future.wait<dynamic>([
      _currentPriceRows(species),
      _approvedFeedPercent(
        species,
        count == null || count <= 0 ? null : 1000 / count,
      ),
    ]).timeout(historyFinancialTimeout);
    final rows = values[0] as Map<double, Map<String, dynamic>>;
    return (
      feedPercent: values[1] as double?,
      prices: {
        for (final entry in rows.entries)
          entry.key: (entry.value['price_per_kg'] as num).toDouble(),
      },
    );
  }

  Future<Map<double, Map<String, dynamic>>> _currentPriceRows(
    String species,
  ) async {
    final rows = await _allHistoryRows(
      (start, end) => db
          .from('current_reference_shrimp_prices')
          .select(
            'id,count_value,price_per_kg,price_date,market_location,created_at',
          )
          .eq('species', species)
          .eq('market_location', 'India')
          .lte('count_value', 200)
          .order('price_date', ascending: false)
          .order('created_at', ascending: false)
          .order('id', ascending: false)
          .range(start, end),
    );
    final latestByCount = <double, Map<String, dynamic>>{};
    for (final row in rows) {
      final rawCount = row['count_value'];
      final rawPrice = row['price_per_kg'];
      if (rawCount is! num || rawPrice is! num) continue;
      final count = rawCount.toDouble();
      final price = rawPrice.toDouble();
      // Historic/imported rows may contain PostgreSQL NaN. Do not let one
      // malformed anchor crash the whole economics section during build.
      if (row['market_location'] != 'India' ||
          !count.isFinite ||
          count <= 0 ||
          count > 200 ||
          !price.isFinite ||
          price < 0) {
        continue;
      }
      latestByCount.putIfAbsent(count, () => row);
    }
    return latestByCount;
  }

  double? _priceAnchorForCount(
    double? count,
    Map<double, Map<String, dynamic>> prices,
  ) {
    if (count == null) return null;
    return PondEconomics.priceQuoteForCount(
      countPerKg: count,
      countPrices: {
        for (final entry in prices.entries)
          entry.key: (entry.value['price_per_kg'] as num).toDouble(),
      },
    )?.anchorCount;
  }

  Future<double?> _approvedFeedPercent(
    String species,
    double? latestAbwG,
  ) async {
    if (latestAbwG == null || !latestAbwG.isFinite || latestAbwG <= 0) {
      return null;
    }
    final now = DateTime.now().toUtc();
    final abwG = latestAbwG;
    final rows = await _allHistoryRows(
      (start, end) => db
          .from('feed_rules')
          .select(
            'feed_percent,min_abw_g,max_abw_g,effective_from,effective_to,version',
          )
          .eq('species', species)
          .eq('active', true)
          .lte('effective_from', now.toIso8601String())
          .order('version', ascending: false)
          .order('effective_from', ascending: false)
          .order('id')
          .range(start, end),
    );
    for (final row in rows) {
      final rawMin = row['min_abw_g'];
      final rawMax = row['max_abw_g'];
      final rawPercent = row['feed_percent'];
      if (rawMin is! num || rawMax is! num || rawPercent is! num) {
        continue;
      }
      final min = rawMin.toDouble();
      final max = rawMax.toDouble();
      final percent = rawPercent.toDouble();
      if (!min.isFinite ||
          !max.isFinite ||
          !percent.isFinite ||
          min <= 0 ||
          max <= min ||
          percent <= 0 ||
          percent > 100) {
        continue;
      }
      final until = DateTime.tryParse(row['effective_to'] as String? ?? '');
      if (abwG >= min && abwG < max && (until == null || until.isAfter(now))) {
        return percent;
      }
    }
    return null;
  }

  @override
  Future<PondHistory> pondHistory(String pondId) async {
    try {
      return await _loadPondHistory(pondId);
    } on PostgrestException catch (error) {
      if (const {
        '42P01',
        '42703',
        'PGRST200',
        'PGRST204',
        'PGRST205',
      }.contains(error.code)) {
        throw const FormatException(
          'Pond history is unavailable because the app and database are out of sync. Please contact support.',
        );
      }
      rethrow;
    }
  }

  Future<PondHistory> _loadPondHistory(String pondId) async {
    final pond = await db
        .from('ponds')
        .select('species,culture_origin_date')
        .eq('id', pondId)
        .single();
    final species = pond['species'] as String;
    final financialAccess = await _financialSummary(pondId);
    final financialSummary = financialAccess.data;
    var financialError = financialAccess.error;
    final canViewFinancials = financialSummary != null;
    final unavailableSections = <String>{};
    // pond_feed_entries grants farmers operational columns only. Financial
    // totals come from get_pond_financials, which checks financial permission.
    final feedColumns =
        'id,crop_id,inventory_product_id,feed_date,session_number,session_label,quantity_kg,feed_products(brand,product_name)';
    final harvestColumns =
        'harvest_date,created_at,is_partial,weight_kg,count_per_kg,notes${canViewFinancials ? ',price_per_kg,total_price,buyer_name' : ''}';

    final results = await Future.wait<dynamic>([
      _allHistoryRows(
        (start, end) => db
            .from('pond_feed_entries')
            .select(feedColumns)
            .eq('pond_id', pondId)
            .order('feed_date', ascending: false)
            .order('session_number')
            .range(start, end),
      ),
      _applicationRows(
        pondId,
        includeFinancials: canViewFinancials,
        unavailableSections: unavailableSections,
      ),
      _allHistoryRows(
        (start, end) => db
            .from('count_samples')
            .select(
              'id,crop_id,sample_date,count_value,average_body_weight_g,sample_weight,sample_quantity,notes',
            )
            .eq('pond_id', pondId)
            .order('sample_date')
            .range(start, end),
      ),
      _optionalHistoryRows(
        'Feed details',
        unavailableSections,
        (start, end) => db
            .from('pond_feed_day_details')
            .select('feed_date,feeding_time,fasting,notes')
            .eq('pond_id', pondId)
            .order('feed_date', ascending: false)
            .range(start, end),
      ),
      _optionalHistoryRows(
        'Feeding tray',
        unavailableSections,
        (start, end) => db
            .from('pond_tray_checks')
            .select()
            .eq('pond_id', pondId)
            .order('created_at', ascending: false)
            .order('id')
            .range(start, end),
      ),
      _optionalHistoryRows(
        'Water reports',
        unavailableSections,
        (start, end) => db
            .from('pond_water_reports')
            .select()
            .eq('pond_id', pondId)
            .order('report_date', ascending: false)
            .order('id')
            .range(start, end),
      ),
      _optionalHistoryRows(
        'Vibrio reports',
        unavailableSections,
        (start, end) => db
            .from('pond_vibrio_reports')
            .select(
              'report_date,yellow_colonies,green_colonies,total_vibrio_count,total_bacteria_count,notes',
            )
            .eq('pond_id', pondId)
            .order('report_date', ascending: false)
            .order('id')
            .range(start, end),
      ),
      _optionalHistoryRows(
        'Crop cycles',
        unavailableSections,
        (start, end) => db
            .from('pond_crop_cycles')
            .select(
              'id,stocking_date,culture_origin_date,closed_at,batch_month,previous_feed_kg,previous_feed_through',
            )
            .eq('pond_id', pondId)
            .order('closed_at', ascending: false, nullsFirst: true)
            .order('stocking_date', ascending: false)
            .order('created_at', ascending: false)
            .order('id', ascending: false)
            .order('id')
            .range(start, end),
      ),
      _optionalHistoryRows(
        'Seed stocking',
        unavailableSections,
        (start, end) => db
            .from('pond_seed_stockings')
            .select(
              'crop_id,stocking_date,supplier_name,source_kind,purchased_pl,bonus_pl',
            )
            .eq('pond_id', pondId)
            .order('closed_at', ascending: false, nullsFirst: true)
            .order('stocking_date', ascending: false)
            .order('created_at', ascending: false)
            .order('id', ascending: false)
            .order('id')
            .range(start, end),
      ),
      _optionalHistoryRows(
        'Pond harvests',
        unavailableSections,
        (start, end) => db
            .from('pond_harvest_records')
            .select(harvestColumns)
            .eq('pond_id', pondId)
            .order('harvest_date', ascending: false)
            .order('id')
            .range(start, end),
      ),
      _allHistoryRows(
        (start, end) => db
            .from('harvests')
            .select(
              'id,harvest_date,created_at,status,harvest_finalizations(final_count,final_weight_kg${canViewFinancials ? ',final_price_per_kg,revenue' : ''})${canViewFinancials ? ',buyer_deals(buyer_profiles(company_name))' : ''}',
            )
            .eq('pond_id', pondId)
            .eq('status', 'COMPLETED')
            .order('harvest_date', ascending: false)
            .order('id')
            .range(start, end),
      ),
      _optionalHistoryRows(
        'Nursery transfers',
        unavailableSections,
        (start, end) => db
            .from('pond_nursery_transfers')
            .select(
              'id,source_pond_id,source_crop_id,destination_pond_id,destination_crop_id,shift_date,pl_shifted,source_remaining_pl_before,inherited_feed_kg',
            )
            .or('source_pond_id.eq.$pondId,destination_pond_id.eq.$pondId')
            .order('shift_date', ascending: false)
            .order('id')
            .range(start, end),
      ),
    ]);
    final feedRows = results[0] as List<Map<String, dynamic>>;
    final applicationRows = results[1] as List<Map<String, dynamic>>;
    final countRows = results[2] as List<Map<String, dynamic>>;
    final feedDayRows = results[3] as List<Map<String, dynamic>>;
    final trayRows = results[4] as List<Map<String, dynamic>>;
    final waterRows = results[5] as List<Map<String, dynamic>>;
    final vibrioRows = results[6] as List<Map<String, dynamic>>;
    final cropRows = results[7] as List<Map<String, dynamic>>;
    final stockingRows = results[8] as List<Map<String, dynamic>>;
    final harvestRows = results[9] as List<Map<String, dynamic>>;
    final formalRows = results[10] as List<Map<String, dynamic>>;
    final transferRows = results[11] as List<Map<String, dynamic>>;
    // The full history spans crops. Current economics use only samples
    // collected during the latest crop, including when it is closed.
    final currentCropStartDate = cropRows.isEmpty
        ? null
        : DateTime.parse(cropRows.first['stocking_date'] as String);
    final currentCropId = cropRows.isEmpty
        ? null
        : cropRows.first['id'] as String;
    final otherPondIds = <String>{
      for (final row in transferRows)
        if (row['source_pond_id'] == pondId)
          row['destination_pond_id'] as String
        else
          row['source_pond_id'] as String,
    };
    final otherPondRows = otherPondIds.isEmpty
        ? const <Map<String, dynamic>>[]
        : await db
              .from('ponds')
              .select('id,name')
              .inFilter('id', otherPondIds.toList());
    final otherPondNames = {
      for (final row in otherPondRows)
        row['id'] as String: row['name'] as String,
    };
    final feedTransfers = transferRows.map((row) {
      final incoming = row['destination_pond_id'] == pondId;
      final otherId = incoming
          ? row['source_pond_id'] as String
          : row['destination_pond_id'] as String;
      return PondFeedTransferHistoryEntry(
        date: DateTime.parse(row['shift_date'] as String),
        otherPondName: otherPondNames[otherId] ?? 'Another pond',
        incoming: incoming,
        feedKg: (row['inherited_feed_kg'] as num).toDouble(),
        cropId: incoming
            ? row['destination_crop_id'] as String
            : row['source_crop_id'] as String,
        shiftedPl: (row['pl_shifted'] as num).toInt(),
        sourceRemainingPlBefore: (row['source_remaining_pl_before'] as num)
            .toInt(),
      );
    }).toList();
    Map<String, dynamic>? currentCropCountRow;
    if (currentCropStartDate != null) {
      for (final row in countRows) {
        final sampleDate = DateTime.parse(row['sample_date'] as String);
        if ((row['crop_id'] == null || row['crop_id'] == currentCropId) &&
            !sampleDate.isBefore(currentCropStartDate)) {
          currentCropCountRow = row;
        }
      }
    }

    Map<String, dynamic>? currentCycleFinancials;
    // Financial columns are deliberately not exposed by the operational feed
    // query. The cycle RPC supplies saved item costs and category snapshots.
    if (canViewFinancials && currentCropId != null) {
      try {
        final detail = await db
            .rpc(
              'get_pond_cycle_history',
              params: {'p_pond': pondId, 'p_crop': currentCropId},
            )
            .timeout(historyFinancialTimeout);
        if (detail is Map) {
          if (detail['financials'] is Map) {
            currentCycleFinancials = Map<String, dynamic>.from(
              detail['financials'] as Map,
            );
          }
          final feedDetails = detail['feeds'];
          if (feedDetails is List) {
            final prices = <String, Map>{
              for (final value in feedDetails)
                if (value is Map && value['id'] is String)
                  value['id'] as String: value,
            };
            for (final row in feedRows) {
              final price = prices[row['id']];
              if (price != null) {
                row['unit_price_snapshot'] = price['unit_price_snapshot'];
                row['cost_snapshot'] = price['cost_snapshot'];
              }
            }
          }
          final applicationDetails = detail['applications'];
          if (applicationDetails is List) {
            final categories = <String, Map>{
              for (final value in applicationDetails)
                if (value is Map && value['id'] is String)
                  value['id'] as String: value,
            };
            for (final row in applicationRows) {
              final snapshot = categories[row['id']];
              if (snapshot != null) {
                // A captured null is intentionally unknown: never infer a
                // historical category from a product's current catalog value.
                row['category_snapshot'] =
                    snapshot.containsKey('category_snapshot')
                    ? snapshot['category_snapshot']
                    : snapshot['category'];
              }
            }
          }
        }
        if (detail is Map && detail['harvests'] is List) {
          final buyers = <String, Map>{
            for (final value in detail['harvests'] as List)
              if (value is Map && value['id'] is String)
                value['id'] as String: value,
          };
          for (final row in formalRows) {
            final saved = buyers[row['id']];
            if (saved != null && saved['buyer_name'] is String) {
              row['buyer_name'] = saved['buyer_name'];
            }
          }
        }
      } on TimeoutException catch (_) {
        // A slow financial detail request must not hide operational history.
      } on PostgrestException catch (_) {
        // Older servers can still show operational history and known totals.
      }
    }

    final feeds = feedRows.map((row) {
      final product = row['feed_products'];
      final name = product is Map
          ? [product['brand'], product['product_name']]
                .whereType<String>()
                .where((part) => part.trim().isNotEmpty)
                .join(' ')
          : '';
      return PondFeedHistoryEntry(
        date: DateTime.parse(row['feed_date'] as String),
        session: (row['session_number'] as num).toInt(),
        label: row['session_label'] as String?,
        quantityKg: (row['quantity_kg'] as num).toDouble(),
        productName: name.isEmpty
            ? null
            : row['inventory_product_id'] == null
            ? name
            : formatStoreProductName(name),
        unitPriceRupees: row['inventory_product_id'] == null
            ? null
            : (row['unit_price_snapshot'] as num?)?.toDouble(),
        costRupees: row['inventory_product_id'] == null
            ? null
            : (row['cost_snapshot'] as num?)?.toDouble(),
      );
    }).toList();
    final applications = applicationRows
        .map(
          (row) => PondApplicationHistoryEntry(
            id: row['id'] as String?,
            date: row['treatment_date'] == null
                ? DateTime.parse(row['application_date'] as String).toLocal()
                : DateTime.parse(row['treatment_date'] as String),
            name: row['inventory_product_id'] == null
                ? row['display_name_snapshot'] as String
                : formatStoreProductName(
                    row['display_name_snapshot'] as String,
                  ),
            quantity: (row['quantity'] as num?)?.toDouble(),
            unit: row['unit'] as String,
            amount: row['inventory_product_id'] == null
                ? null
                : (row['amount'] as num?)?.toDouble(),
            productType: row['product_type'] as String?,
            category: row['category_snapshot'] as String?,
            notes: row['notes'] as String?,
          ),
        )
        .toList();
    final counts = countRows.map((row) {
      return PondCountHistoryEntry(
        date: DateTime.parse(row['sample_date'] as String),
        count: (row['count_value'] as num).toDouble(),
        sampleWeight: (row['sample_weight'] as num?)?.toDouble(),
        sampleQuantity: (row['sample_quantity'] as num?)?.toDouble(),
        notes: row['notes'] as String?,
      );
    }).toList();
    final feedDays = feedDayRows
        .map(
          (row) => PondFeedDayHistoryEntry(
            date: DateTime.parse(row['feed_date'] as String),
            feedingTime: row['feeding_time'] as String?,
            fasting: row['fasting'] == true,
            notes: row['notes'] as String? ?? '',
          ),
        )
        .toList();
    final trays = trayRows
        .map((row) => PondTrayHistoryEntry.fromJson(row))
        .toList();
    const waterNumbers = [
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
    ];
    final waterReports = waterRows
        .map(
          (row) => PondWaterHistoryEntry(
            date: DateTime.parse(row['report_date'] as String),
            measurements: {
              for (final key in waterNumbers)
                if (row[key] is num) key: (row[key] as num).toDouble(),
            },
            notes: row['notes'] as String? ?? '',
            daysOfCulture: (row['days_of_culture'] as num?)?.toInt(),
            shrimpDistress: row['shrimp_distress'] as bool?,
            ammoniaBasis: row['ammonia_basis'] as String?,
            nitriteBasis: row['nitrite_basis'] as String?,
          ),
        )
        .toList();
    final vibrioReports = vibrioRows
        .map(
          (row) => PondVibrioHistoryEntry(
            date: DateTime.parse(row['report_date'] as String),
            yellowColonies: (row['yellow_colonies'] as num).toDouble(),
            greenColonies: (row['green_colonies'] as num).toDouble(),
            totalVibrioCount: (row['total_vibrio_count'] as num).toDouble(),
            totalBacteriaCount: (row['total_bacteria_count'] as num?)
                ?.toDouble(),
            notes: row['notes'] as String? ?? '',
          ),
        )
        .toList();
    final cycles = cropRows
        .map(
          (row) => PondCropHistoryEntry(
            batchMonth: DateTime.tryParse(row['batch_month'] as String? ?? ''),
            stockingDate: DateTime.parse(row['stocking_date'] as String),
            cultureOriginDate: DateTime.tryParse(
              row['culture_origin_date'] as String? ?? '',
            ),
            closedAt: DateTime.tryParse(
              row['closed_at'] as String? ?? '',
            )?.toLocal(),
            stockings: stockingRows
                .where((stock) => stock['crop_id'] == row['id'])
                .map(
                  (stock) => PondStockingHistoryEntry(
                    stockingDate: DateTime.parse(
                      stock['stocking_date'] as String,
                    ),
                    supplierName: stock['supplier_name'] as String,
                    sourceKind: stock['source_kind'] as String,
                    purchasedPl: (stock['purchased_pl'] as num).toInt(),
                    bonusPl: (stock['bonus_pl'] as num).toInt(),
                  ),
                )
                .toList(),
          ),
        )
        .toList();
    final quickHarvests = harvestRows
        .map(
          (row) => PondHarvestHistoryEntry(
            id: row['id'] as String?,
            revision: row['updated_at'] as String?,
            cropId: row['crop_id'] as String?,
            date: DateTime.parse(row['harvest_date'] as String),
            createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
            isPartial: row['is_partial'] == true,
            weightKg: (row['weight_kg'] as num).toDouble(),
            countPerKg: (row['count_per_kg'] as num).toDouble(),
            pricePerKg: (row['price_per_kg'] as num?)?.toDouble(),
            totalPriceRupees: (row['total_price'] as num?)?.toDouble(),
            buyerName: row['buyer_name'] as String?,
            notes: row['notes'] as String? ?? '',
          ),
        )
        .toList();

    PondFinancialHistory? financials;
    final allHarvests = <PondHarvestHistoryEntry>[...quickHarvests];
    final quickDates = quickHarvests
        .map((entry) => entry.date.toIso8601String().substring(0, 10))
        .toSet();
    var overlappingFormalRevenue = false;
    var formalRevenue = 0.0;
    for (final row in formalRows) {
      final rawFinal = row['harvest_finalizations'];
      final finalization = rawFinal is Map
          ? Map<String, dynamic>.from(rawFinal)
          : rawFinal is List && rawFinal.isNotEmpty
          ? Map<String, dynamic>.from(rawFinal.first as Map)
          : null;
      if (finalization == null) continue;
      final day = row['harvest_date'] as String;
      final overlap = quickDates.contains(day);
      final revenue = (finalization['revenue'] as num?)?.toDouble();
      if (revenue != null && overlap) {
        overlappingFormalRevenue = true;
      } else {
        formalRevenue += revenue ?? 0;
      }
      final rawDeal = row['buyer_deals'];
      final deal = rawDeal is Map
          ? rawDeal
          : rawDeal is List
          ? rawDeal.whereType<Map>().firstOrNull
          : null;
      final rawBuyer = deal?['buyer_profiles'];
      final buyer = rawBuyer is Map
          ? rawBuyer
          : rawBuyer is List
          ? rawBuyer.whereType<Map>().firstOrNull
          : null;
      final buyerName = canViewFinancials
          ? (row['buyer_name'] ?? buyer?['company_name']) as String?
          : null;
      allHarvests.add(
        PondHarvestHistoryEntry(
          date: DateTime.parse(day),
          createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
          isPartial: false,
          weightKg: (finalization['final_weight_kg'] as num).toDouble(),
          countPerKg: (finalization['final_count'] as num).toDouble(),
          pricePerKg: (finalization['final_price_per_kg'] as num?)?.toDouble(),
          totalPriceRupees: revenue,
          buyerName: buyerName,
          notes: '',
          source: 'DEAL_FINALIZATION',
          status: row['status'] as String?,
          revenueExcludedFromEstimate: revenue != null && overlap,
        ),
      );
    }
    if (canViewFinancials) {
      try {
        final money = financialSummary;
        final financialResults = await Future.wait<dynamic>([
          _allHistoryRows(
            (start, end) => db
                .from('manual_expenses')
                .select()
                .eq('pond_id', pondId)
                .order('expense_date', ascending: false)
                .order('id')
                .range(start, end),
          ),
          _currentPriceRows(species),
          _approvedFeedPercent(
            species,
            (currentCropCountRow?['average_body_weight_g'] as num?)?.toDouble(),
          ),
          _allHistoryRows(
            (start, end) => db
                .from('pond_nursery_transfer_allocations')
                .select(
                  'transfer_id,source_pond_id,source_crop_id,destination_pond_id,destination_crop_id,feed_cost_rupees,pl_cost_rupees,transport_cost_rupees,application_cost_rupees,other_cost_rupees',
                )
                .or('source_pond_id.eq.$pondId,destination_pond_id.eq.$pondId')
                .order('transfer_id')
                .range(start, end),
          ),
        ]).timeout(historyFinancialTimeout);
        final manualRows = financialResults[0] as List<Map<String, dynamic>>;
        final currentPriceRows =
            financialResults[1] as Map<double, Map<String, dynamic>>;
        final feedPercent = financialResults[2] as double?;
        final allocationRows =
            financialResults[3] as List<Map<String, dynamic>>;
        double transferDelta(String field) =>
            allocationRows.fold<double>(0, (sum, row) {
              final incoming =
                  row['destination_pond_id'] == pondId &&
                  row['destination_crop_id'] == currentCropId;
              final outgoing =
                  row['source_pond_id'] == pondId &&
                  row['source_crop_id'] == currentCropId;
              final amount = (row[field] as num?)?.toDouble() ?? 0;
              return sum + (incoming ? amount : 0) - (outgoing ? amount : 0);
            });
        final feedCostTransfer = transferDelta('feed_cost_rupees');
        final applicationCostTransfer = transferDelta(
          'application_cost_rupees',
        );
        final seedAndTransportTransfer =
            transferDelta('pl_cost_rupees') +
            transferDelta('transport_cost_rupees');
        final otherExpenseTransfer = transferDelta('other_cost_rupees');
        PondExpenseHistoryEntry expenseFromRow(Map<String, dynamic> row) =>
            PondExpenseHistoryEntry(
              date: DateTime.parse(row['expense_date'] as String),
              category: row['category'] as String,
              description: row['description'] as String?,
              dailyInputType: row['daily_input_type'] as String?,
              amountRupees: (row['amount'] as num).toDouble(),
            );
        final expenses = manualRows.map(expenseFromRow).toList();
        final closedAt = cropRows.isEmpty
            ? null
            : DateTime.tryParse(cropRows.first['closed_at'] as String? ?? '');
        final closedIndia = closedAt?.toUtc().add(
          const Duration(hours: 5, minutes: 30),
        );
        final currentCropEndDate = closedIndia == null
            ? null
            : DateTime(closedIndia.year, closedIndia.month, closedIndia.day);
        final hasPreviousCrop =
            currentCropStartDate != null &&
            cropRows.any(
              (row) => DateTime.parse(
                row['stocking_date'] as String,
              ).isBefore(currentCropStartDate),
            );
        bool belongsToCurrentCrop(Map<String, dynamic> row) {
          final linkedCrop = row['crop_id'];
          if (linkedCrop != null && linkedCrop != currentCropId) return false;
          if (currentCropStartDate == null) return true;
          final day = DateTime.parse(row['expense_date'] as String);
          if (currentCropEndDate != null && day.isAfter(currentCropEndDate)) {
            return false;
          }
          // Original pond setup expenses can precede the first stocking date.
          return !hasPreviousCrop || !day.isBefore(currentCropStartDate);
        }

        final currentExpenses = manualRows
            .where(belongsToCurrentCrop)
            .map(expenseFromRow);
        bool isSeedOrTransport(PondExpenseHistoryEntry expense) {
          final category = expense.category.toLowerCase();
          return category.contains('seed') ||
              category.contains('pl purchase') ||
              category.contains('transport');
        }

        final seedAndTransport =
            currentExpenses
                .where(isSeedOrTransport)
                .fold<double>(0, (sum, row) => sum + row.amountRupees) +
            seedAndTransportTransfer;
        final otherManual =
            currentExpenses
                .where((row) => !isSeedOrTransport(row))
                .fold<double>(0, (sum, row) => sum + row.amountRupees) +
            otherExpenseTransfer;
        final priceMap = {
          for (final entry in currentPriceRows.entries)
            entry.key: (entry.value['price_per_kg'] as num).toDouble(),
        };
        final priceAnchor = _priceAnchorForCount(
          (currentCropCountRow?['count_value'] as num?)?.toDouble(),
          currentPriceRows,
        );
        final priceRow = priceAnchor == null
            ? null
            : currentPriceRows[priceAnchor];
        final quickRevenue = quickHarvests.fold<double>(
          0,
          (sum, harvest) => sum + (harvest.totalPriceRupees ?? 0),
        );
        financials = PondFinancialHistory(
          costsComplete: currentCycleFinancials?['costs_complete'] == true,
          revenueComplete:
              currentCycleFinancials != null &&
              currentCycleFinancials['has_unpriced_harvests'] != true,
          seedAndTransportRupees: seedAndTransport,
          otherManualExpensesRupees: otherManual,
          totalFeedKg: cropFeedTotal(
            through: DateTime.now(),
            openingKg: cropRows.isEmpty
                ? null
                : (cropRows.first['previous_feed_kg'] as num?)?.toDouble(),
            openingThrough: cropRows.isEmpty
                ? null
                : DateTime.tryParse(
                    cropRows.first['previous_feed_through'] as String? ?? '',
                  ),
            daily: feedRows
                .where(
                  (row) =>
                      row['crop_id'] == currentCropId ||
                      row['crop_id'] == null &&
                          (currentCropStartDate == null ||
                              !DateTime.parse(
                                row['feed_date'] as String,
                              ).isBefore(currentCropStartDate)),
                )
                .map(
                  (row) => (
                    date: DateTime.parse(row['feed_date'] as String),
                    kg: (row['quantity_kg'] as num).toDouble(),
                  ),
                ),
            movements: feedTransfers
                .where(
                  (entry) =>
                      entry.cropId == currentCropId || currentCropId == null,
                )
                .map(
                  (entry) => (
                    date: entry.date,
                    kg: entry.feedKg * (entry.incoming ? 1 : -1),
                  ),
                ),
          ),
          totalFeedCostRupees: (money['feed_cost'] as num).toDouble(),
          applicationExpensesRupees: (money['application_cost'] as num)
              .toDouble(),
          realizedHarvestRevenueRupees: quickRevenue + formalRevenue,
          expenses: expenses,
          countPrices: priceMap,
          approvedFeedPercent: feedPercent,
          priceAsOf: DateTime.tryParse(
            priceRow?['price_date'] as String? ?? '',
          ),
          priceMarket: priceRow?['market_location'] as String?,
          revenueReconciliationNote: overlappingFormalRevenue
              ? 'A finalized buyer harvest shares a date with a pond harvest record. Its revenue is shown but counted once in this estimate.'
              : null,
          feedCostTransferRupees: feedCostTransfer,
          applicationCostTransferRupees: applicationCostTransfer,
          seedAndTransportTransferRupees: seedAndTransportTransfer,
          otherExpenseTransferRupees: otherExpenseTransfer,
        );
      } on TimeoutException {
        financialError = 'Financial history took too long to load.';
      } on PostgrestException {
        financialError = 'Financial history could not be loaded.';
      } on TypeError {
        financialError = 'Financial history contains an invalid value.';
      } on FormatException {
        financialError = 'Financial history contains an invalid value.';
      }
    }

    allHarvests.sort((a, b) => b.date.compareTo(a.date));
    return PondHistory(
      feedEntries: feeds,
      applications: applications,
      counts: counts,
      feedDays: feedDays,
      feedTransfers: feedTransfers,
      trayChecks: trays,
      waterReports: waterReports,
      vibrioReports: vibrioReports,
      cropCycles: cycles,
      harvestRecords: allHarvests,
      currentCropStartDate: currentCropStartDate,
      currentCultureOriginDate: DateTime.tryParse(
        pond['culture_origin_date'] as String? ?? '',
      ),
      financials: financials,
      financialError: financialError,
      unavailableSections: unavailableSections.toList()..sort(),
    );
  }

  @override
  Future<List<PondSummary>> farmerPonds() async {
    final selected = farm == null ? null : await farm;
    if (farm != null && selected == null) return [];
    var query = db
        .from('ponds')
        .select(
          'id,farm_id,name,species,status,stocking_date,culture_origin_date,closed_at,purchased_pl,bonus_pl,check_tray_count,boundary_geojson,area_square_meters,location_updated_at',
        );
    if (selected != null) query = query.eq('farm_id', selected.id);
    final rows = await query;
    final preparations = await PondPreparationRepository(
      demo: false,
      client: db,
    ).summaries();
    final today = DateTime.now();
    return Future.wait(
      (rows as List).map((row) async {
        final id = row['id'] as String;
        final feeds = await db
            .from('pond_feed_entries')
            .select('quantity_kg')
            .eq('pond_id', id)
            .eq('feed_date', today.toIso8601String().substring(0, 10));
        final currentStart = (row['stocking_date'] as String?) ?? '9999-12-31';
        final counts = await db
            .from('count_samples')
            .select('count_value,sample_date')
            .eq('pond_id', id)
            .gte('sample_date', currentStart)
            .order('sample_date', ascending: false)
            .limit(1);
        final metrics = await db
            .from('pond_metric_snapshots')
            .select('estimated_biomass_kg')
            .eq('pond_id', id)
            .order('calculated_at', ascending: false)
            .limit(1);
        final feed = (feeds as List).fold<double>(
          0,
          (s, e) => s + ((e['quantity_kg'] as num).toDouble()),
        );
        final count = (counts as List).isEmpty
            ? null
            : (counts.first['count_value'] as num).toDouble();
        final countDate = (counts as List).isEmpty
            ? null
            : DateTime.parse(counts.first['sample_date'] as String);
        final age = countDate == null
            ? null
            : DateUtils.dateOnly(
                today,
              ).difference(DateUtils.dateOnly(countDate)).inDays;
        final biomass = (metrics as List).isEmpty
            ? null
            : (metrics.first['estimated_biomass_kg'] as num?)?.toDouble();
        final stocking = DateTime.tryParse(
          row['culture_origin_date'] as String? ??
              row['stocking_date'] as String? ??
              '',
        );
        final doc = stocking == null
            ? 0
            : DateUtils.dateOnly(
                today,
              ).difference(DateUtils.dateOnly(stocking)).inDays;
        final status = PondCountProtocol.status(
          doc: doc,
          latestCount: count,
          countAgeDays: age,
          stocked:
              row['stocking_date'] != null &&
              ((row['purchased_pl'] as num? ?? 0) +
                      (row['bonus_pl'] as num? ?? 0)) >
                  0,
        );
        return PondSummary(
          id: id,
          preparationRecordCount:
              (preparations[id]?['preparation_record_count'] as num?)
                  ?.toInt() ??
              0,
          preparationCostRupees:
              (preparations[id]?['preparation_cost_rupees'] as num?)
                  ?.toDouble(),
          farmId: row['farm_id'],
          purchasedPl: row['purchased_pl'] ?? 0,
          bonusPl: row['bonus_pl'] ?? 0,
          checkTrayCount: (row['check_tray_count'] as num?)?.toInt() ?? 0,
          cycleClosed: (row['status'] ?? 'ACTIVE') != 'ACTIVE',
          cultureStartDate: DateTime.tryParse(
            row['stocking_date'] as String? ?? '',
          ),
          closedAt: DateTime.tryParse(
            row['closed_at'] as String? ?? '',
          )?.toLocal(),
          name: row['name'] as String,
          species: (row['species'] == 'TIGER'
              ? Species.tiger
              : Species.vannamei),
          doc: doc,
          todayFeedKg: feed,
          latestCount: count,
          countAgeDays: age,
          estimatedBiomassKg: doc >= PondCalculations.insightsStartDoc
              ? biomass
              : null,
          status: status,
          boundary: row['boundary_geojson'] == null
              ? null
              : PondBoundary.fromGeoJson(
                  Map<String, dynamic>.from(row['boundary_geojson']),
                ),
          areaSquareMeters: (row['area_square_meters'] as num?)?.toDouble(),
          locationUpdatedAt: DateTime.tryParse(
            row['location_updated_at'] as String? ?? '',
          ),
        );
      }),
    );
  }

  @override
  Future<List<ActivityEvent>> activity() async {
    final rows = await db
        .from('notifications')
        .select('title,body,created_at,type')
        .order('created_at', ascending: false)
        .limit(30);
    return (rows as List)
        .map(
          (e) => ActivityEvent(
            title: e['title'],
            detail: e['body'],
            time: e['created_at'],
            kind: e['type'],
          ),
        )
        .toList();
  }

  @override
  Future<List<BuyerSummary>> buyers() async {
    final rows = await db
        .from('buyer_profiles')
        .select(
          'id,company_name,mobile,location,rating,supports_vannamei,supports_tiger,buyer_prices(species,count_value,price_per_kg,published_at,status)',
        )
        .eq('verification_status', 'VERIFIED')
        .order('rating', ascending: false);
    return (rows as List).where((e) => e['supports_vannamei'] == true).map((e) {
      final pr = <int, double>{};
      String updated = 'No published prices';
      for (final p in (e['buyer_prices'] as List? ?? const [])) {
        if (p['species'] == 'VANNAMEI' &&
            p['status'] == 'PUBLISHED' &&
            p['price_per_kg'] != null) {
          pr[(p['count_value'] as num).round()] = (p['price_per_kg'] as num)
              .toDouble();
          updated = 'Published';
        }
      }
      return BuyerSummary(
        id: e['id'],
        companyName: e['company_name'],
        location: e['location'] ?? '',
        mobile: e['mobile'] ?? '',
        rating: (e['rating'] as num?)?.toDouble() ?? 0,
        species: [if (e['supports_vannamei'] == true) Species.vannamei],
        updatedLabel: updated,
        prices: pr,
      );
    }).toList();
  }

  @override
  Future<List<HatcherySummary>> hatcheries() async {
    final rows = await db
        .from('hatchery_profiles')
        .select(
          'id,company_name,mobile,location,rating,hatchery_species_availability(species,is_available,updated_at)',
        )
        .eq('verification_status', 'VERIFIED')
        .order('rating', ascending: false);
    return (rows as List).map((row) {
      final availability = <Species, bool>{};
      DateTime? updatedAt;
      for (final item
          in (row['hatchery_species_availability'] as List? ?? const [])) {
        if (item['species'] != 'VANNAMEI') continue;
        availability[Species.vannamei] = item['is_available'] == true;
        final candidate = DateTime.tryParse(
          item['updated_at'] as String? ?? '',
        );
        if (candidate != null &&
            (updatedAt == null || candidate.isAfter(updatedAt))) {
          updatedAt = candidate;
        }
      }
      final days = updatedAt == null
          ? null
          : DateUtils.dateOnly(
              DateTime.now(),
            ).difference(DateUtils.dateOnly(updatedAt)).inDays;
      return HatcherySummary(
        id: row['id'],
        companyName: row['company_name'],
        location: row['location'] ?? '',
        mobile: row['mobile'] ?? '',
        rating: (row['rating'] as num?)?.toDouble() ?? 0,
        availability: availability,
        updatedLabel: days == null
            ? 'Availability not updated'
            : days == 0
            ? 'Updated today'
            : 'Updated $days day${days == 1 ? '' : 's'} ago',
      );
    }).toList();
  }

  @override
  Future<List<DealSummary>> farmerDeals() async => _deals(currentFarm: true);
  @override
  Future<List<DealSummary>> buyerDeals() async => _deals();
  Future<List<DealSummary>> _deals({bool currentFarm = false}) async {
    final selected = currentFarm && farm != null ? await farm : null;
    if (currentFarm && farm != null && selected == null) return [];
    var query = db
        .from('buyer_deals')
        .select(
          'id,status,expected_count,indicative_price,ponds!inner(name,farm_id),buyer_profiles(company_name)',
        );
    if (selected != null) query = query.eq('ponds.farm_id', selected.id);
    final rows = await query.order('created_at', ascending: false);
    return (rows as List)
        .map(
          (e) => DealSummary(
            id: e['id'],
            pondName: e['ponds']?['name'] ?? 'Pond',
            counterparty: e['buyer_profiles']?['company_name'] ?? 'Buyer',
            status: e['status'],
            count: (e['expected_count'] as num?)?.toDouble() ?? 0,
            price: (e['indicative_price'] as num?)?.toDouble() ?? 0,
          ),
        )
        .toList();
  }

  @override
  Future<List<SeedAgreementSummary>> seedAgreements() async {
    final selected = farm == null ? null : await farm;
    if (farm != null && selected == null) return [];
    var query = db
        .from('seed_agreements')
        .select(
          'id,species,purchased_seed,bonus_seed,status,farmer_name_snapshot',
        );
    if (selected != null) query = query.eq('farm_id', selected.id);
    final rows = await query.order('created_at', ascending: false);
    return (rows as List)
        .map(
          (e) => SeedAgreementSummary(
            id: e['id'],
            counterparty: e['farmer_name_snapshot'] ?? 'Farmer',
            species: e['species'] == 'TIGER' ? Species.tiger : Species.vannamei,
            purchasedSeed: e['purchased_seed'],
            bonusSeed: e['bonus_seed'],
            status: e['status'],
          ),
        )
        .toList();
  }

  @override
  Future<List<HarvestSummary>> harvests() async {
    final selected = farm == null ? null : await farm;
    if (farm != null && selected == null) return [];
    var query = db
        .from('harvests')
        .select(
          'id,status,harvest_date,buyer_deals!inner(ponds!inner(name,farm_id),buyer_profiles(company_name))',
        );
    if (selected != null) {
      query = query.eq('buyer_deals.ponds.farm_id', selected.id);
    }
    final rows = await query.order('created_at', ascending: false);
    return (rows as List).map((e) {
      final d = e['buyer_deals'] as Map<String, dynamic>?;
      final p = d?['ponds'] as Map<String, dynamic>?;
      final b = d?['buyer_profiles'] as Map<String, dynamic>?;
      return HarvestSummary(
        id: e['id'],
        pondName: p?['name'] ?? 'Pond',
        counterparty: b?['company_name'] ?? 'Transaction party',
        status: e['status'],
        harvestDate: e['harvest_date'],
      );
    }).toList();
  }

  @override
  Future<void> saveFeed({
    required String pondId,
    required DateTime date,
    required int session,
    required String feedProductId,
    required double quantityKg,
    required String idempotencyKey,
  }) async {
    await db.rpc(
      'record_feed',
      params: {
        'p_pond_id': pondId,
        'p_feed_date': date.toIso8601String().substring(0, 10),
        'p_session_number': session,
        'p_feed_product_id': feedProductId,
        'p_quantity_kg': quantityKg,
        'p_idempotency_key': idempotencyKey,
      },
    );
  }

  @override
  Future<void> deleteFeed({
    required String pondId,
    required DateTime date,
    required int session,
  }) async {
    await db.rpc(
      'delete_feed',
      params: {
        'p_pond_id': pondId,
        'p_feed_date': date.toIso8601String().substring(0, 10),
        'p_session_number': session,
      },
    );
  }

  @override
  Future<void> saveCount({
    required String pondId,
    required DateTime date,
    required double count,
    String? notes,
  }) async {
    PondCountProtocol.validateSampleCount(count);
    await db.from('count_samples').upsert({
      'pond_id': pondId,
      'crop_id': await QuickInputRepository(
        demo: false,
        client: db,
      ).currentFeedCropId(pondId),
      'sample_date': date.toIso8601String().substring(0, 10),
      'count_value': count,
      'notes': notes?.trim(),
      'entered_by': db.auth.currentUser!.id,
    }, onConflict: 'pond_id,crop_id,sample_date');
  }

  @override
  Future<void> createDeal({
    required String pondId,
    required String buyerId,
    required double expectedCount,
    required double indicativePrice,
    required String paymentType,
  }) async {
    await db.rpc(
      'create_buyer_deal',
      params: {
        'p_pond_id': pondId,
        'p_buyer_id': buyerId,
        'p_expected_count': expectedCount,
        'p_indicative_price': indicativePrice,
        'p_payment_type': paymentType,
      },
    );
  }

  @override
  Future<List<FeedProductInfo>> feedProducts() async {
    final rows = await db
        .from('feed_products')
        .select('id,brand,product_name')
        .eq('platform_managed', true)
        .eq('active', true)
        .or('species_scope.is.null,species_scope.eq.VANNAMEI')
        .order('brand');
    return (rows as List)
        .map(
          (e) => FeedProductInfo(
            id: e['id'] as String,
            label: '${e['brand']} · ${e['product_name']}',
          ),
        )
        .toList();
  }

  @override
  Future<List<ApplicationCatalogInfo>> applicationCatalog() async {
    final rows = await db
        .from('application_catalog_items')
        .select('id,name,default_unit')
        .eq('active', true)
        .order('sort_order')
        .order('name');
    return (rows as List)
        .map(
          (row) => ApplicationCatalogInfo(
            id: row['id'] as String,
            name: row['name'] as String,
            defaultUnit:
                (row['default_unit'] as String?)?.trim().isNotEmpty == true
                ? (row['default_unit'] as String).trim()
                : 'kg',
          ),
        )
        .toList();
  }

  @override
  Future<Map<int, DailyFeedSession>> dailyFeedSessions(
    String pondId,
    DateTime date,
  ) async {
    final rows = await db
        .from('pond_feed_entries')
        .select('session_number,session_label,quantity_kg,created_at')
        .eq('pond_id', pondId)
        .eq(
          'crop_id',
          await QuickInputRepository(
            demo: false,
            client: db,
          ).currentFeedCropId(pondId),
        )
        .eq('feed_date', date.toIso8601String().substring(0, 10))
        .order('session_number');
    return {
      for (final row in rows as List)
        (row['session_number'] as num).toInt(): DailyFeedSession(
          quantityKg: (row['quantity_kg'] as num).toDouble(),
          label: row['session_label'] as String?,
          createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
        ),
    };
  }

  @override
  Future<PondInsightsData> pondInsights(String pondId) async {
    Future<dynamic> financials() async {
      try {
        return await db.rpc(
          'get_pond_insight_financials',
          params: {'p_pond': pondId},
        );
      } on PostgrestException catch (error) {
        // Assigned staff can use operational insights without a financial grant.
        // The operational RPC must still succeed for this pond.
        if (error.code == '42501') return const <Map<String, dynamic>>[];
        if (error.code == 'PGRST202' || error.code == '42883') {
          // Older servers can still supply totals. Their combined expense
          // amount cannot honestly be labelled as the new non-PL subtotal.
          try {
            final legacy = await db.rpc(
              'get_pond_cycle_financials',
              params: {'p_pond': pondId},
            );
            return [
              for (final row in legacy as List)
                {...row as Map, 'other_expenses': null},
            ];
          } on PostgrestException catch (legacyError) {
            if (legacyError.code == '42501') {
              return const <Map<String, dynamic>>[];
            }
            rethrow;
          }
        }
        rethrow;
      }
    }

    final metrics = await db.rpc(
      'get_pond_operational_metrics',
      params: {'p_pond': pondId},
    );
    final results = [metrics, await financials()];
    Map<String, dynamic> firstRow(dynamic value) {
      if (value is List && value.isNotEmpty) {
        return Map<String, dynamic>.from(value.first as Map);
      }
      if (value is Map) return Map<String, dynamic>.from(value);
      return const <String, dynamic>{};
    }

    double? number(Map<String, dynamic> row, String key) =>
        (row[key] as num?)?.toDouble();
    final operational = firstRow(results[0]);
    final financial = firstRow(results[1]);
    final payload = operational['calculation_payload_json'] is Map
        ? Map<String, dynamic>.from(
            operational['calculation_payload_json'] as Map,
          )
        : const <String, dynamic>{};
    return PondInsightsData(
      calculatedAt: DateTime.tryParse(
        operational['calculated_at'] as String? ?? '',
      ),
      averageDailyFeedKg: number(operational, 'average_daily_feed_kg'),
      estimatedBiomassKg: number(operational, 'estimated_biomass_kg'),
      estimatedPopulation: (operational['estimated_population'] as num?)
          ?.toInt(),
      averageBodyWeightG: (payload['average_body_weight_g'] as num?)
          ?.toDouble(),
      feedPercent: (payload['feed_percent'] as num?)?.toDouble(),
      feedWindowDays: (operational['feed_window_days'] as num?)?.toInt(),
      estimatedSurvivalPercent: number(
        operational,
        'estimated_survival_percent',
      ),
      dailyGrowthG: number(operational, 'daily_growth_g'),
      weeklyGrowthG: number(operational, 'weekly_growth_g'),
      fcr: number(operational, 'fcr'),
      feedCost: number(financial, 'feed_cost'),
      applicationCost: number(financial, 'application_cost'),
      otherExpenses: number(financial, 'other_expenses'),
      totalExpenditure: number(financial, 'total_expenditure'),
      estimatedStockValue: number(financial, 'estimated_stock_value'),
      plCost: number(financial, 'pl_cost'),
      transportationCost: number(financial, 'transportation_cost'),
      valuationCount: number(financial, 'valuation_count'),
      valuationPricePerKg: number(financial, 'valuation_price_per_kg'),
      ruleVersion: (operational['rule_version'] as num?)?.toInt(),
      totalFeedKg: number(payload, 'total_feed_kg'),
      totalFeedComplete: payload['total_feed_complete'] != false,
      totalStockedPl: (payload['total_stocked_pl'] as num?)?.toInt(),
      availablePl: (payload['available_pl'] as num?)?.toInt(),
      shiftedPl: (payload['shifted_pl'] as num?)?.toInt(),
      estimateMethod: payload['method'] as String?,
      countSampleDate: DateTime.tryParse(
        payload['count_sample_date'] as String? ?? '',
      ),
      estimateBasisDate: DateTime.tryParse(
        payload['basis_date'] as String? ?? '',
      ),
      feedDate: DateTime.tryParse(payload['feed_date'] as String? ?? ''),
      fcrBasisDate: DateTime.tryParse(
        payload['fcr_basis_date'] as String? ?? '',
      ),
      fcrFrozen: payload['fcr_frozen'] == true,
    );
  }

  @override
  Future<void> saveApplication({
    required String pondId,
    required String? catalogItemId,
    required String displayName,
    required double? quantity,
    required String unit,
    required double? amount,
    DateTime? treatmentDate,
    String? productType,
  }) async {
    if (displayName.trim().isEmpty ||
        (quantity != null &&
            (!quantity.isFinite ||
                quantity < 0.001 ||
                quantity > 999999999.999 ||
                (quantity * 1000 - (quantity * 1000).round()).abs() >
                    0.00001)) ||
        (productType != null &&
            !((productType == 'POWDER' && unit == 'kg') ||
                (productType == 'LIQUID' && unit == 'L')))) {
      throw const FormatException('Check the treatment details.');
    }
    await db.from('pond_application_entries').insert({
      'pond_id': pondId,
      'catalog_item_id': catalogItemId,
      'application_date': pondApplicationRecordedAtUtc(),
      'display_name_snapshot': displayName.trim(),
      'quantity': quantity,
      'unit': unit,
      'amount': amount,
      'treatment_date': ?(treatmentDate == null
          ? null
          : seedDate(treatmentDate)),
      'product_type': ?productType,
      'entered_by': db.auth.currentUser!.id,
    });
  }

  @override
  Future<void> respondDeal({
    required String dealId,
    required bool accept,
  }) async {
    await db.rpc(
      'respond_to_buyer_deal',
      params: {'p_deal_id': dealId, 'p_accept': accept},
    );
  }

  @override
  Future<void> publishBuyerPrices({
    required Species species,
    required Map<int, double?> prices,
  }) async {
    SpeciesPolicy.requireEnabled(species);
    final me = await db
        .from('buyer_profiles')
        .select('id')
        .eq('user_id', db.auth.currentUser!.id)
        .single();
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final rows = prices.entries
        .map(
          (e) => {
            'buyer_id': me['id'],
            'species': species == Species.tiger ? 'TIGER' : 'VANNAMEI',
            'count_value': e.key,
            'price_per_kg': e.value,
            'price_date': day,
            'is_available': e.value != null,
            'status': 'PUBLISHED',
            'published_at': DateTime.now().toIso8601String(),
          },
        )
        .toList();
    await db
        .from('buyer_prices')
        .upsert(rows, onConflict: 'buyer_id,species,count_value,price_date');
  }

  @override
  Future<void> submitHarvest({
    required String harvestId,
    required double count,
    required double weightKg,
    required double pricePerKg,
    String? notes,
  }) async {
    await db.rpc(
      'submit_harvest',
      params: {
        'p_harvest_id': harvestId,
        'p_count': count,
        'p_weight_kg': weightKg,
        'p_price_per_kg': pricePerKg,
        'p_notes': notes,
      },
    );
  }

  @override
  Future<void> acceptHarvest({required String harvestId}) async {
    await db.rpc(
      'accept_harvest_finalization',
      params: {'p_harvest_id': harvestId},
    );
  }

  @override
  Future<void> confirmSeedAgreement({required String agreementId}) async {
    await db.rpc(
      'confirm_seed_agreement',
      params: {'p_agreement_id': agreementId},
    );
  }

  @override
  Future<void> setHatcheryAvailability({
    required Species species,
    required bool available,
  }) async {
    SpeciesPolicy.requireEnabled(species);
    final me = await db
        .from('hatchery_profiles')
        .select('id')
        .eq('user_id', db.auth.currentUser!.id)
        .single();
    await db.from('hatchery_species_availability').upsert({
      'hatchery_id': me['id'],
      'species': species == Species.tiger ? 'TIGER' : 'VANNAMEI',
      'is_available': available,
      'updated_at': DateTime.now().toIso8601String(),
    }, onConflict: 'hatchery_id,species');
  }

  @override
  Future<void> withdrawDeal({required String dealId}) async {
    await db.rpc('withdraw_buyer_deal', params: {'p_deal_id': dealId});
  }

  @override
  Future<void> startHarvest({required String dealId}) async {
    await db.rpc(
      'start_harvest',
      params: {
        'p_deal_id': dealId,
        'p_harvest_date': DateTime.now().toIso8601String().substring(0, 10),
      },
    );
  }

  @override
  Future<void> allocateSeed({
    required String agreementId,
    required String pondId,
    required int quantity,
  }) async {
    await db.rpc(
      'allocate_seed_to_pond',
      params: {
        'p_agreement_id': agreementId,
        'p_pond_id': pondId,
        'p_quantity': quantity,
      },
    );
  }

  @override
  Future<void> createPond({
    required String name,
    required Species species,
    required DateTime stockingDate,
    required int purchasedPl,
    required int bonusPl,
    required PondBoundary boundary,
    double survivalPercent = 90,
    String? farmId,
    bool prepareOnly = false,
    double? totalPlPriceRupees,
    double? transportationOtherExpensesRupees,
  }) async {
    SpeciesPolicy.requireEnabled(species);
    final selected = farm == null ? null : await farm;
    if (farm != null &&
        (selected == null ||
            !selected.isOwner ||
            (farmId != null && farmId != selected.id))) {
      throw const FormatException(
        'Choose an owned farm in Farm Settings before adding a pond.',
      );
    }
    final selectedFarmId = farmId ?? selected?.id;
    if (selectedFarmId == null) {
      throw const FormatException('Choose a farm first.');
    }
    final farmPonds = await db
        .from('ponds')
        .select('name,status')
        .eq('farm_id', selectedFarmId);
    if (farmPonds.any(
      (pond) =>
          (pond['name'] as String).trim().toLowerCase() ==
          name.trim().toLowerCase(),
    )) {
      throw const FormatException(
        'A pond with this name already exists in this farm. Open the existing pond, or choose a different name.',
      );
    }
    try {
      await db.rpc(
        'create_pond_with_initial_costs',
        params: {
          'p_total_pl_price': totalPlPriceRupees,
          'p_transportation_other_expenses': transportationOtherExpensesRupees,
          'p_pond': {
            'farm_id': selectedFarmId,
            'name': name.trim(),
            'species': species == Species.tiger ? 'TIGER' : 'VANNAMEI',
            'stocking_date': prepareOnly
                ? null
                : stockingDate.toIso8601String().substring(0, 10),
            'purchased_pl': prepareOnly ? 0 : purchasedPl,
            'bonus_pl': prepareOnly ? 0 : bonusPl,
            'initial_survival_percent': survivalPercent,
            // The database trigger validates this ring and computes all area fields.
            'boundary_geojson': boundary.toGeoJson(),
          },
        },
      );
    } on PostgrestException catch (error) {
      if (error.code == '23505' &&
          (error.message.contains('ponds_farm_id_name_key') ||
              error.message.contains('ponds_active_farm_name') ||
              error.message.contains('ponds_persistent_farm_name_key') ||
              error.message.startsWith(
                'A pond with this name already exists in this farm',
              ))) {
        throw const FormatException(
          'A pond with this name already exists in this farm. Open the existing pond, or choose a different name.',
        );
      }
      if (error.code == 'PGRST202') {
        throw const FormatException(
          'Pond creation is unavailable because the app and database are out of sync. Please contact support; your pond was not created.',
        );
      }
      rethrow;
    }
  }

  @override
  Future<String> createFarmInvitation({
    required String mobile,
    required String role,
    String permissionLevel = 'WRITE',
    List<String> pondIds = const [],
    bool canViewFinancials = false,
    bool canViewMarket = false,
  }) async {
    final selected = farm == null ? null : await farm;
    if (selected == null || !selected.isOwner) {
      throw const FormatException(
        'Only this farm’s owner can invite team members.',
      );
    }
    final result = await db.rpc(
      'create_farm_invitation',
      params: {
        'p_farm_id': selected.id,
        'p_mobile': mobile,
        'p_role': role,
        'p_pond_ids': pondIds,
        'p_permission_level': permissionLevel,
        'p_can_view_financials': canViewFinancials,
        'p_can_view_market': canViewMarket,
      },
    );
    return (result as Map<String, dynamic>)['invite_code'] as String;
  }

  @override
  Future<void> claimFarmInvitation({required String code}) async {
    final member = await db.rpc(
      'claim_farm_invitation',
      params: {'p_invite_code': code},
    );
    if (member is Map && member['farm_id'] is String) {
      await FarmWorkspaceRepository(
        demo: false,
        client: db,
        accountId: db.auth.currentUser?.id,
      ).saveSelection(member['farm_id'] as String);
    }
  }
}

class DemoAppRepository implements AppRepository {
  DemoAppRepository({this.farm});
  final Future<FarmChoice?>? farm;
  static const _pondsKey = 'aqualedger.demo.ponds.v1';
  static const _feedKey = 'aqualedger.demo.feed.v1';
  static const _countKey = 'aqualedger.demo.counts.v1';
  static const _applicationKey = 'aqualedger.demo.applications.v1';
  static const _farmKey = 'aqualedger.demo.farm.v1';
  static const _farmerNameKey = 'aqualedger.demo.farmer-name.v1';

  String _day(DateTime date) => date.toIso8601String().substring(0, 10);

  List<Map<String, dynamic>> _decodeRows(List<String>? rows) =>
      (rows ?? const [])
          .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
          .where((row) => row['deleted'] != true)
          .toList();

  @override
  Future<FarmerIdentity> farmerIdentity() async {
    final prefs = await SharedPreferences.getInstance();
    final selected = farm == null ? null : await farm;
    return FarmerIdentity(
      name: prefs.getString(_farmerNameKey)?.trim().isNotEmpty == true
          ? prefs.getString(_farmerNameKey)!.trim()
          : 'Farmer',
      farmName:
          selected?.name ??
          (prefs.getString(_farmKey)?.trim().isNotEmpty == true
              ? prefs.getString(_farmKey)!.trim()
              : 'Your farm'),
    );
  }

  @override
  Future<void> updateProfileName(String name) async {
    final normalized = name.trim();
    if (normalized.isEmpty) {
      throw const FormatException('Enter your name.');
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_farmerNameKey, normalized);
  }

  @override
  Future<PondHistory> pondHistory(String pondId) async {
    final prefs = await SharedPreferences.getInstance();
    final pond = _decodeRows(
      prefs.getStringList(_pondsKey),
    ).where((row) => row['id'] == pondId).firstOrNull;
    final stockingDate = DateTime.tryParse(
      pond?['stocking_date'] as String? ?? '',
    );
    final cultureOriginDate = DateTime.tryParse(
      pond?['culture_origin_date'] as String? ?? '',
    );
    final species = pond?['species'] == 'TIGER'
        ? Species.tiger
        : Species.vannamei;
    List<Map<String, dynamic>> quickRows(String table) =>
        _decodeRows(prefs.getStringList('aqualedger.demo.$table.v1'))
            .where((row) => row['pond_id'] == pondId && row['deleted'] != true)
            .toList();
    final feedRows = _decodeRows(
      prefs.getStringList(_feedKey),
    ).where((row) => row['pond_id'] == pondId).toList();
    final feeds = feedRows
        .map(
          (row) => PondFeedHistoryEntry(
            date: DateTime.parse(row['feed_date'] as String),
            session: (row['session_number'] as num).toInt(),
            label: row['session_label'] as String?,
            quantityKg: (row['quantity_kg'] as num).toDouble(),
            unitPriceRupees: row['inventory_product_id'] == null
                ? null
                : (row['unit_price_snapshot'] as num?)?.toDouble(),
            costRupees: row['inventory_product_id'] == null
                ? null
                : (row['cost_snapshot'] as num?)?.toDouble(),
          ),
        )
        .toList();
    final applications = _decodeRows(prefs.getStringList(_applicationKey))
        .where(
          (row) =>
              row['pond_id'] == pondId &&
              (row['preparation_id'] == null ||
                  (row['crop_id'] != null &&
                      row['crop_id'] == pond?['current_crop_id'])),
        )
        .map(
          (row) => PondApplicationHistoryEntry(
            id: row['id'] as String?,
            date: row['treatment_date'] == null
                ? DateTime.parse(row['application_date'] as String).toLocal()
                : DateTime.parse(row['treatment_date'] as String),
            name: row['inventory_product_id'] == null
                ? row['display_name'] as String
                : formatStoreProductName(row['display_name'] as String),
            quantity: (row['quantity'] as num?)?.toDouble(),
            unit: row['unit'] as String,
            amount: row['inventory_product_id'] == null
                ? null
                : (row['amount'] as num?)?.toDouble(),
            productType: row['product_type'] as String?,
            category: row.containsKey('category_snapshot')
                ? row['category_snapshot'] as String?
                : row['category'] as String?,
            notes: row['notes'] as String?,
          ),
        )
        .toList();
    final counts = _decodeRows(prefs.getStringList(_countKey))
        .where((row) => row['pond_id'] == pondId)
        .map((row) {
          final date = DateTime.parse(row['sample_date'] as String);
          final count = (row['count_value'] as num).toDouble();
          return PondCountHistoryEntry(
            date: date,
            count: count,
            sampleWeight: (row['sample_weight'] as num?)?.toDouble(),
            sampleQuantity: (row['sample_quantity'] as num?)?.toDouble(),
            notes: row['notes'] as String?,
          );
        })
        .toList();
    final feedDays =
        _decodeRows(
          prefs.getStringList('aqualedger.demo.feed_details.v1'),
        ).where((row) => row['pond_id'] == pondId).map((row) {
          return PondFeedDayHistoryEntry(
            date: DateTime.parse(row['feed_date'] as String),
            feedingTime: row['feeding_time'] as String?,
            fasting: row['fasting'] == true,
            notes: row['notes'] as String? ?? '',
          );
        }).toList();
    final demoPondNames = {
      for (final row in _decodeRows(prefs.getStringList(_pondsKey)))
        row['id'] as String: row['name'] as String,
    };
    final transferRows = demoStoreTransfers(prefs).where((row) {
      final shiftDate = DateTime.tryParse(row['shift_date'] as String? ?? '');
      return shiftDate != null &&
          (stockingDate == null || !shiftDate.isBefore(stockingDate)) &&
          (row['source_pond_id'] == pondId ||
              row['destination_pond_id'] == pondId);
    }).toList();
    final feedTransfers = transferRows.map((row) {
      final incoming = row['destination_pond_id'] == pondId;
      final otherId = incoming
          ? row['source_pond_id'] as String
          : row['destination_pond_id'] as String;
      return PondFeedTransferHistoryEntry(
        date: DateTime.parse(row['shift_date'] as String),
        otherPondName: demoPondNames[otherId] ?? 'Another pond',
        incoming: incoming,
        feedKg: (row['inherited_feed_kg'] as num?)?.toDouble() ?? 0,
        shiftedPl: (row['pl_shifted'] as num?)?.toInt(),
        sourceRemainingPlBefore: (row['source_remaining_pl_before'] as num?)
            ?.toInt(),
      );
    }).toList();
    double demoTransferDelta(String field) =>
        transferRows.fold<double>(0, (sum, row) {
          final amount = (row[field] as num?)?.toDouble() ?? 0;
          return sum +
              (row['destination_pond_id'] == pondId ? amount : 0) -
              (row['source_pond_id'] == pondId ? amount : 0);
        });
    final trays = quickRows('pond_tray_checks')
        .where((row) => row['deleted'] != true)
        .map((row) => PondTrayHistoryEntry.fromJson(row))
        .toList();
    const waterNumbers = [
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
    ];
    final waterReports = quickRows('pond_water_reports')
        .map(
          (row) => PondWaterHistoryEntry(
            date: DateTime.parse(row['report_date'] as String),
            measurements: {
              for (final key in waterNumbers)
                if (row[key] is num) key: (row[key] as num).toDouble(),
            },
            notes: row['notes'] as String? ?? '',
            daysOfCulture: (row['days_of_culture'] as num?)?.toInt(),
            shrimpDistress: row['shrimp_distress'] as bool?,
            ammoniaBasis: row['ammonia_basis'] as String?,
            nitriteBasis: row['nitrite_basis'] as String?,
          ),
        )
        .toList();
    final vibrioReports = quickRows('pond_vibrio_reports')
        .map(
          (row) => PondVibrioHistoryEntry(
            date: DateTime.parse(row['report_date'] as String),
            yellowColonies: (row['yellow_colonies'] as num).toDouble(),
            greenColonies: (row['green_colonies'] as num).toDouble(),
            totalVibrioCount:
                ((row['yellow_colonies'] as num) +
                        (row['green_colonies'] as num))
                    .toDouble(),
            totalBacteriaCount: (row['total_bacteria_count'] as num?)
                ?.toDouble(),
            notes: row['notes'] as String? ?? '',
          ),
        )
        .toList();
    final harvestRecords = quickRows('pond_harvest_records')
        .map(
          (row) => PondHarvestHistoryEntry(
            id: row['id'] as String?,
            revision: row['updated_at'] as String?,
            cropId: row['crop_id'] as String?,
            date: DateTime.parse(row['harvest_date'] as String),
            createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
            isPartial: row['is_partial'] == true,
            weightKg: (row['weight_kg'] as num).toDouble(),
            countPerKg: (row['count_per_kg'] as num).toDouble(),
            pricePerKg: (row['price_per_kg'] as num?)?.toDouble(),
            totalPriceRupees: (row['total_price'] as num?)?.toDouble(),
            buyerName: row['buyer_name'] as String?,
            notes: row['notes'] as String? ?? '',
          ),
        )
        .toList();
    final savedCycles = _decodeRows(
      prefs.getStringList('aqualedger.demo.pond_crop_cycles.v1'),
    ).where((row) => row['pond_id'] == pondId).toList();
    final cropCycles = savedCycles.isNotEmpty
        ? savedCycles
              .map(
                (row) => PondCropHistoryEntry(
                  stockingDate: DateTime.parse(row['stocking_date'] as String),
                  cultureOriginDate: DateTime.tryParse(
                    row['culture_origin_date'] as String? ?? '',
                  ),
                  closedAt: DateTime.tryParse(
                    row['closed_at'] as String? ?? '',
                  )?.toLocal(),
                  batchMonth: DateTime.tryParse(
                    row['batch_month'] as String? ?? '',
                  ),
                  stockings: [
                    PondStockingHistoryEntry(
                      stockingDate: DateTime.parse(
                        row['stocking_date'] as String,
                      ),
                      supplierName:
                          row['hatchery_name'] as String? ??
                          'Previously recorded source',
                      sourceKind: 'DEMO',
                      purchasedPl: (row['total_seed'] as num?)?.toInt() ?? 0,
                      bonusPl: 0,
                    ),
                  ],
                ),
              )
              .toList()
        : stockingDate == null
        ? <PondCropHistoryEntry>[]
        : [
            PondCropHistoryEntry(
              stockingDate: stockingDate,
              cultureOriginDate: cultureOriginDate,
              closedAt: DateTime.tryParse(pond?['closed_at'] as String? ?? ''),
              stockings: [
                PondStockingHistoryEntry(
                  stockingDate: stockingDate,
                  supplierName:
                      pond?['hatchery_name'] as String? ??
                      'Previously recorded source',
                  sourceKind: 'DEMO',
                  purchasedPl: (pond?['purchased_pl'] as num?)?.toInt() ?? 0,
                  bonusPl: (pond?['bonus_pl'] as num?)?.toInt() ?? 0,
                ),
              ],
            ),
          ];
    final setupDate = stockingDate ?? DateTime.now();
    final plPrice = (pond?['total_pl_price_rupees'] as num?)?.toDouble() ?? 0;
    final transportation =
        (pond?['transportation_other_expenses_rupees'] as num?)?.toDouble() ??
        0;
    final dailyExpenseRows = quickRows(
      'daily_other_expenses',
    ).where((row) => row['deleted'] != true).toList();
    final dailyExpenseTotal = dailyExpenseRows
        .where(
          (row) =>
              (row['crop_id'] != null &&
                  row['crop_id'] == pond?['current_crop_id']) ||
              (row['preparation_id'] == null &&
                  (stockingDate == null ||
                      !DateTime.parse(
                        row['expense_date'] as String,
                      ).isBefore(stockingDate))),
        )
        .fold<double>(0, (sum, row) => sum + (row['amount'] as num).toDouble());
    final expenses = <PondExpenseHistoryEntry>[
      for (final row in dailyExpenseRows)
        PondExpenseHistoryEntry(
          date: DateTime.parse(row['expense_date'] as String),
          category: 'Other expenses',
          dailyInputType: row['daily_input_type'] as String,
          description: row['description'] as String?,
          amountRupees: (row['amount'] as num).toDouble(),
        ),
      if (pond?['total_pl_price_rupees'] != null)
        PondExpenseHistoryEntry(
          date: setupDate,
          category: 'PL purchase',
          description: 'Total PL price entered during pond creation',
          amountRupees: plPrice,
        ),
      if (pond?['transportation_other_expenses_rupees'] != null)
        PondExpenseHistoryEntry(
          date: setupDate,
          category: 'Transportation and other expenses',
          description: 'Entered during pond creation',
          amountRupees: transportation,
        ),
    ];
    final currentCropCounts =
        _decodeRows(prefs.getStringList(_countKey))
            .where((row) => recordBelongsToCrop(row, pond ?? {}, 'sample_date'))
            .map(
              (row) => PondCountHistoryEntry(
                date: DateTime.parse(row['sample_date'] as String),
                count: (row['count_value'] as num).toDouble(),
              ),
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final latestCount = currentCropCounts.isEmpty
        ? null
        : currentCropCounts.last.count;
    final feedPercent = latestCount == null
        ? null
        : ShrimpFeedRules.percentFor(
            species: species,
            averageBodyWeightG: 1000 / latestCount,
          );
    final financials = pond == null
        ? null
        : PondFinancialHistory(
            costsComplete:
                !demoOpeningFeedUnpriced(
                  pond,
                  feedRows.where(
                    (row) =>
                        stockingDate == null ||
                        !(DateTime.parse(
                          row['feed_date'] as String,
                        ).isBefore(stockingDate)),
                  ),
                ) &&
                !transferRows.any(
                  (row) => row['store_costs_complete'] != true,
                ) &&
                !feeds.any(
                  (entry) =>
                      (stockingDate == null ||
                          !entry.date.isBefore(stockingDate)) &&
                      entry.quantityKg > 0 &&
                      entry.costRupees == null,
                ) &&
                !applications.any(
                  (entry) =>
                      (stockingDate == null ||
                          !entry.date.isBefore(stockingDate)) &&
                      entry.amount == null,
                ),
            seedAndTransportRupees:
                plPrice +
                transportation +
                demoTransferDelta('pl_cost_rupees') +
                demoTransferDelta('transport_cost_rupees'),
            otherManualExpensesRupees:
                dailyExpenseTotal + demoTransferDelta('other_cost_rupees'),
            totalFeedKg: cropFeedTotal(
              through: DateTime.now(),
              openingKg: (pond['previous_feed_kg'] as num?)?.toDouble(),
              openingThrough: DateTime.tryParse(
                pond['previous_feed_through'] as String? ?? '',
              ),
              daily: feedRows
                  .where((row) => recordBelongsToCrop(row, pond, 'feed_date'))
                  .map(
                    (row) => (
                      date: DateTime.parse(row['feed_date'] as String),
                      kg: (row['quantity_kg'] as num).toDouble(),
                    ),
                  ),
              movements: feedTransfers
                  .where(
                    (entry) =>
                        entry.cropId == null ||
                        entry.cropId == demoCropId(pond),
                  )
                  .map(
                    (entry) => (
                      date: entry.date,
                      kg: entry.feedKg * (entry.incoming ? 1 : -1),
                    ),
                  ),
            ),
            totalFeedCostRupees:
                feedRows
                    .where(
                      (row) =>
                          row['inventory_product_id'] != null &&
                          recordBelongsToCrop(row, pond, 'feed_date'),
                    )
                    .fold<double>(
                      0,
                      (sum, row) =>
                          sum + (row['cost_snapshot'] as num? ?? 0).toDouble(),
                    ) +
                demoTransferDelta('feed_cost_rupees'),
            applicationExpensesRupees:
                applications.fold<double>(
                  0,
                  (sum, entry) => sum + (entry.amount ?? 0),
                ) +
                demoTransferDelta('application_cost_rupees'),
            realizedHarvestRevenueRupees: harvestRecords.fold<double>(
              0,
              (sum, entry) => sum + (entry.totalPriceRupees ?? 0),
            ),
            expenses: expenses,
            countPrices: const {},
            approvedFeedPercent: feedPercent,
            feedCostTransferRupees: demoTransferDelta('feed_cost_rupees'),
            applicationCostTransferRupees: demoTransferDelta(
              'application_cost_rupees',
            ),
            seedAndTransportTransferRupees:
                demoTransferDelta('pl_cost_rupees') +
                demoTransferDelta('transport_cost_rupees'),
            otherExpenseTransferRupees: demoTransferDelta('other_cost_rupees'),
          );
    return PondHistory(
      feedEntries: feeds,
      applications: applications,
      counts: counts,
      feedDays: feedDays,
      feedTransfers: feedTransfers,
      trayChecks: trays,
      waterReports: waterReports,
      vibrioReports: vibrioReports,
      cropCycles: cropCycles,
      harvestRecords: harvestRecords,
      currentCropStartDate: stockingDate,
      currentCultureOriginDate: cultureOriginDate,
      financials: financials,
    );
  }

  List<Map<String, dynamic>> _demoOutboundTransfers(
    Map<String, dynamic>? pond,
    List<Map<String, dynamic>> transfers, {
    DateTime? asOf,
  }) {
    if (pond == null || pond['stocking_date'] == null) return const [];
    final through = _day(asOf ?? DateTime.now());
    final start = pond['stocking_date'] as String;
    final origin = pond['culture_origin_date'] ?? start;
    final cropId = pond['current_crop_id'];
    return transfers.where((transfer) {
      final date = transfer['shift_date'] as String?;
      final sourceCrop = transfer['source_crop_id'];
      return transfer['source_pond_id'] == pond['id'] &&
          date != null &&
          date.compareTo(start) >= 0 &&
          date.compareTo(through) <= 0 &&
          (cropId == null ||
              sourceCrop == null ||
              sourceCrop == cropId ||
              sourceCrop == pond['id']) &&
          (transfer['crop_started_on'] == null ||
              transfer['crop_started_on'] == origin);
    }).toList();
  }

  int _demoShiftedPl(
    Map<String, dynamic>? pond,
    List<Map<String, dynamic>> transfers, {
    DateTime? asOf,
  }) => _demoOutboundTransfers(
    pond,
    transfers,
    asOf: asOf,
  ).fold<int>(0, (sum, row) => sum + (row['pl_shifted'] as num).toInt());

  DateTime? _demoFeedValidFrom(
    Map<String, dynamic>? pond,
    List<Map<String, dynamic>> transfers,
  ) {
    final start = DateTime.tryParse(pond?['stocking_date'] as String? ?? '');
    if (start == null) return null;
    var date = start;
    for (final transfer in _demoOutboundTransfers(pond, transfers)) {
      final nextDay = DateTime.parse(
        transfer['shift_date'] as String,
      ).add(const Duration(days: 1));
      if (nextDay.isAfter(date)) date = nextDay;
    }
    return date;
  }

  double? _demoWeight({
    required int doc,
    required Species species,
    required double? latestCount,
    required int availablePl,
    required double? areaSquareMeters,
  }) {
    if (doc < 0) return null;
    final modeled =
        doc <= 30 ||
        (doc < PondCountProtocol.requiredFromDoc && latestCount == null);
    if (!modeled) {
      return latestCount == null
          ? null
          : PondCalculations.averageBodyWeightFromCount(latestCount);
    }
    if (species != Species.vannamei ||
        availablePl <= 0 ||
        areaSquareMeters == null ||
        areaSquareMeters <= 0) {
      return null;
    }
    return PondInsightsProtocol.weightByDensity(
      density:
          availablePl *
          PondInsightsProtocol.earlySurvivalFraction /
          areaSquareMeters,
      doc: doc,
    );
  }

  _DemoBiomassEstimate? _demoEstimate({
    required int doc,
    required Species species,
    required double? latestCount,
    required List<Map<String, dynamic>> feedRows,
    List<Map<String, dynamic>> feedDays = const [],
    required int availablePl,
    required double? areaSquareMeters,
    DateTime? countDate,
    DateTime? feedValidFrom,
  }) {
    final weight = _demoWeight(
      doc: doc,
      species: species,
      latestCount: latestCount,
      availablePl: availablePl,
      areaSquareMeters: areaSquareMeters,
    );
    if (weight == null || availablePl <= 0) return null;
    final rate = species == Species.vannamei
        ? PondInsightsProtocol.feedPercent(weight)
        : ShrimpFeedRules.percentFor(
            species: species,
            averageBodyWeightG: weight,
          );
    final today = DateUtils.dateOnly(DateTime.now());
    if (doc <= BlindFeedCalculator.lastInsightsDoc) {
      final population =
          availablePl * PondInsightsProtocol.earlySurvivalFraction;
      return _DemoBiomassEstimate(
        averageDailyFeedKg: 0,
        biomassKg: population * weight / 1000,
        population: population.round(),
        averageBodyWeightG: weight,
        feedPercent: rate ?? 0,
        feedWindowDays: 0,
        basisDate: today,
      );
    }
    final countBased = doc > 30 && latestCount != null;
    if (countBased && countDate == null) return null;
    final oldCount = countBased && daysOfCulture(today, countDate!) > 5;
    // Reconstruct at the sample date or first eligible day after a transfer.
    var asOf = oldCount ? DateUtils.dateOnly(countDate) : today;
    if (oldCount && feedValidFrom != null) {
      final firstEligibleBasis = feedValidFrom.add(const Duration(days: 1));
      if (asOf.isBefore(firstEligibleBasis)) asOf = firstEligibleBasis;
      if (asOf.isAfter(today)) return null;
    }
    // Historical reconstruction retains its previous-day basis. Current
    // estimates prefer today's entries, including an explicit fasting day.
    var feedDate = oldCount ? asOf.subtract(const Duration(days: 1)) : today;
    bool fastingOn(DateTime day) =>
        !oldCount &&
        feedDays.any(
          (row) => row['feed_date'] == _day(day) && row['fasting'] == true,
        );
    if (!oldCount &&
        !feedRows.any((row) => row['feed_date'] == _day(feedDate)) &&
        !fastingOn(feedDate)) {
      feedDate = today.subtract(const Duration(days: 1));
    }
    if (feedValidFrom != null && feedDate.isBefore(feedValidFrom)) return null;
    final dailyRows = feedRows.where(
      (row) => row['feed_date'] == _day(feedDate),
    );
    if ((dailyRows.isEmpty && !fastingOn(feedDate)) ||
        rate == null ||
        rate <= 0) {
      return null;
    }
    final feed = dailyRows.fold<double>(
      0,
      (total, row) => total + (row['quantity_kg'] as num).toDouble(),
    );
    if (feed < 0 || !feed.isFinite) return null;
    final biomass = feed / (rate / 100);
    return _DemoBiomassEstimate(
      averageDailyFeedKg: feed,
      biomassKg: biomass,
      population: (biomass * 1000 / weight).round(),
      averageBodyWeightG: weight,
      feedPercent: rate,
      feedWindowDays: 1,
      basisDate: asOf,
      feedDate: feedDate,
    );
  }

  @override
  Future<List<PondSummary>> farmerPonds() async {
    final prefs = await SharedPreferences.getInstance();
    final selected = farm == null ? null : await farm;
    if (farm != null && selected == null) return [];
    final preparations = await PondPreparationRepository(
      demo: true,
    ).summaries();
    final feedRows = _decodeRows(prefs.getStringList(_feedKey));
    final countRows = _decodeRows(prefs.getStringList(_countKey));
    final feedDays = _decodeRows(
      prefs.getStringList('aqualedger.demo.feed_details.v1'),
    );
    final transfers = _decodeRows(
      prefs.getStringList('aqualedger.demo.nursery_transfers.v1'),
    );
    final today = DateUtils.dateOnly(DateTime.now());
    return (prefs.getStringList(_pondsKey) ?? [])
        .where(
          (raw) =>
              selected == null ||
              ((jsonDecode(raw) as Map)['farm_id'] ?? 'demo-farm') ==
                  selected.id,
        )
        .map((raw) {
          final row = jsonDecode(raw) as Map<String, dynamic>;
          final cultureStart =
              row['culture_origin_date'] ?? row['stocking_date'];
          final doc = cultureStart == null
              ? 0
              : DateUtils.dateOnly(DateTime.now())
                    .difference(
                      DateUtils.dateOnly(
                        DateTime.parse(cultureStart as String),
                      ),
                    )
                    .inDays;
          final pondFeedRows = feedRows
              .where(
                (feed) =>
                    recordBelongsToCrop(feed, row, 'feed_date') &&
                    row['stocking_date'] != null &&
                    (feed['feed_date'] as String).compareTo(
                          row['stocking_date'] as String,
                        ) >=
                        0,
              )
              .toList();
          final todayFeed = pondFeedRows
              .where((feed) => feed['feed_date'] == _day(today))
              .fold<double>(
                0,
                (sum, feed) => sum + (feed['quantity_kg'] as num).toDouble(),
              );
          final pondCounts =
              countRows
                  .where(
                    (sample) =>
                        recordBelongsToCrop(sample, row, 'sample_date') &&
                        row['stocking_date'] != null &&
                        (sample['sample_date'] as String).compareTo(
                              row['stocking_date'] as String,
                            ) >=
                            0,
                  )
                  .toList()
                ..sort(
                  (a, b) => (b['sample_date'] as String).compareTo(
                    a['sample_date'] as String,
                  ),
                );
          final latestCount = pondCounts.isEmpty
              ? null
              : (pondCounts.first['count_value'] as num).toDouble();
          final countDate = pondCounts.isEmpty
              ? null
              : DateTime.parse(pondCounts.first['sample_date'] as String);
          final countAge = countDate == null
              ? null
              : today.difference(DateUtils.dateOnly(countDate)).inDays;
          final species = row['species'] == 'TIGER'
              ? Species.tiger
              : Species.vannamei;
          final estimate = _demoEstimate(
            doc: doc,
            species: species,
            latestCount: latestCount,
            feedRows: pondFeedRows,
            feedDays: feedDays
                .where((day) => recordBelongsToCrop(day, row, 'feed_date'))
                .toList(),
            availablePl:
                ((row['purchased_pl'] as num? ?? 0).toInt() +
                        (row['bonus_pl'] as num? ?? 0).toInt() -
                        _demoShiftedPl(row, transfers))
                    .clamp(0, 1000000000),
            areaSquareMeters: (row['area_square_meters'] as num?)?.toDouble(),
            countDate: countDate,
            feedValidFrom: _demoFeedValidFrom(row, transfers),
          );
          return PondSummary(
            id: row['id'],
            preparationRecordCount:
                (preparations[row['id']]?['preparation_record_count'] as num?)
                    ?.toInt() ??
                0,
            preparationCostRupees:
                (preparations[row['id']]?['preparation_cost_rupees'] as num?)
                    ?.toDouble(),
            farmId: row['farm_id'] ?? 'demo-farm',
            purchasedPl: row['purchased_pl'] ?? 0,
            bonusPl: row['bonus_pl'] ?? 0,
            checkTrayCount: (row['check_tray_count'] as num?)?.toInt() ?? 0,
            cycleClosed: (row['status'] ?? 'ACTIVE') != 'ACTIVE',
            cultureStartDate: DateTime.tryParse(
              row['stocking_date'] as String? ?? '',
            ),
            closedAt: DateTime.tryParse(
              row['closed_at'] as String? ?? '',
            )?.toLocal(),
            name: row['name'],
            species: species,
            doc: doc,
            todayFeedKg: todayFeed,
            latestCount: latestCount,
            countAgeDays: countAge,
            estimatedBiomassKg: estimate?.biomassKg,
            status: PondCountProtocol.status(
              doc: doc,
              latestCount: latestCount,
              countAgeDays: countAge,
              stocked:
                  row['stocking_date'] != null &&
                  ((row['purchased_pl'] as num? ?? 0) +
                          (row['bonus_pl'] as num? ?? 0)) >
                      0,
            ),
            boundary: row['boundary_geojson'] == null
                ? null
                : PondBoundary.fromGeoJson(
                    Map<String, dynamic>.from(row['boundary_geojson']),
                  ),
            areaSquareMeters: (row['area_square_meters'] as num?)?.toDouble(),
            locationUpdatedAt: DateTime.tryParse(
              row['location_updated_at'] ?? '',
            ),
          );
        })
        .toList();
  }

  @override
  Future<List<ActivityEvent>> activity() async => const [
    ActivityEvent(
      title: 'Pond C count update required',
      detail:
          'Latest sample is 9 days old. Current biomass estimates are paused.',
      time: 'Today 8:30 AM',
      kind: 'warning',
    ),
    ActivityEvent(
      title: 'Feed added to Pond A',
      detail: 'Feed 3 · 32 kg · Ravi',
      time: 'Today 7:18 AM',
      kind: 'feed',
    ),
    ActivityEvent(
      title: 'Kumar Sea Foods updated prices',
      detail: 'Vannamei count 40 is now ₹410/kg.',
      time: 'Today 6:50 AM',
      kind: 'market',
    ),
  ];
  @override
  Future<List<BuyerSummary>> buyers() async => const [
    BuyerSummary(
      id: 'buyer-1',
      companyName: 'Kumar Sea Foods',
      location: 'Visakhapatnam',
      mobile: '+919876543210',
      rating: 4.6,
      species: [Species.vannamei],
      updatedLabel: 'Updated today 10:20 AM',
      prices: {40: 410, 50: 365, 60: 330},
    ),
    BuyerSummary(
      id: 'buyer-2',
      companyName: 'Ocean Star Exports',
      location: 'Kakinada',
      mobile: '+919812345670',
      rating: 4.8,
      species: [Species.vannamei],
      updatedLabel: 'Updated 48 min ago',
      prices: {40: 416, 50: 370, 60: 335},
    ),
  ];
  @override
  Future<List<HatcherySummary>> hatcheries() async {
    final rows = <HatcherySummary>[
      const HatcherySummary(
        id: 'hatchery-1',
        companyName: 'Andhra Aqua Hatcheries',
        location: 'Nellore',
        mobile: '+919900001234',
        rating: 4.7,
        availability: {Species.vannamei: true},
        updatedLabel: 'Updated today',
      ),
      const HatcherySummary(
        id: 'hatchery-2',
        companyName: 'Coastal Seed Centre',
        location: 'Kakinada',
        mobile: '',
        rating: 4.5,
        availability: {Species.vannamei: true},
        updatedLabel: 'Demo listing',
      ),
    ];
    final saved = (await SharedPreferences.getInstance()).getString(
      HatcheryJoinRepository.demoKey,
    );
    if (saved != null) {
      final application = Map<String, dynamic>.from(jsonDecode(saved) as Map);
      if (application['status'] == 'APPROVED') {
        rows.insert(
          0,
          HatcherySummary(
            id: application['id'],
            companyName: application['hatchery_name'],
            location: application['location'],
            mobile: application['mobile'],
            rating: 0,
            availability: {
              Species.vannamei: application['supports_vannamei'] == true,
            },
            updatedLabel: 'Just approved',
          ),
        );
      }
    }
    return rows;
  }

  @override
  Future<List<DealSummary>> farmerDeals() async => const [
    DealSummary(
      id: 'deal-1',
      pondName: 'Pond D',
      counterparty: 'Kumar Sea Foods',
      status: 'CONFIRMED',
      count: 40,
      price: 410,
    ),
  ];
  @override
  Future<List<DealSummary>> buyerDeals() async => const [
    DealSummary(
      id: 'deal-2',
      pondName: 'Pond B',
      counterparty: 'BlueWave Aqua Farm',
      status: 'REQUESTED',
      count: 50,
      price: 365,
    ),
    DealSummary(
      id: 'deal-1',
      pondName: 'Pond D',
      counterparty: 'Ravi · BlueWave Aqua',
      status: 'CONFIRMED',
      count: 40,
      price: 410,
    ),
  ];
  @override
  Future<List<SeedAgreementSummary>> seedAgreements() async =>
      (await SeedRepository(demo: true).purchases())
          .map(
            (p) => SeedAgreementSummary(
              id: p.id,
              counterparty: p.farmerName,
              species: p.species,
              purchasedSeed: p.purchased,
              bonusSeed: p.bonus,
              status: p.status,
            ),
          )
          .toList();
  @override
  Future<List<HarvestSummary>> harvests() async => const [
    HarvestSummary(
      id: 'harvest-1',
      pondName: 'Pond D',
      counterparty: 'BlueWave Aqua Farm',
      status: 'AWAITING_OTHER_PARTY',
      harvestDate: '2026-09-12',
    ),
  ];
  @override
  Future<void> saveFeed({
    required String pondId,
    required DateTime date,
    required int session,
    required String feedProductId,
    required double quantityKg,
    required String idempotencyKey,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final pond = _decodeRows(
      prefs.getStringList(_pondsKey),
    ).where((row) => row['id'] == pondId).firstOrNull;
    bool belongs(Map<String, dynamic> row, String dateKey) => pond == null
        ? row['pond_id'] == pondId
        : recordBelongsToCrop(row, pond, dateKey);
    final rows = _decodeRows(prefs.getStringList(_feedKey));
    final day = _day(date);
    final previous = rows
        .where(
          (row) =>
              belongs(row, 'feed_date') &&
              row['feed_date'] == day &&
              row['session_number'] == session,
        )
        .firstOrNull;
    if (rows.any(
      (r) =>
          belongs(r, 'feed_date') &&
          r['feed_date'] == day &&
          r['inventory_product_id'] != null,
    )) {
      throw const FormatException(
        'Edit feed from Store through Quick Input to keep stock and costs correct.',
      );
    }
    rows.remove(previous);
    rows.add({
      'pond_id': pondId,
      if (pond != null) 'crop_id': demoCropId(pond),
      'feed_date': day,
      'session_number': session,
      'feed_product_id': feedProductId,
      'session_label': previous?['session_label'],
      'quantity_kg': quantityKg,
      'idempotency_key': idempotencyKey,
      'created_at':
          previous?['created_at'] ?? DateTime.now().toUtc().toIso8601String(),
    });
    await prefs.setStringList(
      _feedKey,
      rows.map(jsonEncode).toList(growable: false),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  @override
  Future<void> deleteFeed({
    required String pondId,
    required DateTime date,
    required int session,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final pond = _decodeRows(
      prefs.getStringList(_pondsKey),
    ).where((row) => row['id'] == pondId).firstOrNull;
    bool belongs(Map<String, dynamic> row, String dateKey) => pond == null
        ? row['pond_id'] == pondId
        : recordBelongsToCrop(row, pond, dateKey);
    final rows = _decodeRows(prefs.getStringList(_feedKey));
    final row = rows
        .where(
          (item) =>
              belongs(item, 'feed_date') &&
              item['feed_date'] == _day(date) &&
              item['session_number'] == session,
        )
        .firstOrNull;
    if (row == null) return;
    if (row['inventory_product_id'] != null) {
      throw const FormatException(
        'Edit feed from Store through Quick Input to keep stock and costs correct.',
      );
    }
    rows.remove(row);
    await prefs.setStringList(
      _feedKey,
      rows.map(jsonEncode).toList(growable: false),
    );
  }

  @override
  Future<void> saveCount({
    required String pondId,
    required DateTime date,
    required double count,
    String? notes,
  }) async {
    PondCountProtocol.validateSampleCount(count);
    final prefs = await SharedPreferences.getInstance();
    final pond = _decodeRows(
      prefs.getStringList(_pondsKey),
    ).where((row) => row['id'] == pondId).firstOrNull;
    bool belongs(Map<String, dynamic> row, String dateKey) => pond == null
        ? row['pond_id'] == pondId
        : recordBelongsToCrop(row, pond, dateKey);
    final rows = _decodeRows(prefs.getStringList(_countKey));
    final day = _day(date);
    rows.removeWhere(
      (row) => belongs(row, 'sample_date') && row['sample_date'] == day,
    );
    rows.add({
      'pond_id': pondId,
      if (pond != null) 'crop_id': demoCropId(pond),
      'sample_date': day,
      'count_value': count,
      'notes': notes?.trim(),
    });
    await prefs.setStringList(
      _countKey,
      rows.map(jsonEncode).toList(growable: false),
    );
    // Saving a sample is an explicit recalculation request, even when the
    // farmer keeps the same count and date while correcting its feed records.
    await prefs.remove('aqualedger.demo.pond-insights.v4.$pondId');
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  @override
  Future<void> createDeal({
    required String pondId,
    required String buyerId,
    required double expectedCount,
    required double indicativePrice,
    required String paymentType,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }

  @override
  Future<List<FeedProductInfo>> feedProducts() async => const [
    FeedProductInfo(id: 'demo-grower', label: 'Demo AquaFeed · Grower'),
  ];
  @override
  Future<List<ApplicationCatalogInfo>> applicationCatalog() async => const [
    ApplicationCatalogInfo(
      id: 'demo-probiotic',
      name: 'Probiotic',
      defaultUnit: 'kg',
    ),
  ];
  @override
  Future<Map<int, DailyFeedSession>> dailyFeedSessions(
    String pondId,
    DateTime date,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final pond = _decodeRows(
      prefs.getStringList(_pondsKey),
    ).where((row) => row['id'] == pondId).firstOrNull;
    final rows = _decodeRows(
      (await SharedPreferences.getInstance()).getStringList(_feedKey),
    );
    return {
      for (final row in rows.where(
        (row) =>
            (pond == null
                ? row['pond_id'] == pondId
                : recordBelongsToCrop(row, pond, 'feed_date')) &&
            row['feed_date'] == _day(date),
      ))
        (row['session_number'] as num).toInt(): DailyFeedSession(
          quantityKg: (row['quantity_kg'] as num).toDouble(),
          label: row['session_label'] as String?,
          createdAt: DateTime.tryParse(row['created_at'] ?? ''),
        ),
    };
  }

  @override
  Future<PondInsightsData> pondInsights(String pondId) async {
    final prefs = await SharedPreferences.getInstance();
    final ponds = _decodeRows(prefs.getStringList(_pondsKey));
    final row = ponds.where((item) => item['id'] == pondId).firstOrNull;
    final today = _day(DateTime.now());
    final feedRows = _decodeRows(prefs.getStringList(_feedKey))
        .where(
          (item) =>
              recordBelongsToCrop(
                item,
                row ?? {},
                item['feed_date'] == null ? 'sample_date' : 'feed_date',
              ) &&
              row?['stocking_date'] != null &&
              (item['feed_date'] as String).compareTo(today) <= 0 &&
              ((item['feed_date'] ?? item['sample_date']) as String).compareTo(
                    row!['stocking_date'] as String,
                  ) >=
                  0,
        )
        .toList();
    final counts =
        _decodeRows(prefs.getStringList(_countKey))
            .where(
              (item) =>
                  recordBelongsToCrop(
                    item,
                    row ?? {},
                    item['feed_date'] == null ? 'sample_date' : 'feed_date',
                  ) &&
                  row?['stocking_date'] != null &&
                  (item['sample_date'] as String).compareTo(today) <= 0 &&
                  ((item['feed_date'] ?? item['sample_date']) as String)
                          .compareTo(row!['stocking_date'] as String) >=
                      0,
            )
            .toList()
          ..sort(
            (a, b) => (b['sample_date'] as String).compareTo(
              a['sample_date'] as String,
            ),
          );
    final stocking = DateTime.tryParse(
      row?['culture_origin_date'] as String? ??
          row?['stocking_date'] as String? ??
          '',
    );
    final doc = stocking == null
        ? 0
        : DateUtils.dateOnly(
            DateTime.now(),
          ).difference(DateUtils.dateOnly(stocking)).inDays;
    final species = row?['species'] == 'TIGER'
        ? Species.tiger
        : Species.vannamei;
    final latestCount = counts.isEmpty
        ? null
        : (counts.first['count_value'] as num).toDouble();
    final stocked =
        (row?['purchased_pl'] as num? ?? 0).toInt() +
        (row?['bonus_pl'] as num? ?? 0).toInt();
    final transfers = demoStoreTransfers(prefs);
    final shifted = _demoShiftedPl(row, transfers);
    final available = (stocked - shifted).clamp(0, stocked);
    final modeled =
        doc <= 30 ||
        (doc < PondCountProtocol.requiredFromDoc && latestCount == null);
    final countBased = !modeled && latestCount != null;
    final countDate = counts.isEmpty
        ? null
        : DateTime.parse(counts.first['sample_date'] as String);
    final age = countDate == null
        ? null
        : daysOfCulture(DateTime.now(), countDate);
    final frozen = countBased && (age ?? 0) > 5;
    final area = (row?['area_square_meters'] as num?)?.toDouble();
    var estimate = _demoEstimate(
      doc: doc,
      species: species,
      latestCount: latestCount,
      feedRows: feedRows,
      feedDays:
          _decodeRows(prefs.getStringList('aqualedger.demo.feed_details.v1'))
              .where((day) => recordBelongsToCrop(day, row ?? {}, 'feed_date'))
              .toList(),
      availablePl: available,
      areaSquareMeters: area,
      countDate: countDate,
      feedValidFrom: _demoFeedValidFrom(row, transfers),
    );
    var calculatedOn = estimate == null
        ? null
        : frozen
        ? estimate.basisDate
        : DateTime.now();
    final previousFeed = (row?['previous_feed_kg'] as num?)?.toDouble();
    final registeredOn = DateTime.tryParse(
      row?['registered_on'] as String? ?? '',
    );
    final cutoff =
        row?['previous_feed_through'] as String? ??
        (registeredOn == null
            ? null
            : _day(registeredOn.subtract(const Duration(days: 1))));
    final stockedOn = DateTime.tryParse(row?['stocking_date'] as String? ?? '');
    final totalComplete =
        previousFeed != null ||
        row?['nursery_effective_date'] != null ||
        row?['registration_kind'] == 'SAME_DAY' ||
        (registeredOn != null &&
            stockedOn != null &&
            !PondInsightsProtocol.requiresPreviousFeed(
              stockedOn,
              registeredOn,
            ));
    double netFeedThrough(DateTime date) => cropFeedTotal(
      through: date,
      openingKg: previousFeed,
      openingThrough: DateTime.tryParse(cutoff ?? ''),
      daily: feedRows.map(
        (feed) => (
          date: DateTime.parse(feed['feed_date'] as String),
          kg: (feed['quantity_kg'] as num).toDouble(),
        ),
      ),
      movements: transfers
          .where(
            (transfer) =>
                transfer['source_crop_id'] == demoCropId(row!) ||
                transfer['destination_crop_id'] == demoCropId(row) ||
                transfer['source_crop_id'] == null &&
                    transfer['source_pond_id'] == pondId ||
                transfer['destination_crop_id'] == null &&
                    transfer['destination_pond_id'] == pondId,
          )
          .map(
            (transfer) => (
              date: DateTime.parse(transfer['shift_date'] as String),
              kg:
                  (transfer['inherited_feed_kg'] as num? ?? 0).toDouble() *
                  (transfer['source_pond_id'] == pondId ? -1 : 1),
            ),
          ),
    );
    final totalFeed = netFeedThrough(DateTime.parse(today));
    double? feedThroughBasis(DateTime basis) {
      if (!totalComplete) return null;
      final date = _day(basis);
      if (previousFeed != null &&
          (cutoff == null ? date != today : date.compareTo(cutoff) < 0)) {
        return null;
      }
      return netFeedThrough(basis);
    }

    double? fcr;
    DateTime? fcrBasis;
    final cacheKey = 'aqualedger.demo.pond-insights.v4.$pondId';
    final cachedText = prefs.getString(cacheKey);
    if (countBased && cachedText != null && (frozen || estimate == null)) {
      final cached = jsonDecode(cachedText) as Map<String, dynamic>;
      if (cached['stocking_date'] == row?['stocking_date'] &&
          cached['culture_origin_date'] == row?['culture_origin_date'] &&
          cached['crop_id'] == row?['current_crop_id'] &&
          cached['available_pl'] == available &&
          cached['shifted_pl'] == shifted &&
          cached['feed_valid_from'] ==
              (_demoFeedValidFrom(row, transfers) == null
                  ? null
                  : _day(_demoFeedValidFrom(row, transfers)!)) &&
          cached['count_id'] == counts.first['id'] &&
          cached['count_updated_at'] == counts.first['updated_at'] &&
          cached['count_value'] == latestCount &&
          cached['sample_date'] ==
              (countDate == null ? null : _day(countDate))) {
        estimate = _DemoBiomassEstimate(
          averageDailyFeedKg: (cached['daily_feed'] as num).toDouble(),
          biomassKg: (cached['biomass'] as num).toDouble(),
          population: (cached['population'] as num).toInt(),
          averageBodyWeightG: (cached['weight'] as num).toDouble(),
          feedPercent: (cached['rate'] as num).toDouble(),
          feedWindowDays: 1,
          basisDate: DateTime.parse(cached['basis_date'] as String),
          feedDate: DateTime.parse(cached['feed_date'] as String),
        );
        calculatedOn = DateTime.parse(cached['calculated_on'] as String);
        if (frozen) {
          final feed = feedThroughBasis(
            DateTime.parse(
              cached['fcr_basis_date'] as String? ??
                  cached['basis_date'] as String,
            ),
          );
          fcr = feed == null || estimate.biomassKg <= 0
              ? null
              : feed / estimate.biomassKg;
          fcrBasis = DateTime.tryParse(
            cached['fcr_basis_date'] as String? ?? '',
          );
        }
      }
    }
    if (estimate != null &&
        estimate.biomassKg > 0 &&
        (!frozen || fcrBasis == null)) {
      final basis = frozen
          ? estimate.basisDate!
          : DateUtils.dateOnly(DateTime.now());
      final feedAtBasis = feedThroughBasis(basis);
      fcr = feedAtBasis == null ? null : feedAtBasis / estimate.biomassKg;
      fcrBasis = basis;
    }
    if (countBased && estimate != null && calculatedOn != null) {
      await prefs.setString(
        cacheKey,
        jsonEncode({
          'stocking_date': row?['stocking_date'],
          'culture_origin_date': row?['culture_origin_date'],
          'crop_id': row?['current_crop_id'],
          'available_pl': available,
          'shifted_pl': shifted,
          'feed_valid_from': _demoFeedValidFrom(row, transfers) == null
              ? null
              : _day(_demoFeedValidFrom(row, transfers)!),
          'count_id': counts.first['id'],
          'count_updated_at': counts.first['updated_at'],
          'count_value': latestCount,
          'sample_date': countDate == null ? null : _day(countDate),
          'calculated_on': calculatedOn.toIso8601String(),
          'daily_feed': estimate.averageDailyFeedKg,
          'biomass': estimate.biomassKg,
          'population': estimate.population,
          'weight': estimate.averageBodyWeightG,
          'rate': estimate.feedPercent,
          'basis_date': _day(estimate.basisDate!),
          'feed_date': _day(estimate.feedDate!),
          'fcr': fcr,
          'fcr_basis_date': fcrBasis == null ? null : _day(fcrBasis),
        }),
      );
    }
    final distinctCounts = <String, Map<String, dynamic>>{};
    for (final count in counts) {
      distinctCounts.putIfAbsent(count['sample_date'] as String, () => count);
    }
    final samples = distinctCounts.values.toList();
    double? dailyGrowth;
    if (samples.length >= 2) {
      final days = daysOfCulture(
        DateTime.parse(samples[0]['sample_date']),
        DateTime.parse(samples[1]['sample_date']),
      );
      if (days > 0) {
        dailyGrowth =
            (1000 / (samples[0]['count_value'] as num) -
                1000 / (samples[1]['count_value'] as num)) /
            days;
      }
    }
    final weight =
        estimate?.averageBodyWeightG ??
        _demoWeight(
          doc: doc,
          species: species,
          latestCount: latestCount,
          availablePl: available,
          areaSquareMeters: area,
        );
    final feedRate = weight == null
        ? null
        : species == Species.vannamei
        ? PondInsightsProtocol.feedPercent(weight)
        : ShrimpFeedRules.percentFor(
            species: species,
            averageBodyWeightG: weight,
          );
    return PondInsightsData(
      calculatedAt: calculatedOn,
      averageDailyFeedKg: doc <= 25 ? null : estimate?.averageDailyFeedKg,
      estimatedBiomassKg: estimate?.biomassKg,
      estimatedPopulation: estimate?.population,
      averageBodyWeightG: weight,
      feedPercent: feedRate,
      feedWindowDays: estimate?.feedWindowDays,
      estimatedSurvivalPercent: estimate == null || available <= 0
          ? null
          : doc <= 25
          ? PondInsightsProtocol.earlySurvivalFraction * 100
          : estimate.population / available * 100,
      dailyGrowthG: dailyGrowth,
      weeklyGrowthG: dailyGrowth == null ? null : dailyGrowth * 7,
      fcr: fcr,
      feedCost: null,
      applicationCost: null,
      otherExpenses: null,
      totalExpenditure: null,
      estimatedStockValue: null,
      ruleVersion: estimate == null ? null : PondInsightsProtocol.version,
      totalFeedKg: totalFeed,
      totalFeedComplete: totalComplete,
      totalStockedPl: stocked,
      availablePl: available,
      shiftedPl: shifted,
      estimateMethod: doc <= 25
          ? 'DENSITY_DOC'
          : modeled
          ? 'DENSITY_FEED'
          : 'YESTERDAY_FEED',
      countSampleDate: modeled ? null : countDate,
      estimateBasisDate: estimate?.basisDate,
      feedDate: estimate?.feedDate,
      fcrBasisDate: fcrBasis,
      fcrFrozen: frozen,
    );
  }

  @override
  Future<void> saveApplication({
    required String pondId,
    required String? catalogItemId,
    required String displayName,
    required double? quantity,
    required String unit,
    required double? amount,
    DateTime? treatmentDate,
    String? productType,
  }) async {
    if (displayName.trim().isEmpty ||
        (quantity != null &&
            (!quantity.isFinite ||
                quantity < 0.001 ||
                quantity > 999999999.999 ||
                (quantity * 1000 - (quantity * 1000).round()).abs() >
                    0.00001)) ||
        (productType != null &&
            !((productType == 'POWDER' && unit == 'kg') ||
                (productType == 'LIQUID' && unit == 'L')))) {
      throw const FormatException('Check the treatment details.');
    }
    final prefs = await SharedPreferences.getInstance();
    final rows = _decodeRows(prefs.getStringList(_applicationKey));
    rows.add({
      'pond_id': pondId,
      'catalog_item_id': catalogItemId,
      'application_date': pondApplicationRecordedAtUtc(),
      'display_name': displayName.trim(),
      'quantity': quantity,
      'unit': unit,
      'amount': amount,
      'treatment_date': ?(treatmentDate == null
          ? null
          : seedDate(treatmentDate)),
      'product_type': ?productType,
    });
    await prefs.setStringList(
      _applicationKey,
      rows.map(jsonEncode).toList(growable: false),
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }

  @override
  Future<void> respondDeal({
    required String dealId,
    required bool accept,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  @override
  Future<void> publishBuyerPrices({
    required Species species,
    required Map<int, double?> prices,
  }) async {
    SpeciesPolicy.requireEnabled(species);
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  @override
  Future<void> submitHarvest({
    required String harvestId,
    required double count,
    required double weightKg,
    required double pricePerKg,
    String? notes,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  @override
  Future<void> acceptHarvest({required String harvestId}) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  @override
  Future<void> confirmSeedAgreement({required String agreementId}) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  @override
  Future<void> setHatcheryAvailability({
    required Species species,
    required bool available,
  }) async {
    SpeciesPolicy.requireEnabled(species);
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  @override
  Future<void> withdrawDeal({required String dealId}) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }

  @override
  Future<void> startHarvest({required String dealId}) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }

  @override
  Future<void> allocateSeed({
    required String agreementId,
    required String pondId,
    required int quantity,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }

  @override
  Future<void> createPond({
    required String name,
    required Species species,
    required DateTime stockingDate,
    required int purchasedPl,
    required int bonusPl,
    required PondBoundary boundary,
    double survivalPercent = 90,
    String? farmId,
    bool prepareOnly = false,
    double? totalPlPriceRupees,
    double? transportationOtherExpensesRupees,
  }) async {
    SpeciesPolicy.requireEnabled(species);
    final prefs = await SharedPreferences.getInstance();
    final rows = [...?prefs.getStringList(_pondsKey)];
    final selected = farm == null ? null : await farm;
    if (farm != null &&
        (selected == null ||
            !selected.isOwner ||
            (farmId != null && farmId != selected.id))) {
      throw const FormatException(
        'Choose an owned farm in Farm Settings first.',
      );
    }
    final selectedFarmId = farmId ?? selected?.id ?? 'demo-farm';
    if (rows.any((raw) {
      final pond = jsonDecode(raw) as Map<String, dynamic>;
      return (pond['farm_id'] ?? 'demo-farm') == selectedFarmId &&
          (pond['name'] as String).trim().toLowerCase() ==
              name.trim().toLowerCase();
    })) {
      throw const FormatException(
        'A pond with this name already exists in this farm. Open the existing pond, or choose a different name.',
      );
    }
    final now = DateTime.now().toUtc().toIso8601String();
    rows.add(
      jsonEncode({
        'id': const Uuid().v4(),
        'farm_id': selectedFarmId,
        'name': name,
        'species': species == Species.tiger ? 'TIGER' : 'VANNAMEI',
        'stocking_date': prepareOnly ? null : stockingDate.toIso8601String(),
        'purchased_pl': prepareOnly ? 0 : purchasedPl,
        'bonus_pl': prepareOnly ? 0 : bonusPl,
        'initial_survival_percent': survivalPercent,
        'total_pl_price_rupees': totalPlPriceRupees,
        'transportation_other_expenses_rupees':
            transportationOtherExpensesRupees,
        'boundary_geojson': boundary.toGeoJson(),
        'area_square_meters': boundary.areaSquareMeters,
        'centroid_latitude': boundary.centroid.latitude,
        'centroid_longitude': boundary.centroid.longitude,
        'location_created_at': now,
        'location_updated_at': now,
      }),
    );
    if (!await prefs.setStringList(_pondsKey, rows)) {
      throw const FormatException(
        'The pond could not be saved on this device.',
      );
    }
  }

  @override
  Future<String> createFarmInvitation({
    required String mobile,
    required String role,
    String permissionLevel = 'WRITE',
    List<String> pondIds = const [],
    bool canViewFinancials = false,
    bool canViewMarket = false,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return 'DEMO1234';
  }

  @override
  Future<void> claimFarmInvitation({required String code}) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

class _DemoBiomassEstimate {
  const _DemoBiomassEstimate({
    required this.averageDailyFeedKg,
    required this.biomassKg,
    required this.population,
    required this.averageBodyWeightG,
    required this.feedPercent,
    required this.feedWindowDays,
    this.basisDate,
    this.feedDate,
  });

  final double averageDailyFeedKg, biomassKg, averageBodyWeightG, feedPercent;
  final int population, feedWindowDays;
  final DateTime? basisDate, feedDate;
}
