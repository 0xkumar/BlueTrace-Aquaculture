import 'session_provider.dart';
import 'farm_workspace.dart';
import 'dart:async';
import 'dart:convert';

import '../domain/crop_feed_accounting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../config/app_config.dart';
import '../domain/pond_boundary.dart';
import '../domain/pond_location.dart';
import '../domain/pond_measurements.dart';
import '../domain/quick_input.dart';
import '../domain/harvest_revenue.dart';
import '../domain/pond_insights_protocol.dart';
import '../domain/pond_cycle_identity.dart';
import '../domain/crop_name.dart';
import '../domain/smart_water_report.dart';
import '../domain/store_pl_purchase.dart';
import '../models/models.dart';
import 'app_repository.dart';
import 'seed_repository.dart';
import 'store_pl_repository.dart';
import 'pond_preparation_repository.dart';
import 'demo_nursery_commit.dart';

const waterReportOptionalReadingKeys = {
  'potassium',
  'sodium',
  'total_ammonia',
  'un_ionised_ammonia',
  'nitrites',
};

final quickInputRepositoryProvider = Provider((ref) {
  ref.watch(authUserIdProvider);
  return QuickInputRepository(
    farm: ref.watch(activeFarmProvider.future),
    storePl: ref.watch(storePlRepositoryProvider),
  );
});
final quickPondsProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(quickInputRepositoryProvider).ponds(),
);

class QuickPond {
  const QuickPond(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'];
  String get name => data['name'];
  String get farmId => data['farm_id'];
  String get farmName => data['farms']?['name'] ?? 'Your farm';
  int get trayCount => data['check_tray_count'] ?? 0;
  bool get closed => (data['status'] ?? 'ACTIVE') != 'ACTIVE';
  bool get stocked =>
      data['stocking_date'] != null &&
      ((data['purchased_pl'] ?? 0) + (data['bonus_pl'] ?? 0)) > 0;
  bool get active => stocked && !closed;
  bool get supportsPreparation => data['preparation_supported'] == true;
  int get preparationRecordCount =>
      (data['preparation_record_count'] as num?)?.toInt() ?? 0;
  DateTime? get preparationFirstDate =>
      DateTime.tryParse(data['preparation_first_date'] as String? ?? '');
  DateTime? recordFirstDate({required bool preparation}) =>
      preparation && supportsPreparation
      ? preparationFirstDate ?? DateTime(2000)
      : firstRecordDate;
  DateTime? get stockingDate => DateTime.tryParse(data['stocking_date'] ?? '');
  DateTime? get closedAt =>
      DateTime.tryParse(data['closed_at'] ?? '')?.toLocal();

  /// A shifted crop keeps its biological age from the source pond.
  DateTime? get cultureOriginDate =>
      DateTime.tryParse(data['culture_origin_date'] ?? '') ?? stockingDate;

  /// A shifted pond can be fed on the transfer day itself. Older transfers
  /// stored the following day as nursery_effective_date, so use the physical
  /// stocking date for their first record date too.
  DateTime? get firstRecordDate => data['culture_origin_date'] != null
      ? stockingDate
      : DateTime.tryParse(data['nursery_effective_date'] ?? '') ?? stockingDate;
  double? get areaAcres {
    final squareMeters = data['area_square_meters'] as num?;
    return squareMeters == null
        ? null
        : squareMeters.toDouble() / PondBoundary.squareMetersPerAcre;
  }
}

class QuickFeedDay {
  QuickFeedDay(this.rows, [this.details]);
  final List<Map<String, dynamic>> rows;
  final Map<String, dynamic>? details;
  String? get productId => rows.isEmpty ? null : rows.first['feed_product_id'];
  double get total =>
      rows.fold(0, (sum, row) => sum + (row['quantity_kg'] as num).toDouble());
  double? session(int number) =>
      (rows
                  .where((row) => row['session_number'] == number)
                  .firstOrNull?['quantity_kg']
              as num?)
          ?.toDouble();
  String? productLabel(int number) {
    final product = rows
        .where((row) => row['session_number'] == number)
        .firstOrNull?['feed_products'];
    if (product is! Map) return null;
    final brand = (product['brand'] as String? ?? '').trim();
    final name = (product['product_name'] as String? ?? '').trim();
    return [brand, name].where((part) => part.isNotEmpty).join(' · ');
  }

  bool get needsDetailedEditor =>
      rows
              .map((row) => row['inventory_product_id'])
              .whereType<String>()
              .toSet()
              .length >
          1 ||
      rows.map((row) => row['feed_product_id']).toSet().length > 1 ||
      rows.any(
        (row) =>
            row['session_number'] > 4 &&
            !(row['session_number'] == 5 &&
                row['session_label'] == 'Daily balance'),
      );
}

typedef PondSetupCosts = ({
  double? totalPlPriceRupees,
  double? transportationOtherExpensesRupees,
});

class QuickInputRepository {
  QuickInputRepository({
    bool? demo,
    this.client,
    this.farm,
    this.inventoryWrite = false,
    this.storePl,
    DateTime Function()? today,
  }) : demo = demo ?? AppConfig.demoMode,
       _today = today ?? storePlToday;
  final bool demo;
  final Future<FarmChoice?>? farm;
  final bool inventoryWrite;
  final SupabaseClient? client;
  final StorePlRepository? storePl;
  final DateTime Function() _today;
  SupabaseClient get db => client ?? Supabase.instance.client;
  static const pondsKey = 'aqualedger.demo.ponds.v1';
  static const feedKey = 'aqualedger.demo.feed.v1';
  static const feedDetailsKey = 'aqualedger.demo.feed_details.v1';
  static const _plExpenseDescription =
      'Total PL price entered during pond creation';
  static const _plSetupDescription = 'Total PL price for pond setup';
  static const _transportExpenseDescription =
      'Transportation and other expenses entered during pond creation';
  static const _transportSetupDescription =
      'Transportation and other expenses for pond setup';

  static bool _validOptionalRupees(double? amount) =>
      amount == null ||
      (amount.isFinite &&
          amount >= 0 &&
          amount <= 999999999999.99 &&
          ((amount * 100).roundToDouble() - amount * 100).abs() < 0.000001);

  Future<List<Map<String, dynamic>>> _read(String key) async =>
      ((await SharedPreferences.getInstance()).getStringList(key) ?? [])
          .map((raw) => Map<String, dynamic>.from(jsonDecode(raw)))
          .toList();
  Future<void> _write(String key, List<Map<String, dynamic>> rows) async {
    if (!await (await SharedPreferences.getInstance()).setStringList(
      key,
      rows.map(jsonEncode).toList(),
    )) {
      throw const FormatException('Could not save on this device. Try again.');
    }
  }

  Future<List<QuickPond>> ponds() async {
    final selected = farm == null ? null : await farm;
    if (farm != null && selected == null) return [];
    if (demo) await DemoNurseryCommit.recover();
    final preparations = await PondPreparationRepository(
      demo: demo,
      client: client,
    ).summaries();
    if (!demo) {
      var query = db
          .from('ponds')
          .select(
            'id,name,farm_id,farms(name),species,status,stocking_date,closed_at,culture_origin_date,nursery_effective_date,purchased_pl,bonus_pl,check_tray_count,planned_total_seed,planned_stocking_date,hatchery_name,batch_month,area_square_meters',
          );
      if (selected != null) query = query.eq('farm_id', selected.id);
      final rows = await query.order('name');
      return rows
          .map((row) => QuickPond({...row, ...?preparations[row['id']]}))
          .toList();
    }
    final prefs = await SharedPreferences.getInstance();
    return (await _read(pondsKey))
        .where(
          (row) =>
              selected == null ||
              (row['farm_id'] ?? 'demo-farm') == selected.id,
        )
        .map(
          (row) => QuickPond({
            ...row,
            ...?preparations[row['id']],
            'farm_id': row['farm_id'] ?? 'demo-farm',
            'farms': {
              'name':
                  selected?.name ??
                  prefs.getString('aqualedger.demo.farm.v1') ??
                  'Your farm',
            },
          }),
        )
        .toList();
  }

  Future<PondSetupCosts> pondSetupCosts(QuickPond pond) async {
    if (demo) {
      return (
        totalPlPriceRupees: (pond.data['total_pl_price_rupees'] as num?)
            ?.toDouble(),
        transportationOtherExpensesRupees:
            (pond.data['transportation_other_expenses_rupees'] as num?)
                ?.toDouble(),
      );
    }
    final owner = await db
        .from('farms')
        .select('owner_user_id')
        .eq('id', pond.farmId)
        .maybeSingle();
    if (owner?['owner_user_id'] != db.auth.currentUser?.id) {
      return (
        totalPlPriceRupees: null,
        transportationOtherExpensesRupees: null,
      );
    }
    final rows = await db
        .from('manual_expenses')
        .select('category,description,amount,created_at,id')
        .eq('pond_id', pond.id)
        .inFilter('description', [
          _plExpenseDescription,
          _plSetupDescription,
          _transportExpenseDescription,
          _transportSetupDescription,
        ])
        .order('created_at')
        .order('id');
    double? plPrice;
    double? transport;
    for (final row in rows) {
      if (row['category'] == 'PL purchase' &&
          (row['description'] == _plExpenseDescription ||
              row['description'] == _plSetupDescription)) {
        plPrice ??= (row['amount'] as num).toDouble();
      } else if (row['category'] == 'Transportation and other expenses' &&
          (row['description'] == _transportExpenseDescription ||
              row['description'] == _transportSetupDescription)) {
        transport ??= (row['amount'] as num).toDouble();
      }
    }
    return (
      totalPlPriceRupees: plPrice,
      transportationOtherExpensesRupees: transport,
    );
  }

  Future<String> createPond({
    required String id,
    required String farmId,
    required String name,
    Species species = Species.vannamei,
    int? totalSeed,
    DateTime? date,
    int trays = 0,
    String? hatchery,
    PondBoundary? boundary,
    PondBoundary? mapBoundary,
    PondLocation? location,
    String? locationText,
    double? area,
    String areaUnit = 'acre',
    double? depth,
    String depthUnit = 'feet',
    double? totalPlPriceRupees,
    double? transportationOtherExpensesRupees,
  }) async {
    final trimmedLocation = locationText?.trim();
    if (trimmedLocation != null && trimmedLocation.length > 160) {
      throw const FormatException('Location must be 160 characters or fewer.');
    }
    final savedLocation = trimmedLocation == null || trimmedLocation.isEmpty
        ? null
        : trimmedLocation;
    final enteredArea = area == null
        ? null
        : PondMeasurements.parseArea(area.toString());
    final squareMeters = enteredArea == null
        ? boundary?.areaSquareMeters
        : PondMeasurements.squareMeters(enteredArea, areaUnit);
    final depthMeters = depth == null
        ? null
        : PondMeasurements.depthMeters(depth, depthUnit);
    if (squareMeters == null ||
        !squareMeters.isFinite ||
        squareMeters < 1 ||
        squareMeters > 100000000 ||
        (boundary == null && depthMeters == null) ||
        (depthMeters != null &&
            (!depthMeters.isFinite || depthMeters <= 0 || depthMeters > 100))) {
      throw const FormatException('Enter a valid pond size and depth.');
    }
    SpeciesPolicy.requireEnabled(species);
    final hasPlan = totalSeed != null || date != null || hatchery != null;
    if (name.trim().isEmpty ||
        farmId.isEmpty ||
        trays < 0 ||
        trays > 100 ||
        (hasPlan &&
            (totalSeed == null ||
                totalSeed <= 0 ||
                totalSeed > 1000000000 ||
                date == null ||
                date.year < 2015 ||
                seedDate(date).compareTo(seedDate(DateTime.now())) > 0 ||
                trays < 1 ||
                hatchery == null ||
                hatchery.trim().isEmpty ||
                hatchery.trim().length > 120))) {
      throw const FormatException(
        'Complete all pond details with valid values.',
      );
    }
    if (!_validOptionalRupees(totalPlPriceRupees) ||
        !_validOptionalRupees(transportationOtherExpensesRupees)) {
      throw const FormatException(
        'Enter valid non-negative rupee amounts with at most two decimal places.',
      );
    }
    final row = <String, dynamic>{
      'id': id,
      'farm_id': farmId,
      'name': name.trim(),
      'species': speciesCode(species),
      'stocking_date': null,
      'purchased_pl': 0,
      'bonus_pl': 0,
      'check_tray_count': trays,
      'planned_total_seed': totalSeed,
      'planned_stocking_date': date == null ? null : seedDate(date),
      'hatchery_name': hatchery?.trim(),
      'location_text': ?savedLocation,
      if (boundary != null) 'boundary_geojson': boundary.toGeoJson(),
      if (mapBoundary != null) 'map_boundary_geojson': mapBoundary.toGeoJson(),
      if (location != null) ...location.fields,
      if (enteredArea != null) ...{
        'area': enteredArea,
        'area_unit': areaUnit,
        'area_square_meters': squareMeters,
      },
      if (depthMeters != null) ...{
        'depth': depth,
        'depth_unit': depthUnit,
        'depth_meters': depthMeters,
      },
    };
    if (!demo) {
      // A client-generated ID makes a retry safe after a lost network response.
      final existing = await db
          .from('ponds')
          .select(
            [
              'id',
              if (savedLocation != null) 'location_text',
              if (mapBoundary != null) 'map_boundary_geojson',
              if (location != null) ...['pin_latitude', 'pin_longitude'],
            ].join(','),
          )
          .eq('id', id)
          .maybeSingle();
      if (existing == null) {
        final farmPonds = await db
            .from('ponds')
            .select('name,status')
            .eq('farm_id', farmId);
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
            savedLocation != null
                ? 'create_pond_with_location_text'
                : mapBoundary != null
                ? 'create_pond_with_boundary_location'
                : location == null
                ? 'create_pond_with_initial_costs'
                : 'create_pond_with_location',
            params: {
              'p_pond': row,
              'p_total_pl_price': totalPlPriceRupees,
              'p_transportation_other_expenses':
                  transportationOtherExpensesRupees,
            },
          );
        } on PostgrestException catch (error) {
          if (error.code == 'PGRST202') {
            throw const FormatException(
              'Pond creation is unavailable because the app and database are out of sync. Please contact support; your pond was not created.',
            );
          }
          if (error.code == '23505') {
            throw const FormatException(
              'A pond with this name already exists in this farm. Open the existing pond, or choose a different name.',
            );
          }
          rethrow;
        }
      }
      if (existing != null &&
          savedLocation != null &&
          (existing['location_text'] as String?)?.trim() != savedLocation) {
        throw const FormatException(
          'This pond was already saved with another location. Open Edit Pond to change its location.',
        );
      }
      if (existing != null &&
          mapBoundary != null &&
          !mapBoundary.sameOutline(PondBoundary.locationFromRow(existing))) {
        throw const FormatException(
          'This pond was already saved with another boundary. Open Edit Pond to change its location.',
        );
      }
      if (existing != null &&
          location != null &&
          PondLocation.fromRow(existing) != location) {
        throw const FormatException(
          'This pond was already saved with another location. Open Edit Pond to change its location.',
        );
      }
      return id;
    }
    final rows = await _read(pondsKey);
    if (rows.any((row) => row['id'] == id)) return id;
    if (rows.any(
      (row) =>
          row['farm_id'] == farmId &&
          (row['name'] as String).trim().toLowerCase() ==
              name.trim().toLowerCase(),
    )) {
      throw const FormatException(
        'A pond with this name already exists in this farm. Open the existing pond, or choose a different name.',
      );
    }
    rows.add({
      ...row,
      if (mapBoundary != null) ...{
        ...PondLocation(
          mapBoundary.centroid.latitude,
          mapBoundary.centroid.longitude,
        ).fields,
        'map_boundary_updated_at': DateTime.now().toUtc().toIso8601String(),
        'pin_updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      if (location != null)
        'pin_updated_at': DateTime.now().toUtc().toIso8601String(),
      'total_pl_price_rupees': totalPlPriceRupees,
      'transportation_other_expenses_rupees': transportationOtherExpensesRupees,
      'area_square_meters': squareMeters,
      if (boundary != null)
        'location_updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    await _write(pondsKey, rows);
    return id;
  }

  static const cyclesKey = 'aqualedger.demo.pond_crop_cycles.v1';
  static Future<void>? _cycleWrites;

  Future<T> _serializedCycle<T>(Future<T> Function() action) async {
    while (_cycleWrites != null) {
      await _cycleWrites;
    }
    final gate = Completer<void>();
    _cycleWrites = gate.future;
    try {
      return await action();
    } finally {
      _cycleWrites = null;
      gate.complete();
    }
  }

  Future<void> createCycle(
    QuickPond pond, {
    required String requestId,
    required int totalSeed,
    required DateTime stockingDate,
    required DateTime batchMonth,
    String? cropName,
    required int trays,
    required String hatchery,
    required Species species,
    double? previousFeedKg,
    bool? fromStore,
  }) async {
    SpeciesPolicy.requireEnabled(species);
    final crop = cropName == null ? null : CropName.validate(cropName);
    final currentDate = _today();
    if (previousFeedKg != null &&
        (!previousFeedKg.isFinite ||
            previousFeedKg < 0 ||
            previousFeedKg > 999999999.999 ||
            (previousFeedKg * 1000 - (previousFeedKg * 1000).round()).abs() >
                .00001)) {
      throw const FormatException(
        'Enter valid previous feed in kg with up to 3 decimal places.',
      );
    }
    if (requestId.trim().isEmpty ||
        totalSeed <= 0 ||
        totalSeed > 1000000000 ||
        trays < 1 ||
        trays > 100 ||
        stockingDate.year < 2015 ||
        seedDate(stockingDate).compareTo(seedDate(currentDate)) > 0 ||
        batchMonth.year < 2015 ||
        batchMonth.year > currentDate.year + 1 ||
        hatchery.trim().isEmpty ||
        hatchery.trim().length > 120) {
      throw const FormatException(
        'Complete all cycle details with valid values.',
      );
    }
    final batch = seedDate(DateTime(batchMonth.year, batchMonth.month));
    if (!demo) {
      try {
        await db.rpc(
          crop != null
              ? 'start_pond_crop'
              : fromStore == null
              ? 'create_pond_cycle'
              : 'start_pond_cycle',
          params: {
            'p_pond_id': pond.id,
            'p_request_id': requestId,
            'p_total_seed': totalSeed,
            'p_stocking_date': seedDate(stockingDate),
            'p_batch_month': batch,
            'p_crop_name': ?crop,
            'p_check_trays': trays,
            'p_hatchery': hatchery.trim(),
            'p_species': speciesCode(species),
            'p_previous_feed_kg': previousFeedKg,
            if (crop != null)
              'p_from_store': fromStore ?? false
            else
              'p_from_store': ?fromStore,
          },
        );
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST202' || e.code == '42883') {
          throw const FormatException(
            'Starting a cycle requires a database update. Please contact support; your cycle was not created.',
          );
        }
        rethrow;
      }
      return;
    }
    await _serializedCycle(
      () => (storePl ?? StorePlRepository(demo: true, today: _today))
          .demoStocking(
            farm: pond.farmId,
            request: requestId,
            total: totalSeed,
            date: stockingDate,
            fromStore: fromStore ?? false,
            cycleKeys: [pondsKey, SeedRepository.stockKey, cyclesKey],
            create: (allocation) => _createDemoCycle(
              pond,
              requestId: requestId,
              totalSeed: totalSeed,
              stockingDate: stockingDate,
              batch: batch,
              cropName: crop,
              trays: trays,
              hatchery: hatchery,
              species: species,
              previousFeedKg: previousFeedKg,
              fromStore: fromStore ?? false,
              allocation: allocation,
              registeredOn: currentDate,
            ),
          ),
    );
  }

  Future<void> _createDemoCycle(
    QuickPond pond, {
    required String requestId,
    required int totalSeed,
    required DateTime stockingDate,
    required String batch,
    required String? cropName,
    required int trays,
    required String hatchery,
    required Species species,
    required double? previousFeedKg,
    required bool fromStore,
    required ({int purchased, int bonus, String landedCost}) allocation,
    required DateTime registeredOn,
  }) async {
    final rows = await _read(pondsKey);
    final current = rows.where((p) => p['id'] == pond.id).firstOrNull;
    if (current == null) throw const FormatException('Pond not found.');
    if ((current['farm_id'] ?? 'demo-farm') != pond.farmId) {
      throw const FormatException('The pond does not belong to this farm.');
    }
    final cycles = await _read(cyclesKey);
    final payload = <String, dynamic>{
      'id': requestId,
      'pond_id': pond.id,
      'species': speciesCode(species),
      'stocking_date': seedDate(stockingDate),
      'batch_month': batch,
      'crop_name': ?cropName,
      'check_tray_count': trays,
      'hatchery_name': hatchery.trim(),
      'total_seed': totalSeed,
      'previous_feed_kg': previousFeedKg,
      'from_store': fromStore,
    };
    final existing = cycles.where((c) => c['id'] == requestId).firstOrNull;
    if (existing != null) {
      if (payload.entries.any(
        (e) =>
            (e.key == 'from_store'
                ? existing[e.key] ?? false
                : existing[e.key]) !=
            e.value,
      )) {
        throw const FormatException(
          'Request already used with different details.',
        );
      }
      return;
    }
    if (PondInsightsProtocol.requiresPreviousFeed(stockingDate, registeredOn) &&
        previousFeedKg == null) {
      throw const FormatException(
        'Enter previous total feed for the running crop (zero if none).',
      );
    }
    final saved = QuickPond(current);
    if (saved.active) {
      throw const FormatException('This pond already has a running cycle.');
    }
    if (saved.closedAt != null &&
        seedDate(
              stockingDate,
            ).compareTo(seedDate(storePlToday(now: saved.closedAt!))) <=
            0) {
      throw const FormatException(
        'Stocking date must be after the previous cycle closed.',
      );
    }
    // Capture legacy crops before replacing the pond's current-cycle summary.
    if (saved.stocked &&
        !cycles.any(
          (c) =>
              c['pond_id'] == pond.id &&
              c['stocking_date'] == current['stocking_date'],
        )) {
      cycles.add({
        'id': 'legacy-${pond.id}',
        'pond_id': pond.id,
        'stocking_date': current['stocking_date'],
        'closed_at': current['closed_at'],
        'culture_origin_date': current['culture_origin_date'],
        'total_pl_price_rupees': current['total_pl_price_rupees'],
        'transportation_other_expenses_rupees':
            current['transportation_other_expenses_rupees'],
        'species': current['species'],
        'hatchery_name': current['hatchery_name'],
        'batch_month': current['batch_month'],
        'crop_name': current['crop_name'],
        'total_seed':
            (current['purchased_pl'] ?? 0) + (current['bonus_pl'] ?? 0),
      });
    }
    for (final previous in cycles.where(
      (c) =>
          c['pond_id'] == pond.id &&
          c['stocking_date'] == current['stocking_date'],
    )) {
      previous['total_pl_price_rupees'] = current['total_pl_price_rupees'];
      previous['transportation_other_expenses_rupees'] =
          current['transportation_other_expenses_rupees'];
      previous['culture_origin_date'] = current['culture_origin_date'];
    }
    final registered = DateTime(
      registeredOn.year,
      registeredOn.month,
      registeredOn.day,
    );
    final registration = PondInsightsProtocol.registration(
      stockingDate,
      registered,
    );
    final registrationFields = {
      'registered_on': seedDate(registered),
      'registration_kind': registration == PondCycleRegistration.sameDay
          ? 'SAME_DAY'
          : 'EXISTING_CROP',
      'previous_feed_kg': previousFeedKg,
      'previous_feed_through': previousFeedKg == null
          ? null
          : seedDate(registered.subtract(const Duration(days: 1))),
    };
    cycles.add({
      ...payload,
      ...registrationFields,
      'cycle_number': nextDemoPondCycleNumber(cycles, pond.id),
      'closed_at': null,
      if (fromStore) ...{
        'total_pl_price_rupees': double.parse(allocation.landedCost),
        'transportation_other_expenses_rupees': 0.0,
      },
    });
    current.addAll({
      ...registrationFields,
      'status': 'ACTIVE',
      'closed_at': null,
      'stocking_date': seedDate(stockingDate),
      'culture_origin_date': null,
      'nursery_effective_date': null,
      'species': speciesCode(species),
      'purchased_pl': allocation.purchased,
      'bonus_pl': allocation.bonus,
      'planned_total_seed': totalSeed,
      'planned_stocking_date': seedDate(stockingDate),
      'check_tray_count': trays,
      'hatchery_name': hatchery.trim(),
      'batch_month': batch,
      'crop_name': cropName,
      'current_crop_id': requestId,
    });
    if (saved.closed) {
      current.remove('total_pl_price_rupees');
      current.remove('transportation_other_expenses_rupees');
    }
    if (fromStore) {
      // All purchased and bonus PL share the invoice and transportation cost.
      // Economics reads this as one PL expense, with transport already included.
      current['total_pl_price_rupees'] = double.parse(allocation.landedCost);
      current['transportation_other_expenses_rupees'] = 0.0;
    }
    final stocks = await _read(SeedRepository.stockKey);
    stocks.add({
      'id': requestId,
      'crop_id': requestId,
      'pond_id': pond.id,
      'pond_name_snapshot': saved.name,
      'species': speciesCode(species),
      'stocking_date': seedDate(stockingDate),
      'supplier_name': hatchery.trim(),
      'source_kind': 'EXTERNAL',
      'purchased_pl': allocation.purchased,
      'bonus_pl': allocation.bonus,
      'request_key': requestId,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    await _write(pondsKey, rows);
    await _write(SeedRepository.stockKey, stocks);
    await _write(cyclesKey, cycles);
  }

  Future<void> startCycle(
    QuickPond pond, {
    double? totalPlPriceRupees,
    double? transportationOtherExpensesRupees,
  }) async {
    if (!pond.active && pond.data['species'] == 'TIGER') {
      SpeciesPolicy.requireEnabled(Species.tiger);
    }
    if (!_validOptionalRupees(totalPlPriceRupees) ||
        !_validOptionalRupees(transportationOtherExpensesRupees)) {
      throw const FormatException(
        'Enter valid non-negative rupee amounts with at most two decimal places.',
      );
    }
    if (!demo) {
      try {
        await db.rpc(
          'start_quick_cycle_with_costs',
          params: {
            'p_pond_id': pond.id,
            'p_total_pl_price': totalPlPriceRupees,
            'p_transportation_other_expenses':
                transportationOtherExpensesRupees,
          },
        );
      } on PostgrestException catch (error) {
        if (error.code == 'PGRST202') {
          if (totalPlPriceRupees == null &&
              transportationOtherExpensesRupees == null) {
            await db.rpc('start_quick_cycle', params: {'p_pond_id': pond.id});
            return;
          }
          throw const FormatException(
            'Saving setup costs at cycle start requires a database update. Please contact support; your costs and cycle were not saved.',
          );
        }
        rethrow;
      }
      return;
    }
    final current = (await ponds()).firstWhere((p) => p.id == pond.id);
    if (current.active) return;
    if (current.closed || current.data['planned_total_seed'] == null) {
      throw const FormatException(
        'Complete the pond setup before starting a cycle.',
      );
    }
    final summary = (await DemoAppRepository().farmerPonds()).firstWhere(
      (p) => p.id == pond.id,
    );
    await SeedRepository(demo: true).stock(
      pond: summary,
      supplier: current.data['hatchery_name'],
      species: summary.species,
      purchased: current.data['planned_total_seed'],
      bonus: 0,
      date: DateTime.parse(current.data['planned_stocking_date']),
      key: pond.id,
    );
    if (totalPlPriceRupees != null ||
        transportationOtherExpensesRupees != null) {
      final rows = await _read(pondsKey);
      final row = rows.firstWhere((row) => row['id'] == pond.id);
      if (totalPlPriceRupees != null) {
        row['total_pl_price_rupees'] = totalPlPriceRupees;
      }
      if (transportationOtherExpensesRupees != null) {
        row['transportation_other_expenses_rupees'] =
            transportationOtherExpensesRupees;
      }
      await _write(pondsKey, rows);
    }
  }

  Future<String> currentFeedCropId(String pondId) async {
    if (demo) {
      final pond = (await _read(
        pondsKey,
      )).firstWhere((row) => row['id'] == pondId);
      final cycle = (await _read(cyclesKey))
          .where(
            (row) =>
                row['pond_id'] == pondId &&
                row['closed_at'] == null &&
                row['stocking_date'] == pond['stocking_date'],
          )
          .lastOrNull;
      if (pond['current_crop_id'] == null && cycle != null) {
        return cycle['id'] as String;
      }
      return demoCropId(pond);
    }
    final crop = await db
        .from('pond_crop_cycles')
        .select('id')
        .eq('pond_id', pondId)
        .isFilter('closed_at', null)
        .maybeSingle();
    if (crop == null) {
      throw const FormatException('Start an active pond cycle first.');
    }
    return crop['id'] as String;
  }

  Future<QuickFeedDay> feedDay(String pondId, DateTime date) async {
    final cropId = await currentFeedCropId(pondId);
    final rows = demo
        ? (await _read(feedKey))
              .where(
                (row) =>
                    row['pond_id'] == pondId &&
                    (row['crop_id'] == null || row['crop_id'] == cropId) &&
                    row['feed_date'] == seedDate(date),
              )
              .toList()
        : await db
              .from('pond_feed_entries')
              .select(
                'session_number,session_label,feed_product_id,inventory_product_id,quantity_kg,created_at,feed_products(brand,product_name,stage)',
              )
              .eq('pond_id', pondId)
              .eq('crop_id', cropId)
              .eq('feed_date', seedDate(date))
              .order('session_number');
    final details = demo
        ? (await _read(feedDetailsKey))
              .where(
                (row) =>
                    row['pond_id'] == pondId &&
                    (row['crop_id'] == null || row['crop_id'] == cropId) &&
                    row['feed_date'] == seedDate(date),
              )
              .firstOrNull
        : await db
              .from('pond_feed_day_details')
              .select('feeding_time,fasting,notes')
              .eq('pond_id', pondId)
              .eq('crop_id', cropId)
              .eq('feed_date', seedDate(date))
              .maybeSingle();
    return QuickFeedDay(rows, details);
  }

  Future<void> saveFeedDetails({
    required String pondId,
    required DateTime date,
    required String feedingTime,
    required bool fasting,
    required String notes,
  }) async {
    if (notes.length > 200 ||
        !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(feedingTime)) {
      throw const FormatException('Check feeding time and notes.');
    }
    final cropId = await currentFeedCropId(pondId);
    final row = {
      'pond_id': pondId,
      'crop_id': cropId,
      'feed_date': seedDate(date),
      'feeding_time': feedingTime,
      'fasting': fasting,
      'notes': notes.trim(),
    };
    if (!demo) {
      await db.from('pond_feed_day_details').upsert({
        ...row,
        'entered_by': db.auth.currentUser!.id,
      }, onConflict: 'pond_id,crop_id,feed_date');
      return;
    }
    final pond = (await ponds()).firstWhere((p) => p.id == pondId);
    if (!pond.active ||
        date.isBefore(pond.firstRecordDate!) ||
        seedDate(date).compareTo(seedDate(DateTime.now())) > 0) {
      throw const FormatException(
        'Choose a feeding date during an active cycle.',
      );
    }
    final rows = await _read(feedDetailsKey);
    rows.removeWhere(
      (existing) =>
          existing['pond_id'] == pondId &&
          (existing['crop_id'] == null || existing['crop_id'] == cropId) &&
          existing['feed_date'] == seedDate(date),
    );
    rows.add(row);
    await _write(feedDetailsKey, rows);
  }

  Future<void> saveFeedRecord({
    required String pondId,
    required DateTime date,
    required String? productId,
    required List<double?> sessions,
    required double total,
    required String feedingTime,
    required bool fasting,
    required String notes,
  }) async {
    if (notes.length > 200 ||
        !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(feedingTime)) {
      throw const FormatException('Check feeding time and notes.');
    }
    if (!fasting) dailyFeedQuantities(sessions, total);
    if (!fasting && productId == null) {
      throw const FormatException('Select a feed product.');
    }
    if (!demo) {
      try {
        await db.rpc(
          'save_daily_feed_record',
          params: {
            'p_pond_id': pondId,
            'p_feed_date': seedDate(date),
            'p_feed_product_id': productId,
            'p_sessions': fasting
                ? [0, 0, 0, 0]
                : sessions.map((v) => v ?? 0).toList(),
            'p_total': fasting ? 0 : total,
            'p_feeding_time': feedingTime,
            'p_fasting': fasting,
            'p_notes': notes.trim(),
          },
        );
      } on PostgrestException catch (error) {
        if (error.code == 'PGRST202') {
          throw const FormatException(
            'Feed was not saved. The feed service needs an update. Please contact support and try again later.',
          );
        }
        rethrow;
      }
      return;
    }
    if (!fasting) {
      await saveFeedDay(
        pondId: pondId,
        date: date,
        productId: productId!,
        sessions: sessions,
        total: total,
      );
    }
    await saveFeedDetails(
      pondId: pondId,
      date: date,
      feedingTime: feedingTime,
      fasting: fasting,
      notes: notes,
    );
  }

  Future<void> saveFeedDay({
    required String pondId,
    required DateTime date,
    required String productId,
    required List<double?> sessions,
    required double total,
  }) async {
    final quantities = dailyFeedQuantities(sessions, total);
    if (!demo) {
      await db.rpc(
        'record_daily_feed',
        params: {
          'p_pond_id': pondId,
          'p_feed_date': seedDate(date),
          'p_feed_product_id': productId,
          'p_sessions': sessions.map((v) => v ?? 0).toList(),
          'p_total': total,
        },
      );
      return;
    }
    final pond = (await ponds()).firstWhere((p) => p.id == pondId);
    if (!pond.active ||
        date.isBefore(pond.firstRecordDate!) ||
        seedDate(date).compareTo(seedDate(DateTime.now())) > 0) {
      throw const FormatException(
        'Choose a feeding date during an active cycle.',
      );
    }
    final cropId = await currentFeedCropId(pondId);
    final rows = await _read(feedKey);
    final previous = rows
        .where(
          (row) =>
              row['pond_id'] == pondId &&
              (row['crop_id'] == null || row['crop_id'] == cropId) &&
              row['feed_date'] == seedDate(date),
        )
        .toList();
    final day = QuickFeedDay(previous);
    if (!inventoryWrite &&
        previous.any((r) => r['inventory_product_id'] != null)) {
      throw const FormatException(
        'Edit feed from Store through Quick Input to keep stock and costs correct.',
      );
    }
    if (day.needsDetailedEditor) {
      throw const FormatException('This day cannot be changed in Quick Input.');
    }
    rows.removeWhere(
      (row) =>
          row['pond_id'] == pondId &&
          (row['crop_id'] == null || row['crop_id'] == cropId) &&
          row['feed_date'] == seedDate(date),
    );
    for (var i = 0; i < quantities.length; i++) {
      if (quantities[i] <= 0) continue;
      final old = previous
          .where((row) => row['session_number'] == i + 1)
          .firstOrNull;
      rows.add({
        'pond_id': pondId,
        'crop_id': cropId,
        'feed_date': seedDate(date),
        'session_number': i + 1,
        'session_label': i == 4 ? 'Daily balance' : 'Feed ${i + 1}',
        'feed_product_id': productId,
        'quantity_kg': quantities[i],
        'created_at':
            old?['created_at'] ?? DateTime.now().toUtc().toIso8601String(),
        'idempotency_key': old?['idempotency_key'] ?? const Uuid().v4(),
      });
    }
    await _write(feedKey, rows);
  }

  Future<void> saveTrays({
    required String id,
    required QuickPond pond,
    required DateTime feedingAt,
    required DateTime checkingAt,
    required List<TrayReading> readings,
  }) async {
    if (!pond.active ||
        pond.trayCount < 1 ||
        readings.length != pond.trayCount ||
        !checkingAt.isAfter(feedingAt) ||
        feedingAt.isBefore(pond.firstRecordDate!) ||
        checkingAt.isAfter(DateTime.now())) {
      throw const FormatException(
        'Record every tray and check the feeding and checking times.',
      );
    }
    await _insert('pond_tray_checks', {
      'id': id,
      'pond_id': pond.id,
      'feeding_at': feedingAt.toUtc().toIso8601String(),
      'checking_at': checkingAt.toUtc().toIso8601String(),
      'readings': readings.map((r) => r.code).toList(),
    });
  }

  Future<void> saveWater({
    required String id,
    required QuickPond pond,
    required DateTime date,
    required Map<String, double> readings,
    double? waterDepthFeet,
    double? pondAreaAcres,
    required String notes,
    Map<String, double> contextReadings = const {},
    AmmoniaBasis ammoniaBasis = AmmoniaBasis.unknown,
    NitriteBasis nitriteBasis = NitriteBasis.unknown,
    bool shrimpDistress = false,
    Map<String, dynamic>? original,
  }) async {
    const keys = [
      'ph',
      'salinity',
      'total_alkalinity',
      'bicarbonates',
      'calcium',
      'magnesium',
      'total_hardness',
      'potassium',
      'sodium',
      'total_ammonia',
      'un_ionised_ammonia',
      'nitrites',
    ];
    const contextRanges = <String, (double, double)>{
      'dissolved_oxygen': (0, 30),
      'temperature': (0, 60),
      'chloride': (0, 100000),
      'ph_morning': (0, 14),
      'ph_evening': (0, 14),
    };
    if (contextReadings.entries.any((entry) {
      final range = contextRanges[entry.key];
      return range == null ||
          !entry.value.isFinite ||
          entry.value < range.$1 ||
          entry.value > range.$2;
    })) {
      throw const FormatException(
        'Check the optional pond condition readings.',
      );
    }
    final simplified = readings.containsKey('carbonates');
    final allowedKeys = {...keys, 'carbonates', 'ionised_ammonia'};
    final areaAcres = pond.areaAcres ?? pondAreaAcres;
    final cultureOriginDate = pond.cultureOriginDate;
    final firstRecordDate = pond.recordFirstDate(preparation: true);
    if ((!pond.active && !pond.supportsPreparation) ||
        readings.keys.any((key) => !allowedKeys.contains(key)) ||
        readings.values.any((value) => !value.isFinite || value < 0) ||
        (!simplified && !readings.containsKey('ionised_ammonia')) ||
        !keys
            .where((key) => !waterReportOptionalReadingKeys.contains(key))
            .every(
              (key) =>
                  readings[key] != null &&
                  readings[key]!.isFinite &&
                  readings[key]! >= 0,
            ) ||
        readings['ph']! > 14 ||
        readings['salinity']! > 100 ||
        [
          if (readings['ionised_ammonia'] != null) readings['ionised_ammonia']!,
          ?readings['un_ionised_ammonia'],
          ?readings['nitrites'],
        ].any((value) => value >= 100000000) ||
        (!simplified && (waterDepthFeet == null || areaAcres == null)) ||
        (waterDepthFeet != null &&
            (!waterDepthFeet.isFinite ||
                waterDepthFeet < 0.01 ||
                waterDepthFeet > 100)) ||
        (areaAcres != null &&
            (!areaAcres.isFinite || areaAcres < 0.0001 || areaAcres > 25000)) ||
        (!pond.supportsPreparation && cultureOriginDate == null) ||
        firstRecordDate == null ||
        date.isBefore(firstRecordDate) ||
        (!pond.supportsPreparation &&
            cultureOriginDate != null &&
            daysOfCulture(date, cultureOriginDate) < 0)) {
      throw const FormatException('Check all water report values.');
    }
    // These three database columns store four decimal places. Reject finer
    // input rather than silently rounding across a report screening threshold.
    for (final key in ['ionised_ammonia', 'un_ionised_ammonia', 'nitrites']) {
      if (readings[key] == null) continue;
      final scaled = readings[key]! * 10000;
      if ((scaled - scaled.roundToDouble()).abs() > 0.000001) {
        throw const FormatException(
          'Use at most four decimal places for ionised ammonia, un-ionised ammonia and nitrite when saving.',
        );
      }
    }
    final record = <String, dynamic>{
      'id': id,
      'pond_id': pond.id,
      'report_date': seedDate(date),
      'days_of_culture':
          !pond.active ||
              pond.stockingDate == null ||
              date.isBefore(pond.stockingDate!)
          ? null
          : daysOfCulture(date, cultureOriginDate!),
      'pond_area_acres': areaAcres,
      'water_depth_feet': waterDepthFeet,
      for (final key in waterReportOptionalReadingKeys) key: readings[key],
      ...readings,
      ...contextReadings,
      'ammonia_basis': ammoniaBasis.name,
      'nitrite_basis': nitriteBasis.name,
      'shrimp_distress': shrimpDistress,
      'notes': notes.trim(),
    };
    if (original == null && !demo) {
      await _insert('pond_water_reports', record);
    } else if (demo) {
      await _saveDailyLabDemo(
        'pond_water_reports',
        pond,
        date,
        record,
        original,
      );
    } else {
      await _updateDailyLabLive('water', pond, record, original!);
    }
  }

  Future<void> saveVibrio({
    required String id,
    required QuickPond pond,
    required DateTime date,
    required double yellowColonies,
    required double greenColonies,
    double? totalBacteriaCount,
    required String notes,
    Map<String, dynamic>? original,
  }) async {
    if ([yellowColonies, greenColonies, ?totalBacteriaCount].any(
          (value) =>
              !value.isFinite ||
              value < 0 ||
              value >= 1000000000000 ||
              value != double.parse(value.toStringAsFixed(2)),
        ) ||
        notes.trim().length > 200) {
      throw const FormatException(
        'Enter valid colony counts with at most two decimal places.',
      );
    }
    final record = <String, dynamic>{
      'id': id,
      'pond_id': pond.id,
      'report_date': seedDate(date),
      'yellow_colonies': yellowColonies,
      'green_colonies': greenColonies,
      'total_bacteria_count': totalBacteriaCount,
      'notes': notes.trim(),
    };
    if (original == null && !demo) {
      await _insert('pond_vibrio_reports', record);
    } else if (demo) {
      await _saveDailyLabDemo(
        'pond_vibrio_reports',
        pond,
        date,
        record,
        original,
      );
    } else {
      await _updateDailyLabLive('microbiology', pond, record, original!);
    }
  }

  Future<void> _updateDailyLabLive(
    String kind,
    QuickPond pond,
    Map<String, dynamic> record,
    Map<String, dynamic> original,
  ) async {
    try {
      await db.rpc(
        'update_daily_report_observation',
        params: {
          'p_kind': kind,
          'p_pond': pond.id,
          'p_entry': {
            ...record,
            if (kind == 'water') 'update_water_notes': true,
            'expected_revision': original['updated_at'],
          },
        },
      );
    } on PostgrestException catch (e) {
      if (['PGRST202', 'PGRST204', '42703'].contains(e.code)) {
        throw const FormatException(
          'Report editing needs the latest database update. Apply the combined update and retry.',
        );
      }
      rethrow;
    }
  }

  Future<void> _saveDailyLabDemo(
    String table,
    QuickPond pond,
    DateTime date,
    Map<String, dynamic> record,
    Map<String, dynamic>? original,
  ) => _serializedCycle(() async {
    final (current, cropId) = await _editablePreparationPond(pond, date);
    final key = 'aqualedger.demo.$table.v1';
    final rows = await _read(key);
    final id = record['id'];
    final old = rows.where((r) => r['id'] == id).firstOrNull;
    if (old?['deleted'] == true) {
      throw const FormatException(
        'This report was deleted elsewhere. Reload before adding it.',
      );
    }
    if (old != null &&
        (old['pond_id'] != pond.id ||
            old['crop_id'] != null && old['crop_id'] != cropId)) {
      throw const FormatException(
        'This report belongs to another pond or cycle.',
      );
    }
    if (old == null && original != null ||
        old != null &&
            (original == null &&
                    !record.entries.every((e) => old[e.key] == e.value) ||
                original != null &&
                    old['updated_at'] != original['updated_at'])) {
      throw const FormatException(
        'This report changed elsewhere. Reload before editing it.',
      );
    }
    if (rows.any(
      (r) =>
          r['pond_id'] == pond.id &&
          r['deleted'] != true &&
          r['report_date'] == record['report_date'] &&
          r['id'] != id,
    )) {
      throw const FormatException(
        'Only one report of this type per pond per day. Edit the saved report for this date.',
      );
    }
    if (old != null && original == null) return;
    var timestamp = DateTime.now().toUtc();
    final previous = DateTime.tryParse(old?['updated_at']?.toString() ?? '');
    if (previous != null && !timestamp.isAfter(previous)) {
      timestamp = previous.add(const Duration(microseconds: 1));
    }
    final visibleChanges = old == null
        ? record
        : <String, dynamic>{
            'id': id,
            'pond_id': pond.id,
            'report_date': record['report_date'],
            if (table == 'pond_water_reports')
              for (final key in [
                'ph',
                'salinity',
                'carbonates',
                'bicarbonates',
                'total_alkalinity',
                'calcium',
                'magnesium',
                'total_hardness',
                'potassium',
                'sodium',
                'total_ammonia',
                'un_ionised_ammonia',
                'nitrites',
                'notes',
              ])
                key: record[key],
            if (table == 'pond_vibrio_reports') ...{
              'yellow_colonies': record['yellow_colonies'],
              'green_colonies': record['green_colonies'],
            },
          };
    final saved = <String, dynamic>{
      ...?old,
      ...visibleChanges,
      'pond_id': current.id,
      'crop_id': cropId,
      if (current.supportsPreparation &&
          (!current.active || date.isBefore(current.stockingDate!)))
        'preparation_id': await PondPreparationRepository.ensureDemo(
          await SharedPreferences.getInstance(),
          pondId: current.id,
          cropId: cropId,
        ),
      'created_at': old?['created_at'] ?? timestamp.toIso8601String(),
      'updated_at': timestamp.toIso8601String(),
      if (table == 'pond_vibrio_reports')
        'total_vibrio_count':
            (record['yellow_colonies'] as num) +
            (record['green_colonies'] as num),
    };
    if (old != null) rows.remove(old);
    rows.add(saved);
    await _write(key, rows);
  });

  Future<void> deleteDailyLabReport(
    QuickPond pond,
    String kind,
    Map<String, dynamic> original,
  ) async {
    final table = switch (kind) {
      'water' => 'pond_water_reports',
      'microbiology' => 'pond_vibrio_reports',
      _ => throw const FormatException('Unknown report type.'),
    };
    if (!demo) {
      try {
        await db.rpc(
          'delete_daily_report_observation',
          params: {
            'p_pond': pond.id,
            'p_kind': kind,
            'p_entry': original['id'],
            'p_expected_revision': original['updated_at'],
          },
        );
        return;
      } on PostgrestException catch (e) {
        if (['PGRST202', 'PGRST204', '42703'].contains(e.code)) {
          throw const FormatException(
            'Report deletion needs the latest database update. Apply the combined update and retry.',
          );
        }
        rethrow;
      }
    }
    await _serializedCycle(() async {
      final (current, cropId) = await _editablePreparationPond(
        pond,
        DateTime.parse(original['report_date'] as String),
      );
      final rows = await _read('aqualedger.demo.$table.v1');
      final old = rows.where((r) => r['id'] == original['id']).firstOrNull;
      if (old == null || old['deleted'] == true) return;
      if (old['pond_id'] != current.id ||
          old['crop_id'] != null && old['crop_id'] != cropId ||
          old['updated_at'] != original['updated_at']) {
        throw const FormatException(
          'This report changed elsewhere. Reload before deleting it.',
        );
      }
      old['deleted'] = true;
      await _write('aqualedger.demo.$table.v1', rows);
    });
  }

  static const harvestKey = 'aqualedger.demo.pond_harvest_records.v1';

  Future<Map<String, dynamic>> saveHarvest({
    required String id,
    required QuickPond pond,
    required DateTime date,
    required bool partial,
    required double weight,
    required double count,
    required double? pricePerKg,
    required String? buyer,
    required String notes,
    Map<String, dynamic>? original,
  }) async {
    if (!weight.isFinite ||
        weight <= 0 ||
        weight > 999999999.999 ||
        weight != double.parse(weight.toStringAsFixed(3)) ||
        !count.isFinite ||
        count <= 0 ||
        count > 99999999.99 ||
        count != double.parse(count.toStringAsFixed(2)) ||
        (pricePerKg == null && original == null) ||
        (pricePerKg != null &&
            (!pricePerKg.isFinite ||
                pricePerKg <= 0 ||
                pricePerKg > 9999999999.99 ||
                pricePerKg != double.parse(pricePerKg.toStringAsFixed(2))))) {
      throw const FormatException(
        'Enter a positive harvest weight, count, and price per kg.',
      );
    }
    if (pricePerKg != null &&
        harvestRevenueRupees(weight, pricePerKg) == null) {
      throw const FormatException(
        'Harvest total is too large. Check weight and price.',
      );
    }
    if ((buyer?.trim().length ?? 0) > 120) {
      throw const FormatException('Buyer name is too long.');
    }
    final entry = <String, dynamic>{
      'id': id,
      'harvest_date': seedDate(date),
      'is_partial': partial,
      'weight_kg': weight,
      'count_per_kg': count,
      'price_per_kg': pricePerKg,
      'buyer_name': buyer?.trim(),
      'notes': notes.trim(),
      'expected_revision': original?['updated_at'],
    };
    if (!demo) {
      try {
        final result = await db.rpc(
          'save_harvest_observation',
          params: {'p_pond': pond.id, 'p_entry': entry},
        );
        return Map<String, dynamic>.from(result as Map);
      } on PostgrestException catch (e) {
        if (['PGRST202', 'PGRST204', '42703'].contains(e.code)) {
          throw const FormatException(
            'Harvest needs the latest database update. Apply the observation update and retry.',
          );
        }
        rethrow;
      }
    }
    return _serializedCycle(() async {
      final (current, cropId) = await _editableHarvestPond(pond, date);
      final rows = await _read(harvestKey);
      final old = rows.where((row) => row['id'] == id).firstOrNull;
      if (old?['deleted'] == true) {
        throw const FormatException(
          'This harvest was deleted elsewhere. Reload before adding a new record.',
        );
      }
      if (old != null) {
        _checkHarvestOwnership(old, current, cropId);
        if (original == null &&
            old['harvest_date'] == seedDate(date) &&
            old['is_partial'] == partial &&
            old['weight_kg'] == weight &&
            old['count_per_kg'] == count &&
            old['price_per_kg'] == pricePerKg &&
            old['buyer_name'] == buyer?.trim() &&
            old['notes'] == notes.trim()) {
          return {...old, '_can_view_financials': true};
        }
        if (original == null || !_sameHarvestRevision(old, original)) {
          throw const FormatException(
            'This harvest changed elsewhere. Reload before editing it.',
          );
        }
      } else if (original != null) {
        throw const FormatException(
          'This harvest was removed elsewhere. Reload before adding a new record.',
        );
      }
      if ((old == null || old['harvest_date'] != seedDate(date)) &&
          rows.any(
            (row) =>
                row['id'] != id &&
                row['deleted'] != true &&
                row['pond_id'] == pond.id &&
                row['harvest_date'] == seedDate(date),
          )) {
        throw const FormatException(
          'Only one harvest per pond per day. Edit the saved harvest for this date.',
        );
      }
      final financialAccess = original?['_can_view_financials'] != false;
      if (old != null &&
          !financialAccess &&
          (pricePerKg != null || buyer != null)) {
        throw const FormatException(
          'Financial access is required to change saved harvest prices or buyer details.',
        );
      }
      final price = pricePerKg ?? (old?['price_per_kg'] as num?)?.toDouble();
      if (price != null && harvestRevenueRupees(weight, price) == null) {
        throw const FormatException(
          'Harvest total is too large. Check weight and price.',
        );
      }
      var timestamp = DateTime.now().toUtc();
      final previous = DateTime.tryParse(old?['updated_at']?.toString() ?? '');
      if (previous != null && !timestamp.isAfter(previous)) {
        timestamp = previous.add(const Duration(microseconds: 1));
      }
      final record = <String, dynamic>{
        ...?old,
        'id': id,
        'pond_id': current.id,
        'crop_id': cropId,
        'harvest_date': seedDate(date),
        'is_partial': partial,
        'weight_kg': weight,
        'count_per_kg': count,
        'price_per_kg': price,
        'total_price': harvestRevenueRupees(weight, price),
        'buyer_name': buyer?.trim() ?? old?['buyer_name'] ?? '',
        'notes': notes.trim(),
        'created_at': old?['created_at'] ?? timestamp.toIso8601String(),
        'updated_at': timestamp.toIso8601String(),
      };
      if (old != null) rows.remove(old);
      rows.add(record);
      await _write(harvestKey, rows);
      return financialAccess
          ? {...record, '_can_view_financials': true}
          : {
              for (final e in record.entries)
                if (![
                  'price_per_kg',
                  'total_price',
                  'buyer_name',
                ].contains(e.key))
                  e.key: e.value,
              '_can_view_financials': false,
            };
    });
  }

  Future<void> deleteHarvest(
    QuickPond pond,
    Map<String, dynamic> original,
  ) async {
    if (original['source'] == 'DEAL_FINALIZATION') {
      throw const FormatException(
        'Buyer-finalized harvests are managed through their buyer deal.',
      );
    }
    if (!demo) {
      try {
        await db.rpc(
          'delete_harvest_observation',
          params: {
            'p_pond': pond.id,
            'p_entry': original['id'],
            'p_expected_revision': original['updated_at'],
          },
        );
        return;
      } on PostgrestException catch (e) {
        if (['PGRST202', 'PGRST204', '42703'].contains(e.code)) {
          throw const FormatException(
            'Harvest needs the latest database update. Apply the observation update and retry.',
          );
        }
        rethrow;
      }
    }
    await _serializedCycle(() async {
      final (current, cropId) = await _editableHarvestPond(
        pond,
        DateTime.parse(original['harvest_date'] as String),
      );
      final rows = await _read(harvestKey);
      final old = rows.where((r) => r['id'] == original['id']).firstOrNull;
      if (old == null) return;
      _checkHarvestOwnership(old, current, cropId);
      if (old['deleted'] == true) return;
      if (!_sameHarvestRevision(old, original)) {
        throw const FormatException(
          'This harvest changed elsewhere. Reload before deleting it.',
        );
      }
      old['deleted'] = true;
      await _write(harvestKey, rows);
    });
  }

  bool _sameHarvestRevision(
    Map<String, dynamic> saved,
    Map<String, dynamic> expected,
  ) =>
      saved['updated_at'] == expected['updated_at'] &&
      saved['harvest_date'] == expected['harvest_date'] &&
      saved['weight_kg'] == expected['weight_kg'] &&
      saved['count_per_kg'] == expected['count_per_kg'] &&
      saved['is_partial'] == expected['is_partial'] &&
      saved['notes'] == expected['notes'];

  void _checkHarvestOwnership(
    Map<String, dynamic> row,
    QuickPond pond,
    String cropId,
  ) {
    if (row['pond_id'] != pond.id || row['source'] == 'DEAL_FINALIZATION') {
      throw const FormatException(
        'This harvest belongs to another pond or buyer deal.',
      );
    }
    if (row['crop_id'] != null && row['crop_id'] != cropId ||
        (row['harvest_date'] as String).compareTo(
              seedDate(pond.firstRecordDate!),
            ) <
            0) {
      throw const FormatException(
        'This harvest belongs to a previous pond cycle.',
      );
    }
  }

  Future<(QuickPond, String?)> _editablePreparationPond(
    QuickPond pond,
    DateTime date,
  ) async {
    final current = (await ponds()).where((p) => p.id == pond.id).firstOrNull;
    if (current == null || !current.supportsPreparation) {
      return _editableHarvestPond(pond, date);
    }
    final day = DateTime(date.year, date.month, date.day);
    final today = _today();
    if (day.isBefore(current.recordFirstDate(preparation: true)!) ||
        day.isAfter(DateTime(today.year, today.month, today.day)) ||
        current.active != pond.active ||
        current.data['current_crop_id'] != pond.data['current_crop_id']) {
      throw const FormatException(
        'This pond or record date changed. Reload before saving.',
      );
    }
    return (
      current,
      current.active ? current.data['current_crop_id'] as String? : null,
    );
  }

  Future<(QuickPond, String)> _editableHarvestPond(
    QuickPond pond,
    DateTime date,
  ) async {
    final day = DateTime(date.year, date.month, date.day);
    final current = (await ponds()).where((p) => p.id == pond.id).firstOrNull;
    final india = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    if (current == null ||
        !current.active ||
        current.firstRecordDate == null ||
        current.firstRecordDate != pond.firstRecordDate ||
        day.isBefore(current.firstRecordDate!) ||
        day.isAfter(DateTime(india.year, india.month, india.day))) {
      throw const FormatException(
        'Choose a harvest date during the active pond cycle.',
      );
    }
    final cycles = await _read(cyclesKey);
    final cropId =
        current.data['current_crop_id'] as String? ??
        cycles
                .where(
                  (c) =>
                      c['pond_id'] == current.id &&
                      c['closed_at'] == null &&
                      c['stocking_date'] == seedDate(current.stockingDate!),
                )
                .lastOrNull?['id']
            as String? ??
        'legacy-${current.id}';
    return (current, cropId);
  }

  Future<void> _insert(String table, Map<String, dynamic> record) async {
    if (!demo) {
      // Ignore an identical ID after a response is lost; never duplicate a check.
      await db
          .from(table)
          .upsert(
            {...record, 'entered_by': db.auth.currentUser!.id},
            onConflict: 'id',
            ignoreDuplicates: true,
          );
      return;
    }
    final pond = (await ponds()).firstWhere((p) => p.id == record['pond_id']);
    if (!pond.active) {
      throw const FormatException('Start a cycle before adding records.');
    }
    final day = record['report_date'] ?? record['harvest_date'];
    if (day != null &&
        (day.compareTo(seedDate(pond.firstRecordDate!)) < 0 ||
            day.compareTo(seedDate(DateTime.now())) > 0)) {
      throw const FormatException('Choose a date during the active cycle.');
    }
    final key = 'aqualedger.demo.$table.v1';
    final rows = await _read(key);
    if (rows.any((r) => r['id'] == record['id'])) return;
    final cycles = await _read(cyclesKey);
    final cycleId =
        pond.data['current_crop_id'] ??
        cycles
            .where(
              (row) =>
                  row['pond_id'] == pond.id &&
                  row['stocking_date'] == seedDate(pond.stockingDate!),
            )
            .firstOrNull?['id'] ??
        'legacy-${pond.id}';
    rows.add({...record, 'crop_id': cycleId});
    await _write(key, rows);
  }

  Future<void> closeCycle(String pondId) async {
    if (!demo) {
      await db.rpc('close_pond_cycle', params: {'p_pond_id': pondId});
      return;
    }
    final rows = await _read(pondsKey);
    final pond = rows.firstWhere((r) => r['id'] == pondId);
    if (pond['stocking_date'] == null) {
      throw const FormatException('This pond has no active cycle.');
    }
    pond['status'] = 'CLOSED';
    pond['closed_at'] = DateTime.now().toUtc().toIso8601String();
    await _write(pondsKey, rows);
    final cycles = await _read(cyclesKey);
    for (final cycle in cycles) {
      if (cycle['pond_id'] == pondId && cycle['closed_at'] == null) {
        cycle['closed_at'] = pond['closed_at'];
      }
    }
    await _write(cyclesKey, cycles);
  }
}
