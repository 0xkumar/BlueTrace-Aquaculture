import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../domain/pond_measurements.dart';
import '../domain/pond_location.dart';
import '../domain/pond_boundary.dart';
import '../domain/store_pl_purchase.dart';
import 'inventory_repository.dart';
import 'quick_input_repository.dart';
import 'seed_repository.dart';
import 'session_provider.dart';
import 'store_pl_repository.dart';

final pondEditRepositoryProvider = Provider((ref) {
  ref.watch(authUserIdProvider);
  return PondEditRepository(store: ref.watch(storePlRepositoryProvider));
});

class PondEditContext {
  PondEditContext.fromJson(Map<String, dynamic> json)
    : pond = Map<String, dynamic>.from(json['pond'] as Map),
      cycle = json['cycle'] is Map
          ? Map<String, dynamic>.from(json['cycle'] as Map)
          : null,
      stocking = json['stocking'] is Map
          ? Map<String, dynamic>.from(json['stocking'] as Map)
          : null,
      canEditStocking = json['can_edit_stocking'] == true,
      canEditPreviousFeed = json['can_edit_previous_feed'] != false,
      stockingLockedReason = json['stocking_locked_reason'] as String?,
      storeBalance = json['store_balance'] is Map
          ? StorePlBalance.fromJson(
              Map<String, dynamic>.from(json['store_balance'] as Map),
            )
          : const StorePlBalance.empty();

  final Map<String, dynamic> pond;
  final Map<String, dynamic>? cycle, stocking;
  final bool canEditStocking, canEditPreviousFeed;
  final String? stockingLockedReason;
  final StorePlBalance storeBalance;
  String get pondId => pond['id'] as String;
  String get farmId => pond['farm_id'] as String;
  bool get fromStore => cycle?['from_store'] == true;
  int get totalSeed =>
      (stocking?['total_pl'] as num?)?.toInt() ??
      (cycle?['total_seed'] as num?)?.toInt() ??
      ((pond['purchased_pl'] as num? ?? 0) + (pond['bonus_pl'] as num? ?? 0))
          .toInt();
}

class CycleEditDraft {
  const CycleEditDraft({
    required this.pondId,
    required this.cropId,
    required this.requestId,
    required this.totalSeed,
    required this.stockingDate,
    required this.batchMonth,
    required this.trays,
    required this.hatchery,
    required this.species,
    required this.previousFeedKg,
  });

  final String pondId, cropId, requestId, hatchery, species;
  final int totalSeed, trays;
  final DateTime stockingDate, batchMonth;
  final double? previousFeedKg;

  Map<String, dynamic> rpcParams() => {
    'p_pond_id': pondId,
    'p_crop_id': cropId,
    'p_request_id': requestId,
    'p_total_seed': totalSeed,
    'p_stocking_date': seedDate(stockingDate),
    'p_batch_month': seedDate(DateTime(batchMonth.year, batchMonth.month)),
    'p_check_trays': trays,
    'p_hatchery': hatchery.trim(),
    'p_species': species,
    'p_previous_feed_kg': previousFeedKg,
  };

  void validate(DateTime today) {
    if (pondId.isEmpty ||
        cropId.isEmpty ||
        requestId.isEmpty ||
        totalSeed < 1 ||
        totalSeed > storePlMaximumQuantity ||
        trays < 1 ||
        trays > 100 ||
        stockingDate.year < 2015 ||
        seedDate(stockingDate).compareTo(seedDate(today)) > 0 ||
        batchMonth.year < 2015 ||
        batchMonth.year > today.year + 1 ||
        hatchery.trim().isEmpty ||
        hatchery.trim().length > 120 ||
        !['VANNAMEI', 'TIGER'].contains(species)) {
      throw const FormatException(
        'Complete all cycle details with valid values.',
      );
    }
    final feed = previousFeedKg;
    if (feed != null &&
        (!feed.isFinite ||
            feed < 0 ||
            feed > 999999999.999 ||
            (feed * 1000 - (feed * 1000).round()).abs() > .00001)) {
      throw const FormatException(
        'Enter previous feed in kg with up to 3 decimal places.',
      );
    }
  }
}

class PondDetailsDraft {
  const PondDetailsDraft({
    required this.pondId,
    required this.name,
    required this.area,
    required this.areaUnit,
    required this.depth,
    required this.depthUnit,
    this.locationText,
    this.location,
    this.mapBoundary,
  });
  final String pondId, name, areaUnit, depthUnit;
  final double area, depth;
  final String? locationText;
  final PondLocation? location;
  final PondBoundary? mapBoundary;

  Map<String, dynamic> rpcParams() {
    final enteredArea = PondMeasurements.parseArea(area.toString());
    final squareMeters = PondMeasurements.squareMeters(enteredArea, areaUnit);
    final meters = PondMeasurements.depthMeters(depth, depthUnit);
    if (pondId.isEmpty ||
        name.trim().isEmpty ||
        name.trim().length > 120 ||
        !squareMeters.isFinite ||
        squareMeters < 1 ||
        squareMeters > 100000000 ||
        !meters.isFinite ||
        meters <= 0 ||
        meters > 100 ||
        (locationText?.trim().length ?? 0) > 160) {
      throw const FormatException('Enter a valid pond name, size, and depth.');
    }
    return {
      'p_pond_id': pondId,
      'p_name': name.trim(),
      'p_area': enteredArea,
      'p_area_unit': areaUnit,
      'p_depth': depth,
      'p_depth_unit': depthUnit,
      'p_location_text': locationText?.trim(),
      if (mapBoundary != null) 'p_map_boundary': mapBoundary!.toGeoJson(),
      if (mapBoundary == null && location != null) ...{
        'p_pin_latitude': location!.latitude,
        'p_pin_longitude': location!.longitude,
      },
    };
  }
}

class PondEditRepository {
  PondEditRepository({
    bool? demo,
    this.client,
    this.store,
    DateTime Function()? today,
  }) : demo = demo ?? AppConfig.demoMode,
       _today = today ?? storePlToday;

  final bool demo;
  final SupabaseClient? client;
  final StorePlRepository? store;
  final DateTime Function() _today;
  SupabaseClient get _db => client ?? Supabase.instance.client;
  StorePlRepository get _store => store ?? StorePlRepository(demo: true);
  static const _requestsKey = 'aqualedger.demo.cycle_edits.v1';
  static Future<void>? _writes;

  Future<T> _serialized<T>(Future<T> Function() action) async {
    while (_writes != null) {
      await _writes;
    }
    final gate = Completer<void>();
    _writes = gate.future;
    try {
      return await action();
    } finally {
      _writes = null;
      gate.complete();
    }
  }

  Future<List<Map<String, dynamic>>> _read(String key) async =>
      ((await SharedPreferences.getInstance()).getStringList(key) ?? [])
          .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
          .toList();

  Future<void> _write(String key, List<Map<String, dynamic>> rows) async {
    if (!await (await SharedPreferences.getInstance()).setStringList(
      key,
      rows.map(jsonEncode).toList(),
    )) {
      throw StateError('Could not save on this device. Please try again.');
    }
  }

  Future<PondEditContext> context(String pondId) async {
    if (!demo) {
      try {
        final result = await _db.rpc(
          'get_pond_edit_context',
          params: {'p_pond': pondId},
        );
        return PondEditContext.fromJson(
          Map<String, dynamic>.from(result as Map),
        );
      } on PostgrestException catch (error) {
        _databaseError(error);
      }
    }
    final ponds = await _read(QuickInputRepository.pondsKey);
    final pond = ponds.where((p) => p['id'] == pondId).firstOrNull;
    if (pond == null) throw const FormatException('Pond not found.');
    final farm = pond['farm_id'] as String? ?? 'demo-farm';
    final access = await InventoryRepository(demo: true).storeAccess(farm);
    if (!access.canRemove) {
      throw const FormatException('Only the farm owner can edit this pond.');
    }
    final cycles =
        (await _read(QuickInputRepository.cyclesKey))
            .where((c) => c['pond_id'] == pondId && c['closed_at'] == null)
            .toList()
          ..sort(
            (a, b) => (b['stocking_date'] as String).compareTo(
              a['stocking_date'] as String,
            ),
          );
    final cycle = cycles.firstOrNull;
    final stockings = await _read(SeedRepository.stockKey);
    final stocking = cycle == null
        ? null
        : stockings.where((s) => s['crop_id'] == cycle['id']).firstOrNull;
    final transfers = (await _read('aqualedger.demo.nursery_transfers.v1')).any(
      (r) =>
          r['source_crop_id'] == cycle?['id'] ||
          r['destination_crop_id'] == cycle?['id'],
    );
    final canEdit =
        cycle != null &&
        !transfers &&
        cycle['culture_origin_date'] == null &&
        stocking != null &&
        stocking['source_kind'] == 'EXTERNAL';
    final balance = await _store.balance(farm);
    return PondEditContext.fromJson({
      'pond': {...pond, 'farm_id': farm},
      'cycle': cycle,
      'stocking': stocking == null
          ? null
          : {
              ...stocking,
              'total_pl':
                  (stocking['purchased_pl'] as num? ?? 0) +
                  (stocking['bonus_pl'] as num? ?? 0),
            },
      'can_edit_stocking': canEdit,
      'can_edit_previous_feed': !transfers,
      'stocking_locked_reason': canEdit
          ? null
          : 'Stocking details are linked to a transfer or seed agreement and cannot be changed here.',
      'store_balance': {
        'purchased_pl': balance.purchasedPl,
        'bonus_pl': balance.bonusPl,
        'total_pl': balance.totalPl,
        'remaining_cost': balance.remainingCost,
      },
    });
  }

  Future<void> updateCycle(CycleEditDraft draft) async {
    draft.validate(_today());
    final params = draft.rpcParams();
    if (!demo) {
      try {
        await _db.rpc('edit_running_pond_cycle', params: params);
      } on PostgrestException catch (error) {
        _databaseError(error);
      }
      return;
    }
    return _serialized(() async {
      final requests = await _read(_requestsKey);
      final prior = requests
          .where((r) => r['request'] == draft.requestId)
          .firstOrNull;
      if (prior != null) {
        if (jsonEncode(prior['params']) != jsonEncode(params)) {
          throw const FormatException(
            'This cycle edit request was already used.',
          );
        }
        return;
      }
      final current = await context(draft.pondId);
      final cycle = current.cycle;
      if (cycle == null || cycle['id'] != draft.cropId) {
        throw const FormatException(
          'The running cycle changed. Reopen Edit Cycle.',
        );
      }
      if (!current.canEditStocking &&
          (current.totalSeed != draft.totalSeed ||
              cycle['stocking_date'] != seedDate(draft.stockingDate) ||
              cycle['species'] != draft.species)) {
        throw FormatException(
          current.stockingLockedReason ?? 'Stocking details cannot be changed.',
        );
      }
      if (!current.canEditPreviousFeed &&
          (cycle['previous_feed_kg'] as num?)?.toDouble() !=
              draft.previousFeedKg) {
        throw const FormatException(
          'Previous feed is fixed after a nursery transfer to preserve inherited feed.',
        );
      }
      // A date correction must never hide records or move them into a different crop.
      final original = cycle['stocking_date'] as String;
      final revised = seedDate(draft.stockingDate);
      if (original != revised) {
        final recordKeys = [
          QuickInputRepository.feedKey,
          'aqualedger.demo.pond_tray_checks.v1',
          'aqualedger.demo.pond_growth_records.v1',
          'aqualedger.demo.pond_harvest_records.v1',
        ];
        for (final key in recordKeys) {
          if ((await _read(key)).any((r) => r['pond_id'] == draft.pondId)) {
            throw const FormatException(
              'Stocking date cannot change after cycle records are saved.',
            );
          }
        }
      }
      final pond = current.pond;
      final oldPurchased = (pond['purchased_pl'] as num? ?? 0).toInt();
      final oldBonus = (pond['bonus_pl'] as num? ?? 0).toInt();
      final oldCost =
          (cycle['total_pl_price_rupees'] as num? ??
                  pond['total_pl_price_rupees'] as num? ??
                  0)
              .toStringAsFixed(2);
      await _store.demoEditStocking(
        farm: current.farmId,
        crop: draft.cropId,
        request: draft.requestId,
        purchased: oldPurchased,
        bonus: oldBonus,
        total: draft.totalSeed,
        fromStore: current.fromStore,
        landedCost: oldCost,
        cycleKeys: [
          QuickInputRepository.pondsKey,
          QuickInputRepository.cyclesKey,
          SeedRepository.stockKey,
          _requestsKey,
        ],
        save: (allocation) async {
          final ponds = await _read(QuickInputRepository.pondsKey);
          final savedPond = ponds.singleWhere((p) => p['id'] == draft.pondId);
          final cycles = await _read(QuickInputRepository.cyclesKey);
          final savedCycle = cycles.singleWhere(
            (c) => c['id'] == draft.cropId && c['closed_at'] == null,
          );
          final fields = {
            'stocking_date': revised,
            'batch_month': params['p_batch_month'],
            'check_tray_count': draft.trays,
            'hatchery_name': draft.hatchery.trim(),
            'species': draft.species,
            'previous_feed_kg': draft.previousFeedKg,
            if (current.fromStore)
              'total_pl_price_rupees': double.parse(allocation.landedCost),
          };
          savedPond.addAll({
            ...fields,
            'purchased_pl': allocation.purchased,
            'bonus_pl': allocation.bonus,
            'planned_total_seed': draft.totalSeed,
            'planned_stocking_date': revised,
          });
          savedCycle.addAll({...fields, 'total_seed': draft.totalSeed});
          final stocks = await _read(SeedRepository.stockKey);
          final stock = stocks
              .where((s) => s['crop_id'] == draft.cropId)
              .firstOrNull;
          stock?.addAll({
            'purchased_pl': allocation.purchased,
            'bonus_pl': allocation.bonus,
            'stocking_date': revised,
            'supplier_name': draft.hatchery.trim(),
            'species': draft.species,
          });
          requests.add({'request': draft.requestId, 'params': params});
          await _write(QuickInputRepository.pondsKey, ponds);
          await _write(QuickInputRepository.cyclesKey, cycles);
          await _write(SeedRepository.stockKey, stocks);
          await _write(_requestsKey, requests);
        },
      );
    });
  }

  Future<void> updatePond(PondDetailsDraft draft) async {
    final params = draft.rpcParams();
    if (!demo) {
      try {
        await _db.rpc(
          draft.mapBoundary != null
              ? 'edit_pond_details_with_boundary_location'
              : draft.location == null
              ? 'edit_pond_details'
              : 'edit_pond_details_with_location',
          params: params,
        );
      } on PostgrestException catch (error) {
        _databaseError(error);
      }
      return;
    }
    return _serialized(() async {
      final current = await context(draft.pondId);
      final ponds = await _read(QuickInputRepository.pondsKey);
      if (draft.name.trim().toLowerCase() !=
              (current.pond['name'] as String).trim().toLowerCase() &&
          ponds.any(
            (p) =>
                p['id'] != draft.pondId &&
                p['farm_id'] == current.farmId &&
                (p['name'] as String).trim().toLowerCase() ==
                    draft.name.trim().toLowerCase(),
          )) {
        throw const FormatException(
          'A pond with this name already exists in this farm. Choose a different pond name.',
        );
      }
      final pond = ponds.singleWhere((p) => p['id'] == draft.pondId);
      final areaChanged =
          pond['area_unit'] != draft.areaUnit ||
          (pond['area'] as num?)?.toStringAsFixed(2) !=
              (params['p_area'] as double).toStringAsFixed(2);
      final preserveBoundary = !areaChanged && pond['boundary_geojson'] != null;
      final mappedOutline =
          draft.mapBoundary ??
          (areaChanged && pond['map_boundary_geojson'] == null
              ? PondBoundary.locationFromRow(pond)
              : null);
      pond.addAll({
        'name': params['p_name'],
        'area': preserveBoundary ? pond['area'] : params['p_area'],
        'area_unit': preserveBoundary ? pond['area_unit'] : draft.areaUnit,
        'area_square_meters': preserveBoundary
            ? pond['area_square_meters']
            : PondMeasurements.squareMeters(
                params['p_area'] as double,
                draft.areaUnit,
              ),
        'depth': draft.depth,
        'depth_unit': draft.depthUnit,
        'depth_meters': PondMeasurements.depthMeters(
          draft.depth,
          draft.depthUnit,
        ),
        'location_text': draft.locationText?.trim(),
        if (mappedOutline != null) ...{
          'map_boundary_geojson': mappedOutline.toGeoJson(),
          'map_boundary_updated_at': DateTime.now().toUtc().toIso8601String(),
          ...PondLocation(
            mappedOutline.centroid.latitude,
            mappedOutline.centroid.longitude,
          ).fields,
          'pin_updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        if (draft.location != null) ...draft.location!.fields,
        if (draft.location != null &&
            PondLocation.fromRow(pond) != draft.location)
          'pin_updated_at': DateTime.now().toUtc().toIso8601String(),
        if (areaChanged) ...{
          'boundary_geojson': null,
          'centroid_latitude': null,
          'centroid_longitude': null,
          'location_created_at': null,
          'location_updated_at': null,
        },
      });
      await _write(QuickInputRepository.pondsKey, ponds);
    });
  }

  Never _databaseError(PostgrestException error) {
    if (error.code == 'PGRST202' || error.code == '42883') {
      throw const FormatException(
        'Editing requires a database update. Please contact support; your changes were not saved.',
      );
    }
    if (error.code == '23505') {
      throw const FormatException(
        'A pond with this name already exists in this farm. Choose a different pond name.',
      );
    }
    throw error;
  }
}
