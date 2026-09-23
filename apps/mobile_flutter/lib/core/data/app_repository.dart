import 'dart:convert';
import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../config/app_config.dart';
import '../domain/pond_boundary.dart';
import '../domain/count_protocol.dart';
import '../domain/calculations.dart';
import '../domain/feed_rules.dart';
import '../domain/growth_benchmark.dart';
import '../models/models.dart';
import 'hatchery_join_repository.dart';
import 'seed_repository.dart';

abstract interface class AppRepository {
  Future<List<PondSummary>> farmerPonds();
  Future<FarmerIdentity> farmerIdentity();
  Future<void> updateProfileName(String name);
  Future<GrowthBenchmark?> activeGrowthBenchmark(Species species);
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
  });
  Future<void> saveApplication({
    required String pondId,
    required String catalogItemId,
    required String displayName,
    required double quantity,
    required String unit,
    required double amount,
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
  });
  Future<String> createFarmInvitation({
    required String mobile,
    required String role,
    List<String> pondIds,
    bool canViewFinancials,
    bool canViewMarket,
  });
  Future<void> claimFarmInvitation({required String code});
}

class DailyFeedSession {
  const DailyFeedSession({required this.quantityKg, required this.createdAt});
  final double quantityKg;
  final DateTime? createdAt;
  bool get canCorrect {
    final created = createdAt;
    return created != null &&
        DateTime.now().toUtc().isBefore(
          created.toUtc().add(const Duration(hours: 48)),
        );
  }
}

String pondApplicationRecordedAtUtc([DateTime? now]) =>
    (now ?? DateTime.now()).toUtc().toIso8601String();

final appRepositoryProvider = Provider<AppRepository>((ref) {
  if (AppConfig.demoMode) return DemoAppRepository();
  return SupabaseAppRepository(Supabase.instance.client);
});

class SupabaseAppRepository implements AppRepository {
  SupabaseAppRepository(this.db);
  final SupabaseClient db;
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
    final ownedFarms = await db
        .from('farms')
        .select('name')
        .eq('owner_user_id', user.id)
        .isFilter('archived_at', null)
        .order('created_at')
        .limit(1);
    String? farmName = (ownedFarms as List).isEmpty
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

  @override
  Future<GrowthBenchmark?> activeGrowthBenchmark(Species species) async {
    final benchmarks = await db
        .from('growth_benchmarks')
        .select('id,version,species')
        .eq('species', species == Species.tiger ? 'TIGER' : 'VANNAMEI')
        .eq('active', true)
        .order('created_at', ascending: false)
        .limit(1);
    if ((benchmarks as List).isEmpty) return null;
    final benchmark = benchmarks.first;
    final days = await db
        .from('growth_benchmark_days')
        .select('doc,expected_abw_g')
        .eq('benchmark_id', benchmark['id'])
        .order('doc');
    return GrowthBenchmark(
      id: benchmark['id'] as String,
      version: benchmark['version'] as String,
      species: benchmark['species'] == 'TIGER'
          ? Species.tiger
          : Species.vannamei,
      expectedAbwByDoc: {
        for (final row in days as List)
          (row['doc'] as num).toInt(): (row['expected_abw_g'] as num)
              .toDouble(),
      },
    );
  }

  @override
  Future<PondHistory> pondHistory(String pondId) async {
    final results = await Future.wait([
      db
          .from('pond_feed_entries')
          .select('feed_date,session_number,quantity_kg')
          .eq('pond_id', pondId)
          .order('feed_date', ascending: false)
          .order('session_number'),
      db
          .from('pond_application_entries')
          .select('application_date,display_name_snapshot,quantity,unit,amount')
          .eq('pond_id', pondId)
          .order('application_date', ascending: false),
      db
          .from('count_samples')
          .select('sample_date,count_value')
          .eq('pond_id', pondId)
          .order('sample_date'),
    ]);
    List observationsRows = const [];
    try {
      observationsRows = await db
          .from('pond_growth_observations')
          .select(
            'observation_date,expected_abw_g,performance_percentage,growth_status',
          )
          .eq('pond_id', pondId);
    } catch (_) {
      // Keep feed/application history available until the growth migration is
      // deployed. The UI can calculate from the active benchmark meanwhile.
    }
    final observations = {
      for (final row in observationsRows)
        row['observation_date'] as String: row as Map<String, dynamic>,
    };
    return PondHistory(
      feedEntries: (results[0] as List)
          .map(
            (row) => PondFeedHistoryEntry(
              date: DateTime.parse(row['feed_date'] as String),
              session: (row['session_number'] as num).toInt(),
              quantityKg: (row['quantity_kg'] as num).toDouble(),
            ),
          )
          .toList(),
      applications: (results[1] as List)
          .map(
            (row) => PondApplicationHistoryEntry(
              date: DateTime.parse(row['application_date'] as String).toLocal(),
              name: row['display_name_snapshot'] as String,
              quantity: (row['quantity'] as num).toDouble(),
              unit: row['unit'] as String,
              amount: (row['amount'] as num).toDouble(),
            ),
          )
          .toList(),
      counts: (results[2] as List).map((row) {
        final observation = observations[row['sample_date'] as String];
        return PondCountHistoryEntry(
          date: DateTime.parse(row['sample_date'] as String),
          count: (row['count_value'] as num).toDouble(),
          expectedAbwG: (observation?['expected_abw_g'] as num?)?.toDouble(),
          performancePercent: (observation?['performance_percentage'] as num?)
              ?.toDouble(),
          growthStatus: observation?['growth_status'] as String?,
        );
      }).toList(),
    );
  }

  @override
  Future<List<PondSummary>> farmerPonds() async {
    final rows = await db
        .from('ponds')
        .select(
          'id,farm_id,name,species,stocking_date,purchased_pl,bonus_pl,boundary_geojson,area_square_meters,location_updated_at',
        );
    final today = DateTime.now();
    return Future.wait(
      (rows as List).map((row) async {
        final id = row['id'] as String;
        final feeds = await db
            .from('pond_feed_entries')
            .select('quantity_kg')
            .eq('pond_id', id)
            .eq('feed_date', today.toIso8601String().substring(0, 10));
        final counts = await db
            .from('count_samples')
            .select('count_value,sample_date')
            .eq('pond_id', id)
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
          row['stocking_date'] as String? ?? '',
        );
        final doc = stocking == null
            ? 0
            : DateUtils.dateOnly(
                    today,
                  ).difference(DateUtils.dateOnly(stocking)).inDays +
                  1;
        final status = PondCountProtocol.status(
          doc: doc,
          latestCount: count,
          countAgeDays: age,
        );
        return PondSummary(
          id: id,
          farmId: row['farm_id'],
          purchasedPl: row['purchased_pl'] ?? 0,
          bonusPl: row['bonus_pl'] ?? 0,
          name: row['name'] as String,
          species: (row['species'] == 'TIGER'
              ? Species.tiger
              : Species.vannamei),
          doc: doc,
          todayFeedKg: feed,
          latestCount: count,
          countAgeDays: age,
          estimatedBiomassKg:
              doc >= PondCalculations.insightsStartDoc &&
                  !PondCountProtocol.needsAttention(status)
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
          'id,company_name,mobile,location,rating,supports_vannamei,supports_tiger,buyer_prices(count_value,price_per_kg,published_at,status)',
        )
        .eq('verification_status', 'VERIFIED')
        .order('rating', ascending: false);
    return (rows as List).map((e) {
      final pr = <int, double>{};
      String updated = 'No published prices';
      for (final p in (e['buyer_prices'] as List? ?? const [])) {
        if (p['status'] == 'PUBLISHED' && p['price_per_kg'] != null) {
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
        species: [
          if (e['supports_vannamei'] == true) Species.vannamei,
          if (e['supports_tiger'] == true) Species.tiger,
        ],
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
        availability[item['species'] == 'TIGER'
                ? Species.tiger
                : Species.vannamei] =
            item['is_available'] == true;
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
  Future<List<DealSummary>> farmerDeals() async => _deals();
  @override
  Future<List<DealSummary>> buyerDeals() async => _deals();
  Future<List<DealSummary>> _deals() async {
    final rows = await db
        .from('buyer_deals')
        .select(
          'id,status,expected_count,indicative_price,ponds(name),buyer_profiles(company_name)',
        )
        .order('created_at', ascending: false);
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
    final rows = await db
        .from('seed_agreements')
        .select(
          'id,species,purchased_seed,bonus_seed,status,farmer_name_snapshot',
        )
        .order('created_at', ascending: false);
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
    final rows = await db
        .from('harvests')
        .select(
          'id,status,harvest_date,buyer_deals(ponds(name),buyer_profiles(company_name))',
        )
        .order('created_at', ascending: false);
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
  }) async {
    await db.from('count_samples').upsert({
      'pond_id': pondId,
      'sample_date': date.toIso8601String().substring(0, 10),
      'count_value': count,
      'entered_by': db.auth.currentUser!.id,
    }, onConflict: 'pond_id,sample_date');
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
        .eq('active', true)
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
        .select('session_number,quantity_kg,created_at')
        .eq('pond_id', pondId)
        .eq('feed_date', date.toIso8601String().substring(0, 10))
        .order('session_number');
    return {
      for (final row in rows as List)
        (row['session_number'] as num).toInt(): DailyFeedSession(
          quantityKg: (row['quantity_kg'] as num).toDouble(),
          createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
        ),
    };
  }

  @override
  Future<PondInsightsData> pondInsights(String pondId) async {
    final results = await Future.wait([
      db.rpc('get_pond_operational_metrics', params: {'p_pond': pondId}),
      db.rpc('get_pond_financials', params: {'p_pond': pondId}),
    ]);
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
      ruleVersion: (operational['rule_version'] as num?)?.toInt(),
    );
  }

  @override
  Future<void> saveApplication({
    required String pondId,
    required String catalogItemId,
    required String displayName,
    required double quantity,
    required String unit,
    required double amount,
  }) async {
    await db.from('pond_application_entries').insert({
      'pond_id': pondId,
      'catalog_item_id': catalogItemId,
      'application_date': pondApplicationRecordedAtUtc(),
      'display_name_snapshot': displayName,
      'quantity': quantity,
      'unit': unit,
      'amount': amount,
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
  }) async {
    final farm = await db
        .from('farms')
        .select('id')
        .eq('owner_user_id', db.auth.currentUser!.id)
        .isFilter('archived_at', null)
        .order('created_at')
        .limit(1)
        .single();
    await db.from('ponds').insert({
      'farm_id': farmId ?? farm['id'],
      'name': name,
      'species': species == Species.tiger ? 'TIGER' : 'VANNAMEI',
      'stocking_date': prepareOnly
          ? null
          : stockingDate.toIso8601String().substring(0, 10),
      'purchased_pl': prepareOnly ? 0 : purchasedPl,
      'bonus_pl': prepareOnly ? 0 : bonusPl,
      'initial_survival_percent': survivalPercent,
      // The database trigger validates this ring and computes all area fields.
      'boundary_geojson': boundary.toGeoJson(),
      'created_by': db.auth.currentUser!.id,
    });
  }

  @override
  Future<String> createFarmInvitation({
    required String mobile,
    required String role,
    List<String> pondIds = const [],
    bool canViewFinancials = false,
    bool canViewMarket = false,
  }) async {
    final farm = await db
        .from('farms')
        .select('id')
        .eq('owner_user_id', db.auth.currentUser!.id)
        .isFilter('archived_at', null)
        .order('created_at')
        .limit(1)
        .single();
    final result = await db.rpc(
      'create_farm_invitation',
      params: {
        'p_farm_id': farm['id'],
        'p_mobile': mobile,
        'p_role': role,
        'p_pond_ids': pondIds,
        'p_permission_level': 'WRITE',
        'p_can_view_financials': canViewFinancials,
        'p_can_view_market': canViewMarket,
      },
    );
    return (result as Map<String, dynamic>)['invite_code'] as String;
  }

  @override
  Future<void> claimFarmInvitation({required String code}) async {
    await db.rpc('claim_farm_invitation', params: {'p_invite_code': code});
  }
}

class DemoAppRepository implements AppRepository {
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
          .toList();

  @override
  Future<FarmerIdentity> farmerIdentity() async {
    final prefs = await SharedPreferences.getInstance();
    return FarmerIdentity(
      name: prefs.getString(_farmerNameKey)?.trim().isNotEmpty == true
          ? prefs.getString(_farmerNameKey)!.trim()
          : 'Farmer',
      farmName: prefs.getString(_farmKey)?.trim().isNotEmpty == true
          ? prefs.getString(_farmKey)!.trim()
          : 'Your farm',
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
  Future<GrowthBenchmark?> activeGrowthBenchmark(Species species) async {
    if (species == Species.tiger) return null;
    return GrowthBenchmark.fromAnchors(
      id: 'demo-ap-vannamei-v1',
      version: 'AP_VANNAMEI_V1',
      species: Species.vannamei,
      anchors: const {
        1: 0.05,
        20: 0.75,
        30: 3.50,
        31: 3.75,
        32: 4.00,
        54: 9.70,
        55: 10.00,
        150: 34.50,
      },
    );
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
    final species = pond?['species'] == 'TIGER'
        ? Species.tiger
        : Species.vannamei;
    final benchmark = await activeGrowthBenchmark(species);
    final feeds = _decodeRows(prefs.getStringList(_feedKey))
        .where((row) => row['pond_id'] == pondId)
        .map(
          (row) => PondFeedHistoryEntry(
            date: DateTime.parse(row['feed_date'] as String),
            session: (row['session_number'] as num).toInt(),
            quantityKg: (row['quantity_kg'] as num).toDouble(),
          ),
        )
        .toList();
    final applications = _decodeRows(prefs.getStringList(_applicationKey))
        .where((row) => row['pond_id'] == pondId)
        .map(
          (row) => PondApplicationHistoryEntry(
            date: DateTime.parse(row['application_date'] as String).toLocal(),
            name: row['display_name'] as String,
            quantity: (row['quantity'] as num).toDouble(),
            unit: row['unit'] as String,
            amount: (row['amount'] as num).toDouble(),
          ),
        )
        .toList();
    final counts = _decodeRows(prefs.getStringList(_countKey))
        .where((row) => row['pond_id'] == pondId)
        .map((row) {
          final date = DateTime.parse(row['sample_date'] as String);
          final count = (row['count_value'] as num).toDouble();
          final doc = stockingDate == null
              ? 0
              : DateUtils.dateOnly(
                      date,
                    ).difference(DateUtils.dateOnly(stockingDate)).inDays +
                    1;
          final expected = benchmark?.expectedAbw(doc);
          final assessment = expected == null
              ? null
              : assessGrowth(pondAbwG: 1000 / count, expectedAbwG: expected);
          return PondCountHistoryEntry(
            date: date,
            count: count,
            expectedAbwG: expected,
            performancePercent: assessment?.performancePercent,
            growthStatus: assessment?.status.databaseValue,
          );
        })
        .toList();
    return PondHistory(
      feedEntries: feeds,
      applications: applications,
      counts: counts,
    );
  }

  _DemoBiomassEstimate? _demoEstimate({
    required int doc,
    required Species species,
    required double? latestCount,
    required List<Map<String, dynamic>> feedRows,
  }) {
    if (doc < PondCalculations.insightsStartDoc || latestCount == null) {
      return null;
    }
    final feedAverage = _demoFeedAverage(feedRows);
    if (feedAverage == null) return null;
    final averageFeed = feedAverage.kg;
    final abw = PondCalculations.averageBodyWeightFromCount(latestCount);
    final feedPercent = ShrimpFeedRules.percentFor(
      species: species,
      averageBodyWeightG: abw,
    );
    if (feedPercent == null) return null;
    final biomass = PondCalculations.estimatedBiomassFromFeed(
      averageDailyFeedKg: averageFeed,
      approvedFeedPercent: feedPercent,
    );
    return _DemoBiomassEstimate(
      averageDailyFeedKg: averageFeed,
      biomassKg: biomass,
      population: PondCalculations.estimatedPopulationFromBiomass(
        biomassKg: biomass,
        averageBodyWeightG: abw,
      ),
      averageBodyWeightG: abw,
      feedPercent: feedPercent,
      feedWindowDays: feedAverage.days,
    );
  }

  ({double kg, int days})? _demoFeedAverage(
    List<Map<String, dynamic>> feedRows,
  ) {
    final dailyTotals = <String, double>{};
    for (final row in feedRows) {
      final day = row['feed_date'] as String;
      dailyTotals.update(
        day,
        (value) => value + (row['quantity_kg'] as num).toDouble(),
        ifAbsent: () => (row['quantity_kg'] as num).toDouble(),
      );
    }
    final days = dailyTotals.keys.toList()..sort((a, b) => b.compareTo(a));
    final selectedDays = days.take(3).toList();
    if (selectedDays.isEmpty) return null;
    final averageFeed =
        selectedDays
            .map((day) => dailyTotals[day]!)
            .fold<double>(0, (sum, value) => sum + value) /
        selectedDays.length;
    return (kg: averageFeed, days: selectedDays.length);
  }

  @override
  Future<List<PondSummary>> farmerPonds() async {
    final prefs = await SharedPreferences.getInstance();
    final feedRows = _decodeRows(prefs.getStringList(_feedKey));
    final countRows = _decodeRows(prefs.getStringList(_countKey));
    final today = DateUtils.dateOnly(DateTime.now());
    return (prefs.getStringList(_pondsKey) ?? []).map((raw) {
      final row = jsonDecode(raw) as Map<String, dynamic>;
      final doc = row['stocking_date'] == null
          ? 0
          : DateUtils.dateOnly(DateTime.now())
                    .difference(
                      DateUtils.dateOnly(DateTime.parse(row['stocking_date'])),
                    )
                    .inDays +
                1;
      final pondFeedRows = feedRows
          .where((feed) => feed['pond_id'] == row['id'])
          .toList();
      final todayFeed = pondFeedRows
          .where((feed) => feed['feed_date'] == _day(today))
          .fold<double>(
            0,
            (sum, feed) => sum + (feed['quantity_kg'] as num).toDouble(),
          );
      final pondCounts =
          countRows.where((sample) => sample['pond_id'] == row['id']).toList()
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
      );
      return PondSummary(
        id: row['id'],
        farmId: row['farm_id'] ?? 'demo-farm',
        purchasedPl: row['purchased_pl'] ?? 0,
        bonusPl: row['bonus_pl'] ?? 0,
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
        ),
        boundary: PondBoundary.fromGeoJson(
          Map<String, dynamic>.from(row['boundary_geojson']),
        ),
        areaSquareMeters: (row['area_square_meters'] as num).toDouble(),
        locationUpdatedAt: DateTime.parse(row['location_updated_at']),
      );
    }).toList();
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
      species: [Species.vannamei, Species.tiger],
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
        availability: {Species.vannamei: true, Species.tiger: false},
        updatedLabel: 'Updated today',
      ),
      const HatcherySummary(
        id: 'hatchery-2',
        companyName: 'Coastal Seed Centre',
        location: 'Kakinada',
        mobile: '',
        rating: 4.5,
        availability: {Species.vannamei: true, Species.tiger: true},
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
              Species.tiger: application['supports_tiger'] == true,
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
    final rows = _decodeRows(prefs.getStringList(_feedKey));
    final day = _day(date);
    final previous = rows
        .where(
          (row) =>
              row['pond_id'] == pondId &&
              row['feed_date'] == day &&
              row['session_number'] == session,
        )
        .firstOrNull;
    final created = DateTime.tryParse(previous?['created_at'] ?? '');
    if (previous != null &&
        (created == null ||
            !DateTime.now().toUtc().isBefore(
              created.toUtc().add(const Duration(hours: 48)),
            ))) {
      throw const FormatException('Feed entry is locked after 48 hours.');
    }
    rows.remove(previous);
    rows.add({
      'pond_id': pondId,
      'feed_date': day,
      'session_number': session,
      'feed_product_id': feedProductId,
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
    final rows = _decodeRows(prefs.getStringList(_feedKey));
    final row = rows
        .where(
          (item) =>
              item['pond_id'] == pondId &&
              item['feed_date'] == _day(date) &&
              item['session_number'] == session,
        )
        .firstOrNull;
    if (row == null) return;
    final created = DateTime.tryParse(row['created_at'] ?? '');
    if (created == null ||
        !DateTime.now().toUtc().isBefore(
          created.toUtc().add(const Duration(hours: 48)),
        )) {
      throw const FormatException('Feed entry is locked after 48 hours.');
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
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final rows = _decodeRows(prefs.getStringList(_countKey));
    final day = _day(date);
    rows.removeWhere(
      (row) => row['pond_id'] == pondId && row['sample_date'] == day,
    );
    rows.add({'pond_id': pondId, 'sample_date': day, 'count_value': count});
    await prefs.setStringList(
      _countKey,
      rows.map(jsonEncode).toList(growable: false),
    );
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
    final rows = _decodeRows(
      (await SharedPreferences.getInstance()).getStringList(_feedKey),
    );
    return {
      for (final row in rows.where(
        (row) => row['pond_id'] == pondId && row['feed_date'] == _day(date),
      ))
        (row['session_number'] as num).toInt(): DailyFeedSession(
          quantityKg: (row['quantity_kg'] as num).toDouble(),
          createdAt: DateTime.tryParse(row['created_at'] ?? ''),
        ),
    };
  }

  @override
  Future<PondInsightsData> pondInsights(String pondId) async {
    final prefs = await SharedPreferences.getInstance();
    final ponds = _decodeRows(prefs.getStringList(_pondsKey));
    final row = ponds.where((item) => item['id'] == pondId).firstOrNull;
    final feedRows = _decodeRows(
      prefs.getStringList(_feedKey),
    ).where((item) => item['pond_id'] == pondId).toList();
    final counts =
        _decodeRows(
          prefs.getStringList(_countKey),
        ).where((item) => item['pond_id'] == pondId).toList()..sort(
          (a, b) => (b['sample_date'] as String).compareTo(
            a['sample_date'] as String,
          ),
        );
    final stocking = DateTime.tryParse(row?['stocking_date'] as String? ?? '');
    final doc = stocking == null
        ? 0
        : DateUtils.dateOnly(
                DateTime.now(),
              ).difference(DateUtils.dateOnly(stocking)).inDays +
              1;
    final species = row?['species'] == 'TIGER'
        ? Species.tiger
        : Species.vannamei;
    final latestCount = counts.isEmpty
        ? null
        : (counts.first['count_value'] as num).toDouble();
    final estimate = _demoEstimate(
      doc: doc,
      species: species,
      latestCount: latestCount,
      feedRows: feedRows,
    );
    final feedAverage = doc < PondCalculations.insightsStartDoc
        ? null
        : _demoFeedAverage(feedRows);
    final stocked =
        ((row?['purchased_pl'] as num?)?.toInt() ?? 0) +
        ((row?['bonus_pl'] as num?)?.toInt() ?? 0);
    final survival = estimate == null || stocked <= 0
        ? null
        : estimate.population / stocked * 100;
    return PondInsightsData(
      calculatedAt: feedAverage == null ? null : DateTime.now(),
      averageDailyFeedKg: feedAverage?.kg,
      estimatedBiomassKg: estimate?.biomassKg,
      estimatedPopulation: estimate?.population,
      averageBodyWeightG: estimate?.averageBodyWeightG,
      feedPercent: estimate?.feedPercent,
      feedWindowDays: feedAverage?.days,
      estimatedSurvivalPercent: survival,
      dailyGrowthG: null,
      weeklyGrowthG: null,
      fcr: null,
      feedCost: null,
      applicationCost: null,
      otherExpenses: null,
      totalExpenditure: null,
      estimatedStockValue: null,
      ruleVersion: estimate == null ? null : ShrimpFeedRules.version,
    );
  }

  @override
  Future<void> saveApplication({
    required String pondId,
    required String catalogItemId,
    required String displayName,
    required double quantity,
    required String unit,
    required double amount,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final rows = _decodeRows(prefs.getStringList(_applicationKey));
    rows.add({
      'pond_id': pondId,
      'catalog_item_id': catalogItemId,
      'application_date': pondApplicationRecordedAtUtc(),
      'display_name': displayName,
      'quantity': quantity,
      'unit': unit,
      'amount': amount,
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
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final rows = [...?prefs.getStringList(_pondsKey)];
    if (rows.any(
      (raw) =>
          (jsonDecode(raw)['name'] as String).toLowerCase() ==
          name.toLowerCase(),
    )) {
      throw const FormatException('A pond with that name already exists.');
    }
    final now = DateTime.now().toUtc().toIso8601String();
    rows.add(
      jsonEncode({
        'id': const Uuid().v4(),
        'farm_id': farmId ?? 'demo-farm',
        'name': name,
        'species': species == Species.tiger ? 'TIGER' : 'VANNAMEI',
        'stocking_date': prepareOnly ? null : stockingDate.toIso8601String(),
        'purchased_pl': prepareOnly ? 0 : purchasedPl,
        'bonus_pl': prepareOnly ? 0 : bonusPl,
        'initial_survival_percent': survivalPercent,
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
  });

  final double averageDailyFeedKg, biomassKg, averageBodyWeightG, feedPercent;
  final int population, feedWindowDays;
}
