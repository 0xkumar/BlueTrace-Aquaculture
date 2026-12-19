import 'session_provider.dart';
import 'farm_local_data.dart';
import 'farm_workspace.dart';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../config/app_config.dart';
import '../models/models.dart';

String seedDate(DateTime value) => value.toIso8601String().substring(0, 10);
String speciesCode(Species value) =>
    value == Species.tiger ? 'TIGER' : 'VANNAMEI';

class FarmChoice {
  const FarmChoice(
    this.id,
    this.name, {
    this.role = 'OWNER',
    this.location = '',
    this.permission = 'WRITE',
  });
  final String id, name;
  final String role, location, permission;
  bool get isOwner => role == 'OWNER';
}

class SeedStock {
  SeedStock(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'];
  String get pondId => data['pond_id'];
  String get pondName => data['pond_name_snapshot'];
  String? get purchaseId => data['seed_agreement_id'];
  String get supplier => data['supplier_name'];
  String get kind => data['source_kind'];
  int get purchased => data['purchased_pl'];
  int get bonus => data['bonus_pl'];
  int get total => purchased + bonus;
  String get date => data['stocking_date'];
  DateTime? get createdAt => DateTime.tryParse(data['created_at'] ?? '');
  bool get canCorrect {
    final created = createdAt;
    return created != null &&
        DateTime.now().toUtc().isBefore(
          created.toUtc().add(const Duration(hours: 48)),
        );
  }

  Duration? get correctionRemaining {
    final created = createdAt;
    if (created == null) return null;
    final remaining = created
        .toUtc()
        .add(const Duration(hours: 48))
        .difference(DateTime.now().toUtc());
    return remaining.isNegative ? Duration.zero : remaining;
  }
}

class SeedPurchase {
  SeedPurchase(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'];
  String? get farmId => data['farm_id'];
  String get farmName => data['farm_name_snapshot'] ?? 'Legacy farm record';
  String get farmerName => data['farmer_name_snapshot'] ?? 'Farmer';
  String get hatchery =>
      data['hatchery_profiles']?['company_name'] ??
      data['hatchery_name'] ??
      'Hatchery';
  String get status => data['status'];
  String get date => data['purchase_date'];
  String? get reason => data['response_note'];
  String? get batch => data['batch_lot'];
  Species get species =>
      data['species'] == 'TIGER' ? Species.tiger : Species.vannamei;
  int get purchased => data['purchased_seed'];
  int get bonus => data['bonus_seed'];
  double? get price => (data['price_per_seed'] as num?)?.toDouble();
  String get priceUnit => data['pricing_unit'] ?? 'PER_PL';
  double? get amount => price == null
      ? null
      : purchased * price! / (priceUnit == 'PER_1000_PL' ? 1000 : 1);
  List<SeedStock> get stocks => (data['pond_seed_stockings'] as List? ?? [])
      .map((e) => SeedStock(Map<String, dynamic>.from(e)))
      .toList();
  bool get needsReconciliation =>
      farmId == null ||
      (data['seed_pond_allocations'] as List? ?? []).isNotEmpty;
  int get remainingPurchased =>
      purchased - stocks.fold(0, (sum, row) => sum + row.purchased);
  int get remainingBonus =>
      bonus - stocks.fold(0, (sum, row) => sum + row.bonus);
  int get remaining => remainingPurchased + remainingBonus;
  String get label => switch (status) {
    'PENDING' => 'Awaiting confirmation',
    'CONFIRMED' =>
      needsReconciliation
          ? 'Stocking details need review'
          : remaining == 0
          ? 'Fully stocked'
          : stocks.isEmpty
          ? 'Ready to stock'
          : 'Partially stocked',
    'CANCELLED' => 'Declined',
    _ => status,
  };
}

class HatcherySalesSummary {
  const HatcherySalesSummary({
    required this.lastSevenDaysPl,
    required this.monthPl,
    required this.yearPl,
    required this.yearEarnings,
    required this.unpricedYearPurchases,
    required this.confirmedPurchases,
  });

  final int lastSevenDaysPl, monthPl, yearPl, unpricedYearPurchases;
  final double yearEarnings;
  final List<SeedPurchase> confirmedPurchases;
}

HatcherySalesSummary summarizeHatcherySales(
  List<SeedPurchase> purchases, {
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  final todayKey = seedDate(today);
  final lastSevenDaysKey = seedDate(
    DateTime(
      today.year,
      today.month,
      today.day,
    ).subtract(const Duration(days: 6)),
  );
  final monthKey = seedDate(DateTime(today.year, today.month));
  final yearKey = seedDate(DateTime(today.year));
  final confirmed = purchases
      .where(
        (purchase) =>
            purchase.status == 'CONFIRMED' &&
            purchase.date.compareTo(todayKey) <= 0,
      )
      .toList(growable: false);
  final inLastSevenDays = confirmed.where(
    (purchase) => purchase.date.compareTo(lastSevenDaysKey) >= 0,
  );
  final inMonth = confirmed.where(
    (purchase) => purchase.date.compareTo(monthKey) >= 0,
  );
  final inYear = confirmed.where(
    (purchase) => purchase.date.compareTo(yearKey) >= 0,
  );

  int sold(Iterable<SeedPurchase> rows) =>
      rows.fold(0, (sum, purchase) => sum + purchase.purchased);

  return HatcherySalesSummary(
    lastSevenDaysPl: sold(inLastSevenDays),
    monthPl: sold(inMonth),
    yearPl: sold(inYear),
    yearEarnings: inYear.fold(
      0,
      (sum, purchase) => sum + (purchase.amount ?? 0),
    ),
    unpricedYearPurchases: inYear
        .where((purchase) => purchase.amount == null)
        .length,
    confirmedPurchases: confirmed,
  );
}

/// Allocate a total proportionally against the remaining purchased/bonus balances.
/// Integer arithmetic avoids rounding drift; taking all remaining PL exhausts both.
({int purchased, int bonus}) splitSeed(int total, int purchased, int bonus) {
  if (total <= 0 || purchased < 0 || bonus < 0 || total > purchased + bonus) {
    throw const FormatException('Enter a quantity within the available PL.');
  }
  final allocatedBonus =
      ((BigInt.from(total) * BigInt.from(bonus)) ~/
              BigInt.from(purchased + bonus))
          .toInt();
  return (purchased: total - allocatedBonus, bonus: allocatedBonus);
}

final seedRepositoryProvider = Provider((ref) {
  ref.watch(authUserIdProvider);
  return SeedRepository();
});
final seedFarmsProvider = FutureProvider(
  (ref) => ref.watch(seedRepositoryProvider).farms(),
);
final seedPurchasesProvider = FutureProvider(
  (ref) => ref.watch(seedRepositoryProvider).purchases(),
);
final farmSeedPurchasesProvider = FutureProvider((ref) async {
  final farm = await ref.watch(activeFarmProvider.future);
  if (farm == null) return <SeedPurchase>[];
  return ref.watch(seedRepositoryProvider).purchases(farmId: farm.id);
});
final seedStocksProvider = FutureProvider.family<List<SeedStock>, String>(
  (ref, id) => ref.watch(seedRepositoryProvider).stocks(id),
);

class SeedRepository {
  SeedRepository({bool? demo}) : demo = demo ?? AppConfig.demoMode;
  final bool demo;
  SupabaseClient get db => Supabase.instance.client;
  static const purchaseKey = 'aqualedger.demo.seed.purchases.v1';
  static const stockKey = 'aqualedger.demo.seed.stocks.v1';
  static const pondsKey = 'aqualedger.demo.ponds.v1';
  static const farmKey = 'aqualedger.demo.farm.v1';

  Future<List<Map<String, dynamic>>> _read(String key) async {
    final p = await SharedPreferences.getInstance();
    return (p.getStringList(key) ?? [])
        .map((e) => Map<String, dynamic>.from(jsonDecode(e)))
        .toList();
  }

  Future<void> _write(String key, List<Map<String, dynamic>> rows) async {
    final p = await SharedPreferences.getInstance();
    if (!await p.setStringList(key, rows.map(jsonEncode).toList())) {
      throw const FormatException(
        'Could not save on this device. Please retry.',
      );
    }
  }

  Future<List<FarmChoice>> farms() async {
    if (demo) {
      final prefs = await SharedPreferences.getInstance();
      return (await FarmWorkspaceRepository.demoFarms(prefs))
          .map(
            (farm) => FarmChoice(
              farm['id'] as String,
              farm['name'] as String,
              location: farm['location'] as String? ?? '',
            ),
          )
          .toList();
    }
    await FarmLocalData.recoverPending(db);
    final rows = await db
        .from('farms')
        .select(
          'id,name,location_text,owner_user_id,farm_members(user_id,role,status,default_permission_level)',
        )
        .isFilter('archived_at', null)
        .order('name');
    final uid = db.auth.currentUser!.id;
    return rows.map((e) {
      final member = (e['farm_members'] as List? ?? [])
          .where((m) => m['user_id'] == uid && m['status'] == 'ACTIVE')
          .firstOrNull;
      return FarmChoice(
        e['id'],
        e['name'],
        role: e['owner_user_id'] == uid
            ? 'OWNER'
            : member?['role'] as String? ?? 'WORKER',
        permission: member?['default_permission_level'] as String? ?? 'WRITE',
        location: e['location_text'] as String? ?? '',
      );
    }).toList();
  }

  Future<List<SeedPurchase>> purchases({String? farmId}) async {
    if (!demo) {
      var query = db
          .from('seed_agreements')
          .select(
            '*,hatchery_profiles(company_name),pond_seed_stockings(*),seed_pond_allocations(id)',
          );
      if (farmId != null) query = query.eq('farm_id', farmId);
      final rows = await query.order('created_at', ascending: false);
      return rows.map(SeedPurchase.new).toList();
    }
    final rows = await _read(purchaseKey);
    final entries = await _read(stockKey);
    return rows.reversed
        .where((row) => farmId == null || row['farm_id'] == farmId)
        .map(
          (e) => SeedPurchase({
            ...e,
            'pond_seed_stockings': entries
                .where((s) => s['seed_agreement_id'] == e['id'])
                .toList(),
          }),
        )
        .toList();
  }

  Future<List<SeedStock>> stocks(String pondId) async {
    if (!demo) {
      final rows = await db
          .from('pond_seed_stockings')
          .select()
          .eq('pond_id', pondId)
          .order('stocking_date');
      return rows.map(SeedStock.new).toList();
    }
    return (await _read(
      stockKey,
    )).where((e) => e['pond_id'] == pondId).map(SeedStock.new).toList();
  }

  Future<String> request({
    required FarmChoice farm,
    required HatcherySummary hatchery,
    required Species species,
    required int purchased,
    required int bonus,
    required double? price,
    required String priceUnit,
    required DateTime date,
    required String batch,
    required String key,
  }) async {
    SpeciesPolicy.requireEnabled(species);
    if (purchased <= 0 ||
        bonus < 0 ||
        purchased > 1000000000 ||
        bonus > 1000000000 ||
        (price != null && (!price.isFinite || price < 0 || price > 1000000)) ||
        !['PER_PL', 'PER_1000_PL'].contains(priceUnit) ||
        date.isAfter(DateTime.now()) ||
        date.year < 2015) {
      throw const FormatException(
        'Check the PL quantities, optional price and collection date.',
      );
    }
    if (!demo) {
      return await db.rpc(
            'request_seed_purchase',
            params: {
              'p_farm_id': farm.id,
              'p_hatchery_id': hatchery.id,
              'p_species': speciesCode(species),
              'p_purchased': purchased,
              'p_bonus': bonus,
              'p_unit_price': price,
              'p_pricing_unit': priceUnit,
              'p_purchase_date': seedDate(date),
              'p_batch': batch,
              'p_request_key': key,
            },
          )
          as String;
    }
    final rows = await _read(purchaseKey);
    final payload = <String, dynamic>{
      'farm_id': farm.id,
      'farm_name_snapshot': farm.name,
      'farmer_name_snapshot': 'Demo farmer',
      'hatchery_id': hatchery.id,
      'hatchery_name': hatchery.companyName,
      'species': speciesCode(species),
      'purchased_seed': purchased,
      'bonus_seed': bonus,
      'price_per_seed': price,
      'pricing_unit': priceUnit,
      'purchase_date': seedDate(date),
      'batch_lot': batch.trim(),
      'request_key': key,
    };
    final old = rows.where((e) => e['request_key'] == key).firstOrNull;
    if (old != null) {
      if (payload.entries.any((e) => old[e.key] != e.value)) {
        throw const FormatException(
          'Request already used with different details.',
        );
      }
      return old['id'];
    }
    final id = const Uuid().v4();
    rows.add({...payload, 'id': id, 'status': 'PENDING'});
    await _write(purchaseKey, rows);
    return id;
  }

  Future<void> respond(String id, bool accept, {String? reason}) async {
    if (!demo) {
      await db.rpc(
        'respond_seed_purchase',
        params: {'p_agreement_id': id, 'p_accept': accept, 'p_reason': reason},
      );
      return;
    }
    final rows = await _read(purchaseKey);
    final row = rows.where((e) => e['id'] == id).firstOrNull;
    if (row == null) throw const FormatException('Purchase not found.');
    if (row['status'] == (accept ? 'CONFIRMED' : 'CANCELLED')) return;
    if (row['status'] != 'PENDING') {
      throw const FormatException('Request already resolved.');
    }
    if (!accept && (reason ?? '').trim().isEmpty) {
      throw const FormatException('Give a reason for declining.');
    }
    row['status'] = accept ? 'CONFIRMED' : 'CANCELLED';
    row['response_note'] = reason;
    await _write(purchaseKey, rows);
  }

  Future<void> stock({
    required PondSummary pond,
    SeedPurchase? purchase,
    required String supplier,
    required Species species,
    required int purchased,
    required int bonus,
    required DateTime date,
    required String key,
    SeedStock? correction,
  }) async {
    if (correction == null) SpeciesPolicy.requireEnabled(species);
    if (purchased < 0 ||
        bonus < 0 ||
        purchased + bonus <= 0 ||
        purchased > 1000000000 ||
        bonus > 1000000000 ||
        date.isAfter(DateTime.now()) ||
        date.year < 2015) {
      throw const FormatException('Check the stocking quantity and date.');
    }
    if (!demo) {
      if (correction != null) {
        await db.rpc(
          'correct_pond_stocking',
          params: {
            'p_stocking_id': correction.id,
            'p_purchased': purchased,
            'p_bonus': bonus,
            'p_stocking_date': seedDate(date),
          },
        );
        return;
      }
      await db.rpc(
        'record_pond_stocking',
        params: {
          'p_pond_id': pond.id,
          'p_agreement_id': purchase?.id,
          'p_supplier': supplier,
          'p_species': speciesCode(species),
          'p_purchased': purchased,
          'p_bonus': bonus,
          'p_stocking_date': seedDate(date),
          'p_request_key': key,
        },
      );
      return;
    }
    final rows = await _read(stockKey);
    if (correction != null) {
      final saved = rows.where((e) => e['id'] == correction.id).firstOrNull;
      if (saved == null || saved['pond_id'] != pond.id) {
        throw const FormatException('Stocking record not found for this pond.');
      }
      final created = DateTime.tryParse(saved['created_at'] ?? '');
      if (created == null ||
          !DateTime.now().toUtc().isBefore(
            created.toUtc().add(const Duration(hours: 48)),
          )) {
        throw const FormatException('Stocking is locked after 48 hours.');
      }
      if (saved['seed_agreement_id'] != purchase?.id ||
          saved['species'] != speciesCode(species)) {
        throw const FormatException(
          'Keep the original source and species when correcting stocking.',
        );
      }
      if (purchase != null) {
        final current = (await purchases())
            .where((e) => e.id == purchase.id)
            .firstOrNull;
        if (current == null ||
            current.status != 'CONFIRMED' ||
            current.farmId != pond.farmId ||
            current.needsReconciliation ||
            current.species != species ||
            seedDate(date).compareTo(current.date) < 0) {
          throw const FormatException(
            'Purchase details no longer match this stocking.',
          );
        }
        final availablePurchased =
            current.remainingPurchased + (saved['purchased_pl'] as int);
        final availableBonus =
            current.remainingBonus + (saved['bonus_pl'] as int);
        if (purchased > availablePurchased || bonus > availableBonus) {
          throw const FormatException(
            'Not enough PL remain. Reduce another pond allocation first.',
          );
        }
      }
      saved['purchased_pl'] = purchased;
      saved['bonus_pl'] = bonus;
      saved['stocking_date'] = seedDate(date);
      final ponds = await _read(pondsKey);
      final p = ponds.where((e) => e['id'] == pond.id).firstOrNull;
      if (p == null) throw const FormatException('Pond not found.');
      final pondRows = rows.where((e) => e['pond_id'] == pond.id);
      p['stocking_date'] = seedDate(date);
      p['purchased_pl'] = pondRows.fold<int>(
        0,
        (sum, row) => sum + (row['purchased_pl'] as int),
      );
      p['bonus_pl'] = pondRows.fold<int>(
        0,
        (sum, row) => sum + (row['bonus_pl'] as int),
      );
      await _write(pondsKey, ponds);
      await _write(stockKey, rows);
      return;
    }
    final old = rows.where((e) => e['request_key'] == key).firstOrNull;
    if (old != null) {
      if (old['pond_id'] != pond.id ||
          old['seed_agreement_id'] != purchase?.id ||
          old['purchased_pl'] != purchased ||
          old['bonus_pl'] != bonus ||
          old['stocking_date'] != seedDate(date) ||
          old['species'] != speciesCode(species)) {
        throw const FormatException(
          'Request already used with different details.',
        );
      }
      return;
    }
    if (rows.any((e) => e['pond_id'] == pond.id)) {
      throw const FormatException(
        'This pond is already stocked. It can only be corrected within 48 hours.',
      );
    }
    if (purchase != null) {
      final current = (await purchases())
          .where((e) => e.id == purchase.id)
          .firstOrNull;
      if (current == null ||
          current.status != 'CONFIRMED' ||
          current.farmId != pond.farmId ||
          current.needsReconciliation) {
        throw const FormatException(
          'Choose a confirmed purchase for this farm.',
        );
      }
      if (current.species != species ||
          seedDate(date).compareTo(current.date) < 0) {
        throw const FormatException(
          'Species or date does not match the purchase.',
        );
      }
      if (purchased > current.remainingPurchased ||
          bonus > current.remainingBonus) {
        throw const FormatException('Stocking exceeds the remaining PL.');
      }
    }
    final ponds = await _read(pondsKey);
    final p = ponds.where((e) => e['id'] == pond.id).firstOrNull;
    if (p == null) throw const FormatException('Pond not found.');
    if (p['stocking_date'] != null &&
        ((p['purchased_pl'] as int) + (p['bonus_pl'] as int)) > 0) {
      throw const FormatException(
        'This pond is already stocked. It can only be corrected within 48 hours.',
      );
    }
    rows.add({
      'id': const Uuid().v4(),
      'pond_id': pond.id,
      'pond_name_snapshot': pond.name,
      'seed_agreement_id': purchase?.id,
      'supplier_name':
          purchase?.hatchery ??
          (supplier.trim().isEmpty ? 'Other supplier' : supplier.trim()),
      'source_kind': purchase == null ? 'EXTERNAL' : 'PARTNER',
      'purchased_pl': purchased,
      'bonus_pl': bonus,
      'stocking_date': seedDate(date),
      'species': speciesCode(species),
      'request_key': key,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    p['stocking_date'] ??= seedDate(date);
    p['species'] = speciesCode(species);
    p['purchased_pl'] = (p['purchased_pl'] as int) + purchased;
    p['bonus_pl'] = (p['bonus_pl'] as int) + bonus;
    await _write(pondsKey, ponds);
    await _write(stockKey, rows);
  }
}
