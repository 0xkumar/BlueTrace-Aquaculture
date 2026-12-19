import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../domain/pond_boundary.dart';
import '../domain/nursery_shift_measurements.dart';
import 'quick_input_repository.dart';
import 'session_provider.dart';
import 'demo_store_transfers.dart';
import 'demo_nursery_commit.dart';
import 'seed_repository.dart';

final nurseryShiftingRepositoryProvider = Provider((ref) {
  ref.watch(authUserIdProvider);
  return NurseryShiftingRepository();
});

final nurseryTransfersProvider = FutureProvider.autoDispose
    .family<List<NurseryTransfer>, String>((ref, pondId) {
      return ref.watch(nurseryShiftingRepositoryProvider).transfers(pondId);
    });

final nurseryTransferHistoryProvider = FutureProvider.autoDispose
    .family<List<NurseryTransfer>, String>((ref, pondId) {
      return ref.watch(nurseryShiftingRepositoryProvider).history(pondId);
    });

class NurseryShiftRequest {
  const NurseryShiftRequest({
    required this.requestId,
    required this.sourcePondId,
    required this.shiftDate,
    required this.shiftedPl,
    this.shiftedWeightKg,
    this.shrimpSizeValue,
    this.shrimpSizeUnit,
    this.destinationPondId,
    this.newPondName,
    this.newTrayCount,
    this.newBoundary,
  });

  final String requestId;
  final String sourcePondId;
  final DateTime shiftDate;
  final int shiftedPl;
  final double? shiftedWeightKg, shrimpSizeValue;
  final String? shrimpSizeUnit;
  final String? destinationPondId;
  final String? newPondName;
  final int? newTrayCount;
  final PondBoundary? newBoundary;

  bool get createsNewPond => destinationPondId == null;

  void validate() {
    final day = DateUtils.dateOnly(shiftDate);
    if (requestId.isEmpty ||
        sourcePondId.isEmpty ||
        shiftedPl < 1 ||
        shiftedPl > 1000000000 ||
        day.year < 2015 ||
        day.isAfter(DateUtils.dateOnly(DateTime.now()))) {
      throw const FormatException(
        'Check the shifting date and number of shrimp.',
      );
    }
    final hasMeasurements =
        shiftedWeightKg != null ||
        shrimpSizeValue != null ||
        shrimpSizeUnit != null;
    if (hasMeasurements) {
      if (createsNewPond) {
        throw const FormatException('Choose an existing destination pond.');
      }
      final kg = shiftedWeightKg, size = shrimpSizeValue;
      final calculated = NurseryShiftMeasurements.calculateShrimp(
        weightKg: kg,
        shrimpSize: size,
        sizeUnit: shrimpSizeUnit,
      );
      if (calculated == null) {
        throw const FormatException(
          'Enter shrimp size and total shifted weight with valid units. Use up to 3 decimal places for kg and 4 for shrimp size.',
        );
      }
      if (calculated != shiftedPl) {
        throw const FormatException(
          'Total shrimp must match the size and shifted weight.',
        );
      }
    }
    if (createsNewPond) {
      if (newPondName == null ||
          newPondName!.trim().isEmpty ||
          newPondName!.trim().length > 120 ||
          newTrayCount == null ||
          newTrayCount! < 1 ||
          newTrayCount! > 100 ||
          newBoundary == null) {
        throw const FormatException(
          'Enter the pond name, check trays and map location.',
        );
      }
    } else if (destinationPondId == sourcePondId) {
      throw const FormatException('Choose a different destination pond.');
    }
  }

  Map<String, dynamic>? get newPondPayload => !createsNewPond
      ? null
      : {
          'name': newPondName!.trim(),
          'check_tray_count': newTrayCount,
          'boundary_geojson': newBoundary!.toGeoJson(),
        };
}

class NurseryShiftPreview {
  const NurseryShiftPreview({
    required this.sharePercent,
    required this.originalStockedPl,
    required this.sourceRemainingBefore,
    required this.sourceRemainingAfter,
    required this.inheritedFeedKg,
    required this.inheritedFeedCostRupees,
    required this.inheritedPlCostRupees,
    required this.inheritedTransportCostRupees,
    required this.inheritedApplicationCostRupees,
    required this.inheritedOtherCostRupees,
    required this.docOnShiftDate,
    required this.docNextDay,
    required this.destinationNeedsClose,
  });

  final double sharePercent;
  final int originalStockedPl;
  final int sourceRemainingBefore;
  final int sourceRemainingAfter;
  final double inheritedFeedKg;
  final double inheritedFeedCostRupees;
  final double inheritedPlCostRupees;
  final double inheritedTransportCostRupees;
  final double inheritedApplicationCostRupees;
  final double inheritedOtherCostRupees;
  final int docOnShiftDate;
  final int docNextDay;
  final bool destinationNeedsClose;

  double get inheritedTotalCostRupees =>
      inheritedFeedCostRupees +
      inheritedPlCostRupees +
      inheritedTransportCostRupees +
      inheritedApplicationCostRupees +
      inheritedOtherCostRupees;

  factory NurseryShiftPreview.fromJson(Map<String, dynamic> json) {
    double decimal(String key) => (json[key] as num?)?.toDouble() ?? 0;
    int integer(String key) => (json[key] as num?)?.toInt() ?? 0;
    return NurseryShiftPreview(
      sharePercent: decimal('share_percent'),
      originalStockedPl: integer('source_original_stocked_pl'),
      sourceRemainingBefore: integer('source_remaining_pl_before'),
      sourceRemainingAfter: integer('source_remaining_pl_after'),
      inheritedFeedKg: decimal('inherited_feed_kg'),
      inheritedFeedCostRupees: decimal('inherited_feed_cost_rupees'),
      inheritedPlCostRupees: decimal('inherited_pl_cost_rupees'),
      inheritedTransportCostRupees: decimal('inherited_transport_cost_rupees'),
      inheritedApplicationCostRupees: decimal(
        'inherited_application_cost_rupees',
      ),
      inheritedOtherCostRupees: decimal('inherited_other_cost_rupees'),
      docOnShiftDate: integer('doc_on_shift_date'),
      docNextDay: integer('doc_next_day'),
      destinationNeedsClose: json['destination_needs_close'] == true,
    );
  }
}

class NurseryTransfer {
  const NurseryTransfer({
    required this.id,
    required this.sourcePondId,
    required this.destinationPondId,
    required this.shiftDate,
    required this.plShifted,
    required this.createdAt,
    required this.sourcePondName,
    required this.destinationPondName,
    this.cropStartDate,
    this.inheritedFeedKg = 0,
    this.shiftedWeightKg,
    this.shrimpSizeValue,
    this.shrimpSizeUnit,
    this.costCarriedRupees,
    this.docOnShiftDate,
  });

  final String id;
  final String sourcePondId;
  final String destinationPondId;
  final DateTime shiftDate;
  final int plShifted;
  final DateTime createdAt;
  final String sourcePondName;
  final String destinationPondName;
  final DateTime? cropStartDate;
  final double inheritedFeedKg;
  final double? shiftedWeightKg, shrimpSizeValue, costCarriedRupees;
  final String? shrimpSizeUnit;
  final int? docOnShiftDate;

  // Retain this accessor until every Pond History renderer uses sourcePondName.
  String get sourceNursery => sourcePondName;
  String get notes => '';
  String get pondId => sourcePondId;

  bool isIncomingFor(String pondId) => destinationPondId == pondId;

  factory NurseryTransfer.fromRow(
    Map<String, dynamic> row, {
    Map<String, String> pondNames = const {},
    Map<String, DateTime?> cropOrigins = const {},
  }) {
    final sourceId =
        row['source_pond_id'] as String? ?? row['pond_id'] as String? ?? '';
    final destinationId = row['destination_pond_id'] as String? ?? '';
    final crop = row['source_crop'] is Map
        ? row['source_crop'] as Map
        : const {};
    final origin =
        DateTime.tryParse(
          row['crop_started_on'] as String? ??
              row['culture_origin_date'] as String? ??
              crop['culture_origin_date'] as String? ??
              crop['stocking_date'] as String? ??
              '',
        ) ??
        cropOrigins[sourceId];
    final shiftDate = DateTime.parse(row['shift_date'] as String);
    final cultureDays = origin == null
        ? null
        : DateUtils.dateOnly(
            shiftDate,
          ).difference(DateUtils.dateOnly(origin)).inDays;
    return NurseryTransfer(
      id: row['id'] as String,
      sourcePondId: sourceId,
      destinationPondId: destinationId,
      shiftDate: shiftDate,
      plShifted: (row['pl_shifted'] as num).toInt(),
      createdAt: DateTime.parse(row['created_at'] as String),
      sourcePondName:
          pondNames[sourceId] ??
          row['source_name_snapshot'] as String? ??
          row['source_pond_name'] as String? ??
          row['source_nursery'] as String? ??
          'Source pond',
      destinationPondName:
          pondNames[destinationId] ??
          row['destination_name_snapshot'] as String? ??
          row['destination_pond_name'] as String? ??
          'Destination pond',
      cropStartDate: origin,
      docOnShiftDate: cultureDays != null && cultureDays >= 0
          ? cultureDays
          : null,
      shiftedWeightKg: (row['shifted_weight_kg'] as num?)?.toDouble(),
      shrimpSizeValue: (row['shrimp_size_value'] as num?)?.toDouble(),
      shrimpSizeUnit: row['shrimp_size_unit'] as String?,
      costCarriedRupees: (row['cost_carried_rupees'] as num?)?.toDouble(),
      inheritedFeedKg: (row['inherited_feed_kg'] as num?)?.toDouble() ?? 0,
    );
  }
}

class NurseryShiftingRepository {
  NurseryShiftingRepository({bool? demo, this.client})
    : demo = demo ?? AppConfig.demoMode;

  static const demoKey = 'aqualedger.demo.nursery_transfers.v1';
  static Future<void>? _demoWrites;

  final bool demo;
  final SupabaseClient? client;
  SupabaseClient get _db => client ?? Supabase.instance.client;
  QuickInputRepository get _quick =>
      QuickInputRepository(demo: demo, client: client);

  /// The entry page shows transfers for the running cycle. Pond History keeps
  /// the complete list, including transfers from closed cycles.
  Future<List<NurseryTransfer>> transfers(String pondId) async {
    if (demo) {
      final ponds = await _quick.ponds();
      final pond = ponds.where((pond) => pond.id == pondId).firstOrNull;
      if (pond == null || !pond.active) return [];
      return _history(pondId, demoPonds: ponds, currentDemoPond: pond);
    }
    try {
      final crop = await _db
          .from('pond_crop_cycles')
          .select('id')
          .eq('pond_id', pondId)
          .isFilter('closed_at', null)
          .maybeSingle();
      if (crop == null) return [];
      return await _history(pondId, currentCropId: crop['id'] as String);
    } on PostgrestException catch (error) {
      _rethrowDatabaseError(error);
    }
  }

  Future<List<NurseryTransfer>> history(String pondId) => _history(pondId);

  Future<List<NurseryTransfer>> _history(
    String pondId, {
    String? currentCropId,
    List<QuickPond>? demoPonds,
    QuickPond? currentDemoPond,
  }) async {
    if (demo) {
      final ponds = demoPonds ?? await _quick.ponds();
      final names = {for (final pond in ponds) pond.id: pond.name};
      final origins = {
        for (final pond in ponds) pond.id: pond.cultureOriginDate,
      };
      final rows =
          demoStoreTransfers(await SharedPreferences.getInstance())
              .where(
                (row) =>
                    row['source_pond_id'] == pondId ||
                    row['destination_pond_id'] == pondId,
              )
              .where(
                (row) =>
                    currentDemoPond == null ||
                    _belongsToDemoCycle(row, currentDemoPond),
              )
              .map(
                (row) => NurseryTransfer.fromRow(
                  row,
                  pondNames: names,
                  cropOrigins: origins,
                ),
              )
              .toList()
            ..sort(_newestFirst);
      return rows;
    }
    try {
      final raw = await _db
          .from('pond_nursery_transfers')
          .select(
            '*,source_crop:pond_crop_cycles!source_crop_id(culture_origin_date,stocking_date)',
          )
          .or(
            currentCropId == null
                ? 'source_pond_id.eq.$pondId,destination_pond_id.eq.$pondId'
                : 'source_crop_id.eq.$currentCropId,destination_crop_id.eq.$currentCropId',
          )
          .order('shift_date', ascending: false)
          .order('created_at', ascending: false);
      final ponds = await _quick.ponds();
      final names = {for (final pond in ponds) pond.id: pond.name};
      final origins = {
        for (final pond in ponds) pond.id: pond.cultureOriginDate,
      };
      final allocationRows = raw.isEmpty
          ? <Map<String, dynamic>>[]
          : await _db
                .from('pond_nursery_transfer_allocations')
                .select(
                  'transfer_id,feed_cost_rupees,pl_cost_rupees,transport_cost_rupees,application_cost_rupees,other_cost_rupees',
                )
                .inFilter('transfer_id', raw.map((row) => row['id']).toList());
      final costs = <String, double>{
        for (final row in allocationRows)
          row['transfer_id'] as String:
              const [
                'feed_cost_rupees',
                'pl_cost_rupees',
                'transport_cost_rupees',
                'application_cost_rupees',
                'other_cost_rupees',
              ].fold<double>(
                0,
                (sum, key) => sum + ((row[key] as num?)?.toDouble() ?? 0),
              ),
      };
      return raw
          .map(
            (row) => NurseryTransfer.fromRow(
              {
                ...row,
                if (costs.containsKey(row['id']))
                  'cost_carried_rupees': costs[row['id']],
              },
              pondNames: names,
              cropOrigins: origins,
            ),
          )
          .toList();
    } on PostgrestException catch (error) {
      _rethrowDatabaseError(error);
    }
  }

  bool _belongsToDemoCycle(Map<String, dynamic> row, QuickPond pond) {
    final shiftedOn = DateTime.tryParse(row['shift_date'] as String? ?? '');
    final start = pond.firstRecordDate;
    if (shiftedOn == null ||
        start == null ||
        shiftedOn.isBefore(DateUtils.dateOnly(start)) ||
        shiftedOn.isAfter(DateUtils.dateOnly(DateTime.now()))) {
      return false;
    }
    final outgoing = row['source_pond_id'] == pond.id;
    final recordedCrop =
        row[outgoing ? 'source_crop_id' : 'destination_crop_id'];
    final currentCrop = pond.data['current_crop_id'] ?? pond.id;
    if (recordedCrop != null && recordedCrop != currentCrop) return false;
    // Legacy demo rows used the pond ID as their crop ID. A saved biological
    // start date distinguishes those rows when the same pond starts again.
    return !outgoing ||
        row['crop_started_on'] == null ||
        row['crop_started_on'] == _day(pond.cultureOriginDate!);
  }

  Future<NurseryShiftPreview> preview(NurseryShiftRequest request) async {
    request.validate();
    if (demo) return _demoPreview(request);
    try {
      final result = await _db.rpc(
        'preview_nursery_shift',
        params: {
          'p_source_pond_id': request.sourcePondId,
          'p_destination_pond_id': request.destinationPondId,
          'p_shifted_pl': request.shiftedPl,
          'p_shift_date': _day(request.shiftDate),
        },
      );
      if (result is! Map) {
        throw const FormatException(
          'The transfer preview was incomplete. Try again.',
        );
      }
      return NurseryShiftPreview.fromJson(Map<String, dynamic>.from(result));
    } on PostgrestException catch (error) {
      _rethrowDatabaseError(error);
    }
  }

  Future<String> saveShift(NurseryShiftRequest request) async {
    request.validate();
    if (demo) {
      final previous = _demoWrites;
      final done = Completer<void>();
      _demoWrites = done.future;
      try {
        if (previous != null) await previous;
        await DemoNurseryCommit.recover();
        return await _demoSaveShift(request);
      } finally {
        if (identical(_demoWrites, done.future)) _demoWrites = null;
        done.complete();
      }
    }
    try {
      final result = await _db.rpc(
        request.shiftedWeightKg == null
            ? 'shift_nursery_crop'
            : 'shift_nursery_crop_with_measurements',
        params: {
          'p_request_id': request.requestId,
          'p_source_pond_id': request.sourcePondId,
          'p_destination_pond_id': request.destinationPondId,
          if (request.shiftedWeightKg == null)
            'p_new_pond': request.newPondPayload,
          if (request.shiftedWeightKg != null) ...{
            'p_shifted_weight_kg': request.shiftedWeightKg,
            'p_shrimp_size_value': request.shrimpSizeValue,
            'p_shrimp_size_unit': request.shrimpSizeUnit,
          },
          'p_shifted_pl': request.shiftedPl,
          'p_shift_date': _day(request.shiftDate),
        },
      );
      if (result is! String || result.isEmpty) {
        throw const FormatException(
          'The transfer result was incomplete. Refresh ponds before retrying.',
        );
      }
      return result;
    } on PostgrestException catch (error) {
      _rethrowDatabaseError(error);
    }
  }

  Future<NurseryShiftPreview> _demoPreview(NurseryShiftRequest request) async {
    final ponds = await _quick.ponds();
    final source = ponds
        .where((pond) => pond.id == request.sourcePondId)
        .firstOrNull;
    if (source == null || !source.active || source.stockingDate == null) {
      throw const FormatException(
        'Start an active source crop before shifting.',
      );
    }
    final day = DateUtils.dateOnly(request.shiftDate);
    if (day.isBefore(DateUtils.dateOnly(source.firstRecordDate!))) {
      throw const FormatException(
        'Shifting date must be during the source crop.',
      );
    }
    final destination = request.destinationPondId == null
        ? null
        : ponds
              .where((pond) => pond.id == request.destinationPondId)
              .firstOrNull;
    if (request.destinationPondId != null &&
        (destination == null || destination.farmId != source.farmId)) {
      throw const FormatException('Choose a pond in the same farm.');
    }
    if (request.createsNewPond &&
        ponds.any(
          (pond) =>
              pond.farmId == source.farmId &&
              pond.name.trim().toLowerCase() ==
                  request.newPondName!.trim().toLowerCase(),
        )) {
      throw const FormatException(
        'A pond with this name already exists in this farm. Select the existing destination pond, or choose a different name.',
      );
    }
    final original =
        (source.data['purchased_pl'] as num? ?? 0).toInt() +
        (source.data['bonus_pl'] as num? ?? 0).toInt();
    final sourceStart = _day(source.stockingDate!);
    final originDay = _day(source.cultureOriginDate!);
    final currentCrop = source.data['current_crop_id'];
    final today = _day(DateTime.now());
    final prior = (await _demoRows())
        .where((row) {
          final shiftedOn = row['shift_date'] as String?;
          final crop = row['source_crop_id'];
          return row['source_pond_id'] == source.id &&
              shiftedOn != null &&
              shiftedOn.compareTo(sourceStart) >= 0 &&
              shiftedOn.compareTo(today) <= 0 &&
              (currentCrop == null ||
                  crop == null ||
                  crop == currentCrop ||
                  crop == source.id) &&
              (row['crop_started_on'] == null ||
                  row['crop_started_on'] == originDay);
        })
        .fold<int>(0, (sum, row) => sum + (row['pl_shifted'] as num).toInt());
    final remaining = original - prior;
    if (request.shiftedPl >= remaining) {
      throw const FormatException(
        'Leave some shrimp in the source pond, or close its crop instead.',
      );
    }
    final share = request.shiftedPl / original;
    // Match PostgreSQL positive numeric rounding at six percentage decimals.
    if (BigInt.from(request.shiftedPl) * BigInt.from(200000000) <
        BigInt.from(original)) {
      throw const FormatException('Transfer Quantity is Too small');
    }
    final prefs = await SharedPreferences.getInstance();
    final sourceCycle =
        (prefs.getStringList(QuickInputRepository.cyclesKey) ?? [])
            .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
            .where((row) => row['id'] == currentCrop)
            .firstOrNull;
    final opening = sourceCycle ?? source.data;
    final previousFeed = (opening['previous_feed_kg'] as num?)?.toDouble();
    final cutoff = opening['previous_feed_through'] as String?;
    if ((previousFeed ?? 0) > 0 &&
        cutoff != null &&
        _day(day).compareTo(cutoff) < 0) {
      throw const FormatException(
        'Choose a shifting date on or after the recorded previous feed cutoff',
      );
    }
    final feedRows =
        (prefs.getStringList(QuickInputRepository.feedKey) ?? const <String>[])
            .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
            .where(
              (row) =>
                  row['pond_id'] == source.id &&
                  (row['crop_id'] == null || row['crop_id'] == currentCrop) &&
                  (row['feed_date'] as String).compareTo(_day(day)) <= 0 &&
                  (row['feed_date'] as String).compareTo(
                        _day(source.stockingDate!),
                      ) >=
                      0,
            );
    final incoming = demoStoreTransfers(prefs).where(
      (row) =>
          row['destination_pond_id'] == source.id &&
          (row['destination_crop_id'] == null ||
              row['destination_crop_id'] ==
                  (source.data['current_crop_id'] ?? source.id)) &&
          (row['shift_date'] as String).compareTo(_day(day)) <= 0 &&
          (row['shift_date'] as String).compareTo(_day(source.stockingDate!)) >=
              0,
    );
    final feedKg =
        (previousFeed ?? 0) +
        feedRows
            .where(
              (row) =>
                  previousFeed == null ||
                  cutoff == null ||
                  (row['feed_date'] as String).compareTo(cutoff) > 0,
            )
            .fold<double>(
              0,
              (sum, row) =>
                  sum + ((row['quantity_kg'] as num?)?.toDouble() ?? 0),
            ) +
        incoming.fold<double>(
          0,
          (sum, row) => sum + (row['inherited_feed_kg'] as num? ?? 0),
        );
    final feedCost =
        feedRows
            .where((row) => row['inventory_product_id'] != null)
            .fold<double>(
              0,
              (sum, row) =>
                  sum + ((row['cost_snapshot'] as num?)?.toDouble() ?? 0),
            ) +
        incoming.fold<double>(
          0,
          (sum, row) => sum + (row['feed_cost_rupees'] as num? ?? 0),
        );
    final treatmentCost =
        (prefs.getStringList('aqualedger.demo.applications.v1') ??
                const <String>[])
            .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
            .where((row) {
              final date =
                  (row['treatment_date'] ?? row['application_date']) as String?;
              return row['pond_id'] == source.id &&
                  row['inventory_product_id'] != null &&
                  date != null &&
                  ((currentCrop != null && row['crop_id'] == currentCrop) ||
                      (row['crop_id'] == null &&
                          row['preparation_id'] == null &&
                          date
                                  .substring(0, 10)
                                  .compareTo(_day(source.stockingDate!)) >=
                              0)) &&
                  date.substring(0, 10).compareTo(_day(day)) <= 0;
            })
            .fold<double>(0, (sum, row) => sum + (row['amount'] as num? ?? 0)) +
        incoming.fold<double>(
          0,
          (sum, row) => sum + (row['application_cost_rupees'] as num? ?? 0),
        );
    final otherCost =
        (prefs.getStringList('aqualedger.demo.daily_other_expenses.v1') ??
                const <String>[])
            .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
            .where(
              (row) =>
                  row['pond_id'] == source.id &&
                  row['deleted'] != true &&
                  (row['expense_date'] as String).compareTo(_day(day)) <= 0 &&
                  ((currentCrop != null && row['crop_id'] == currentCrop) ||
                      (row['crop_id'] == null &&
                          row['preparation_id'] == null &&
                          (row['expense_date'] as String).compareTo(
                                sourceStart,
                              ) >=
                              0)),
            )
            .fold<double>(0, (sum, row) => sum + (row['amount'] as num? ?? 0)) +
        incoming.fold<double>(
          0,
          (sum, row) => sum + (row['other_cost_rupees'] as num? ?? 0),
        );
    final origin =
        DateTime.tryParse(
          source.data['culture_origin_date'] as String? ?? '',
        ) ??
        source.stockingDate!;
    final doc = day.difference(DateUtils.dateOnly(origin)).inDays;
    if (doc < 0) {
      throw const FormatException('Shifting date is before the source crop.');
    }
    final priorAllocations = demoStoreTransfers(prefs).where(
      (row) =>
          row['source_pond_id'] == source.id &&
          (row['source_crop_id'] == currentCrop ||
              row['source_crop_id'] == (currentCrop ?? source.id)) &&
          (row['shift_date'] as String).compareTo(_day(day)) <= 0,
    );
    double carry(String field, double pool, [int places = 2]) =>
        demoConservedAllocation(
          pool: pool,
          originalPl: original,
          shiftedPl: request.shiftedPl,
          field: field,
          places: places,
          previous: priorAllocations,
        );
    return NurseryShiftPreview(
      sharePercent: share * 100,
      originalStockedPl: original,
      sourceRemainingBefore: remaining,
      sourceRemainingAfter: remaining - request.shiftedPl,
      inheritedFeedKg: carry('inherited_feed_kg', feedKg, 3),
      inheritedFeedCostRupees: carry('feed_cost_rupees', feedCost),
      inheritedPlCostRupees: carry(
        'pl_cost_rupees',
        ((opening['total_pl_price_rupees'] as num?)?.toDouble() ?? 0) +
            incoming.fold<double>(
              0,
              (sum, row) => sum + (row['pl_cost_rupees'] as num? ?? 0),
            ),
      ),
      inheritedTransportCostRupees: carry(
        'transport_cost_rupees',
        ((opening['transportation_other_expenses_rupees'] as num?)
                    ?.toDouble() ??
                0) +
            incoming.fold<double>(
              0,
              (sum, row) => sum + (row['transport_cost_rupees'] as num? ?? 0),
            ),
      ),
      inheritedApplicationCostRupees: carry(
        'application_cost_rupees',
        treatmentCost,
      ),
      inheritedOtherCostRupees: carry('other_cost_rupees', otherCost),
      docOnShiftDate: doc,
      docNextDay: doc + 1,
      destinationNeedsClose: destination?.active ?? false,
    );
  }

  Future<String> _demoSaveShift(NurseryShiftRequest request) async {
    final rows = await _demoRows();
    final existing = rows
        .where((row) => row['id'] == request.requestId)
        .firstOrNull;
    if (existing != null) {
      if (existing['source_pond_id'] != request.sourcePondId ||
          existing['shift_date'] != _day(request.shiftDate) ||
          existing['pl_shifted'] != request.shiftedPl ||
          existing['shifted_weight_kg'] != request.shiftedWeightKg ||
          existing['shrimp_size_value'] != request.shrimpSizeValue ||
          existing['shrimp_size_unit'] != request.shrimpSizeUnit ||
          existing['requested_destination_pond_id'] !=
              request.destinationPondId) {
        throw const FormatException(
          'This save request changed. Start a new transfer.',
        );
      }
      return existing['destination_pond_id'] as String;
    }
    final preview = await _demoPreview(request);
    if (preview.destinationNeedsClose) {
      throw const FormatException(
        'Close the destination pond cycle first, then return to Nursery Shifting.',
      );
    }
    final prefs = await SharedPreferences.getInstance();
    final rawPonds =
        prefs.getStringList(QuickInputRepository.pondsKey) ?? const <String>[];
    final ponds = rawPonds
        .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
        .toList();
    final source = ponds.firstWhere((row) => row['id'] == request.sourcePondId);
    final priorPond = request.destinationPondId == null
        ? null
        : ponds
              .where((row) => row['id'] == request.destinationPondId)
              .firstOrNull;
    final destinationId = priorPond?['id'] as String? ?? request.requestId;
    final destination = <String, dynamic>{
      ...?priorPond,
      'id': destinationId,
      'farm_id': source['farm_id'],
      'name': request.createsNewPond
          ? request.newPondName!.trim()
          : priorPond!['name'],
      'species': source['species'] ?? 'VANNAMEI',
      'status': 'ACTIVE',
      'stocking_date': _day(request.shiftDate),
      'current_crop_id': request.requestId,
      'closed_at': null,
      'superseded_by_pond_id': null,
      'previous_feed_kg': null,
      'previous_feed_through': null,
      'total_pl_price_rupees': 0.0,
      'transportation_other_expenses_rupees': 0.0,
      'store_pl_repriced': false,
      'culture_origin_date':
          source['culture_origin_date'] ?? source['stocking_date'],
      'nursery_effective_date': _day(request.shiftDate),
      'purchased_pl': request.shiftedPl,
      'bonus_pl': 0,
      'check_tray_count': request.createsNewPond
          ? request.newTrayCount
          : (priorPond!['check_tray_count'] as int? ?? 0) > 0
          ? priorPond['check_tray_count']
          : source['check_tray_count'],
      'boundary_geojson': request.createsNewPond
          ? request.newBoundary!.toGeoJson()
          : priorPond!['boundary_geojson'],
      'area_square_meters': request.createsNewPond
          ? request.newBoundary!.areaSquareMeters
          : priorPond!['area_square_meters'],
      if (priorPond != null)
        for (final field in [
          'area',
          'area_unit',
          'depth',
          'depth_unit',
          'depth_meters',
        ])
          field: priorPond[field],
      'hatchery_name': source['hatchery_name'] ?? source['name'],
      'source_pond_id': source['id'],
      'batch_month': source['batch_month'],
      'crop_name': source['crop_name'],
    };
    final cycles = (prefs.getStringList(QuickInputRepository.cyclesKey) ?? [])
        .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
        .toList();
    // Preserve legacy crops before the physical pond's current summary changes.
    for (final pond in [source, ?priorPond]) {
      if (pond['stocking_date'] != null &&
          !cycles.any(
            (cycle) =>
                cycle['pond_id'] == pond['id'] &&
                cycle['stocking_date'] == pond['stocking_date'],
          )) {
        cycles.add({
          ...pond,
          'id': pond['current_crop_id'] ?? pond['id'],
          'pond_id': pond['id'],
          'total_seed':
              (pond['purchased_pl'] as num? ?? 0) +
              (pond['bonus_pl'] as num? ?? 0),
        });
      }
    }
    cycles.add({
      ...destination,
      'id': request.requestId,
      'pond_id': destinationId,
      'total_seed': request.shiftedPl,
    });
    if (priorPond == null) {
      ponds.add(destination);
    } else {
      ponds[ponds.indexOf(priorPond)] = destination;
    }
    // Save the linked event before showing a success state. SharedPreferences
    // is demo-only; the live implementation commits the entire shift in SQL.
    rows.add({
      'id': request.requestId,
      'source_pond_id': source['id'],
      'destination_pond_id': destinationId,
      'requested_destination_pond_id': request.destinationPondId,
      'source_crop_id': source['current_crop_id'] ?? source['id'],
      'destination_crop_id': request.requestId,
      'shift_date': _day(request.shiftDate),
      'pl_shifted': request.shiftedPl,
      'shifted_weight_kg': request.shiftedWeightKg,
      'shrimp_size_value': request.shrimpSizeValue,
      'shrimp_size_unit': request.shrimpSizeUnit,
      'cost_carried_rupees': preview.inheritedTotalCostRupees,
      'source_original_stocked_pl': preview.originalStockedPl,
      'integrity_version': 2,
      'source_remaining_pl_before': preview.sourceRemainingBefore,
      'share_percent': preview.sharePercent,
      'inherited_feed_kg': preview.inheritedFeedKg,
      'feed_cost_rupees': preview.inheritedFeedCostRupees,
      'pl_cost_rupees': preview.inheritedPlCostRupees,
      'transport_cost_rupees': preview.inheritedTransportCostRupees,
      'application_cost_rupees': preview.inheritedApplicationCostRupees,
      'other_cost_rupees': preview.inheritedOtherCostRupees,
      'crop_started_on':
          source['culture_origin_date'] ?? source['stocking_date'],
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    final stockings = (prefs.getStringList(SeedRepository.stockKey) ?? [])
        .toList();
    stockings.add(
      jsonEncode({
        'id': request.requestId,
        'pond_id': destinationId,
        'crop_id': request.requestId,
        'stocking_date': _day(request.shiftDate),
        'source_kind': 'TRANSFER',
        'source_transfer_id': request.requestId,
        'supplier_name': 'Transferred from ${source['name']}',
        'purchased_pl': request.shiftedPl,
        'bonus_pl': 0,
      }),
    );
    await DemoNurseryCommit.save({
      demoKey: rows.map(jsonEncode).toList(),
      QuickInputRepository.pondsKey: ponds.map(jsonEncode).toList(),
      QuickInputRepository.cyclesKey: cycles.map(jsonEncode).toList(),
      SeedRepository.stockKey: stockings,
    });
    return destinationId;
  }

  Future<List<Map<String, dynamic>>> _demoRows() async {
    await DemoNurseryCommit.recover();
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(demoKey) ?? const <String>[])
        .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
        .toList();
  }

  static String _day(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

  static int _newestFirst(NurseryTransfer a, NurseryTransfer b) {
    final dateOrder = b.shiftDate.compareTo(a.shiftDate);
    return dateOrder == 0 ? b.createdAt.compareTo(a.createdAt) : dateOrder;
  }

  Never _rethrowDatabaseError(PostgrestException error) {
    if (error.code == 'PGRST200' ||
        error.code == 'PGRST202' ||
        error.code == 'PGRST204' ||
        error.code == 'PGRST205' ||
        error.code == '42P01' ||
        error.code == '42703') {
      throw const FormatException(
        'Nursery Shifting is unavailable until the database is updated. No transfer was saved.',
      );
    }
    throw error;
  }
}
