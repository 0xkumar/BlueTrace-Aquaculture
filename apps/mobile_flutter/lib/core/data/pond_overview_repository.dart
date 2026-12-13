import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../domain/pond_cycle_identity.dart';
import 'quick_input_repository.dart';
import 'session_provider.dart';

class PondCycle {
  PondCycle.fromRow(Map<String, dynamic> row)
    : id = row['id'] as String,
      stockingDate = DateTime.parse(row['stocking_date'] as String),
      closedAt = DateTime.tryParse(
        row['closed_date'] as String? ?? row['closed_at'] as String? ?? '',
      ),
      batchMonth = DateTime.tryParse(row['batch_month'] as String? ?? ''),
      cropName = row['crop_name'] as String?,
      harvestDate = DateTime.tryParse(row['harvest_date'] as String? ?? ''),
      cultureOriginDate = DateTime.tryParse(
        row['culture_origin_date'] as String? ?? '',
      ),
      number = (row['cycle_number'] as num?)?.toInt(),
      checkTrayCount = (row['check_tray_count'] as num?)?.toInt() ?? 0,
      fromStore = row['from_store'] == true,
      previousFeedKg = (row['previous_feed_kg'] as num?)?.toDouble() ?? 0,
      previousFeedThrough = DateTime.tryParse(
        row['previous_feed_through'] as String? ?? '',
      ),
      totalFeedKg = (row['total_feed_kg'] as num?)?.toDouble(),
      totalHarvestKg = (row['total_harvest_kg'] as num?)?.toDouble(),
      hasOverlappingHarvests = row['has_overlapping_harvests'] == true,
      species = row['species'] as String?,
      hatchery = row['hatchery_name'] as String?,
      totalSeed = row['total_seed'] is num
          ? (row['total_seed'] as num).toInt()
          : (row['pond_seed_stockings'] as List? ?? []).fold<int>(
              0,
              (sum, stock) =>
                  sum +
                  (stock['purchased_pl'] as num? ?? 0).toInt() +
                  (stock['bonus_pl'] as num? ?? 0).toInt(),
            );

  final String id;
  final DateTime stockingDate;
  final DateTime? closedAt, batchMonth;
  final DateTime? harvestDate, cultureOriginDate;
  final int? number;
  final int checkTrayCount;
  final double previousFeedKg;
  final DateTime? previousFeedThrough;
  final double? totalFeedKg, totalHarvestKg;
  final bool hasOverlappingHarvests;
  final bool fromStore;
  final String? species, hatchery;
  final String? cropName;
  final int totalSeed;
  bool get isRunning => closedAt == null;
}

/// Display numbers restart in each stocking calendar year for this pond.
/// Use every cycle before filtering; the saved lifetime identifiers are retained
/// for database relationships and legacy first-cycle handling.
Map<String, int> yearlyPondCycleNumbers(Iterable<PondCycle> cycles) {
  final sorted = cycles.toList()
    ..sort((a, b) {
      final date = a.stockingDate.compareTo(b.stockingDate);
      if (date != 0) return date;
      final saved = (a.number ?? 0).compareTo(b.number ?? 0);
      return saved != 0 ? saved : a.id.compareTo(b.id);
    });
  final counts = <int, int>{};
  return {
    for (final cycle in sorted)
      cycle.id: counts.update(
        cycle.stockingDate.year,
        (n) => n + 1,
        ifAbsent: () => 1,
      ),
  };
}

final pondCyclesProvider = FutureProvider.autoDispose
    .family<List<PondCycle>, String>((ref, pondId) {
      ref.watch(authUserIdProvider);
      return PondOverviewRepository().cycles(pondId);
    }, retry: (_, _) => null);

/// Feed physically recorded in this crop plus feed inherited from a source
/// crop, less feed allocated to ponds shifted out of this crop. Transfers are
/// never inserted into the daily feed table.
class PondCropFeedBreakdown {
  const PondCropFeedBreakdown({
    required this.actualFeedKg,
    required this.carriedInKg,
    required this.transferredOutKg,
  });

  final double actualFeedKg;
  final double carriedInKg;
  final double transferredOutKg;

  double get totalKg => actualFeedKg + carriedInKg - transferredOutKg;
}

final pondCropFeedBreakdownProvider = FutureProvider.autoDispose
    .family<PondCropFeedBreakdown?, String>((ref, pondId) {
      ref.watch(authUserIdProvider);
      return PondOverviewRepository().cropFeedBreakdown(pondId);
    });

/// Retained for consumers that only need the allocated crop total.
final pondCropTotalFeedProvider = FutureProvider.autoDispose
    .family<double?, String>((ref, pondId) async {
      final breakdown = await ref.watch(
        pondCropFeedBreakdownProvider(pondId).future,
      );
      return breakdown?.totalKg;
    });

/// Shrimp shifted out of this pond's crop. The original stocked PL stays in
/// the pond record as a historical fact; the overview shows this net balance.
final pondShiftedOutPlProvider = FutureProvider.autoDispose.family<int, String>(
  (ref, pondId) {
    ref.watch(authUserIdProvider);
    return PondOverviewRepository().shiftedOutPl(pondId);
  },
);

class PondOverviewRepository {
  PondOverviewRepository({bool? demo, this.client})
    : demo = demo ?? AppConfig.demoMode;

  static const _demoTransfersKey = 'aqualedger.demo.nursery_transfers.v1';

  final bool demo;
  final SupabaseClient? client;
  SupabaseClient get _db => client ?? Supabase.instance.client;

  /// Read the permanent pond's own cycles, independently of batch membership
  /// and its current-cycle summary. This screen needs no financial data.
  Future<List<PondCycle>> cycles(String pondId) async {
    final List<Map<String, dynamic>> rows;
    if (demo) {
      final prefs = await SharedPreferences.getInstance();
      final saved = (prefs.getStringList(QuickInputRepository.cyclesKey) ?? [])
          .map((raw) => jsonDecode(raw) as Map<String, dynamic>)
          .toList();
      final before = jsonEncode(saved);
      ensureDemoPondCycleNumbers(saved);
      if (jsonEncode(saved) != before &&
          !await prefs.setStringList(
            QuickInputRepository.cyclesKey,
            saved.map(jsonEncode).toList(),
          )) {
        throw const FormatException(
          'Cycle numbers could not be saved on this device.',
        );
      }
      rows = saved.where((row) => row['pond_id'] == pondId).toList();
      final pond = (prefs.getStringList(QuickInputRepository.pondsKey) ?? [])
          .map((raw) => jsonDecode(raw) as Map<String, dynamic>)
          .where((row) => row['id'] == pondId)
          .firstOrNull;
      // Older demo ponds predate saved cycle rows. Include that crop once,
      // without borrowing today's batch or seed values for historical rows.
      if (pond?['stocking_date'] != null &&
          !rows.any((row) => row['stocking_date'] == pond!['stocking_date'])) {
        rows.add({
          ...pond!,
          'id': 'legacy-$pondId',
          'pond_id': pondId,
          'total_seed':
              (pond['purchased_pl'] as num? ?? 0) +
              (pond['bonus_pl'] as num? ?? 0),
        });
      }
    } else {
      final response = await _db.rpc(
        'get_pond_cycles',
        params: {'p_pond': pondId},
      );
      if (response is! List) {
        throw const FormatException(
          'Pond cycles could not be loaded. Please try again.',
        );
      }
      rows = response
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
    }
    if (demo) {
      ensureDemoPondCycleNumbers(rows);
      for (final row in rows) {
        final nextStarts =
            rows
                .where(
                  (other) =>
                      (other['stocking_date'] as String).compareTo(
                        row['stocking_date'] as String,
                      ) >
                      0,
                )
                .map((other) => other['stocking_date'] as String)
                .toList()
              ..sort();
        final nextStart = nextStarts.firstOrNull;
        final prefs = await SharedPreferences.getInstance();
        final harvests =
            (prefs.getStringList('aqualedger.demo.pond_harvest_records.v1') ??
                    [])
                .map((raw) => jsonDecode(raw) as Map<String, dynamic>)
                .where(
                  (record) =>
                      record['deleted'] != true &&
                      record['pond_id'] == pondId &&
                      (record['crop_id'] == row['id'] ||
                          (record['crop_id'] == null &&
                              (nextStart == null ||
                                  (record['harvest_date'] as String).compareTo(
                                        nextStart,
                                      ) <
                                      0) &&
                              (record['harvest_date'] as String).compareTo(
                                    row['stocking_date'] as String,
                                  ) >=
                                  0 &&
                              (row['closed_at'] == null ||
                                  (record['harvest_date'] as String).compareTo(
                                        (row['closed_at'] as String).substring(
                                          0,
                                          10,
                                        ),
                                      ) <=
                                      0))),
                )
                .toList();
        final days = harvests.map((r) => r['harvest_date'] as String).toList()
          ..sort();
        row['harvest_date'] = days.lastOrNull;
        row['total_harvest_kg'] = harvests.fold<double>(
          0,
          (sum, r) => sum + (r['weight_kg'] as num).toDouble(),
        );
      }
    }
    final result = rows.map(PondCycle.fromRow).toList()
      ..sort((a, b) {
        final date = b.stockingDate.compareTo(a.stockingDate);
        return date == 0 ? a.id.compareTo(b.id) : date;
      });
    return result;
  }

  Future<double?> cropTotalFeedKg(String pondId) async =>
      (await cropFeedBreakdown(pondId))?.totalKg;

  Future<int> shiftedOutPl(String pondId) async {
    if (demo) {
      final prefs = await SharedPreferences.getInstance();
      final pond = (prefs.getStringList(QuickInputRepository.pondsKey) ?? [])
          .map((raw) => jsonDecode(raw) as Map<String, dynamic>)
          .where((row) => row['id'] == pondId)
          .firstOrNull;
      final start = pond?['stocking_date'] as String?;
      if (start == null) return 0;
      return (prefs.getStringList(_demoTransfersKey) ?? const <String>[])
          .map((raw) => jsonDecode(raw) as Map<String, dynamic>)
          .where(
            (row) =>
                row['source_pond_id'] == pondId &&
                (row['shift_date'] as String).compareTo(start) >= 0,
          )
          .fold<int>(0, (sum, row) => sum + (row['pl_shifted'] as num).toInt());
    }
    final crop = await _db
        .from('pond_crop_cycles')
        .select('id')
        .eq('pond_id', pondId)
        .order('stocking_date', ascending: false)
        .limit(1)
        .maybeSingle();
    if (crop == null) return 0;
    final rows = await _allRows(
      (startRow, endRow) => _db
          .from('pond_nursery_transfers')
          .select('pl_shifted')
          .eq('source_crop_id', crop['id'])
          .order('shift_date')
          .order('id')
          .range(startRow, endRow),
    );
    return rows.fold<int>(
      0,
      (sum, row) => sum + (row['pl_shifted'] as num).toInt(),
    );
  }

  Future<PondCropFeedBreakdown?> cropFeedBreakdown(String pondId) async {
    if (demo) return _demoCropFeedBreakdown(pondId);

    final pond = await _db
        .from('ponds')
        .select('stocking_date')
        .eq('id', pondId)
        .maybeSingle();
    final start = pond?['stocking_date'] as String?;
    if (start == null) return null;

    final crop = await _db
        .from('pond_crop_cycles')
        .select('id')
        .eq('pond_id', pondId)
        .order('stocking_date', ascending: false)
        .limit(1)
        .maybeSingle();
    final cropId = crop?['id'] as String?;
    if (cropId == null) {
      throw const FormatException('The pond crop could not be found.');
    }

    final feedRows = await _allRows(
      (startRow, endRow) => _db
          .from('pond_feed_entries')
          .select('quantity_kg')
          .eq('pond_id', pondId)
          .gte('feed_date', start)
          .order('feed_date')
          .order('session_number')
          .range(startRow, endRow),
    );
    final transferRows = await _allRows(
      (startRow, endRow) => _db
          .from('pond_nursery_transfers')
          .select(
            'source_pond_id,source_crop_id,destination_pond_id,destination_crop_id,inherited_feed_kg',
          )
          .or('source_pond_id.eq.$pondId,destination_pond_id.eq.$pondId')
          .order('shift_date')
          .order('id')
          .range(startRow, endRow),
    );
    final actual = feedRows.fold<double>(
      0,
      (sum, row) => sum + (row['quantity_kg'] as num).toDouble(),
    );
    var carriedIn = 0.0;
    var transferredOut = 0.0;
    for (final row in transferRows) {
      final amount = (row['inherited_feed_kg'] as num).toDouble();
      if (row['destination_crop_id'] == cropId) carriedIn += amount;
      if (row['source_crop_id'] == cropId) transferredOut += amount;
    }
    return PondCropFeedBreakdown(
      actualFeedKg: actual,
      carriedInKg: carriedIn,
      transferredOutKg: transferredOut,
    );
  }

  Future<PondCropFeedBreakdown?> _demoCropFeedBreakdown(String pondId) async {
    final prefs = await SharedPreferences.getInstance();
    final ponds =
        prefs.getStringList(QuickInputRepository.pondsKey) ?? const [];
    String? start;
    for (final raw in ponds) {
      final pond = jsonDecode(raw) as Map<String, dynamic>;
      if (pond['id'] == pondId) {
        start = pond['stocking_date'] as String?;
        break;
      }
    }
    if (start == null) return null;
    var actual = 0.0;
    for (final raw
        in prefs.getStringList(QuickInputRepository.feedKey) ??
            const <String>[]) {
      final row = jsonDecode(raw) as Map<String, dynamic>;
      if (row['pond_id'] == pondId &&
          (row['feed_date'] as String).compareTo(start) >= 0) {
        actual += (row['quantity_kg'] as num).toDouble();
      }
    }
    var carriedIn = 0.0;
    var transferredOut = 0.0;
    for (final raw in prefs.getStringList(_demoTransfersKey) ?? const []) {
      final row = jsonDecode(raw) as Map<String, dynamic>;
      final shiftDate = row['shift_date'] as String?;
      if (shiftDate == null || shiftDate.compareTo(start) < 0) continue;
      final amount = (row['inherited_feed_kg'] as num?)?.toDouble() ?? 0;
      if (row['destination_pond_id'] == pondId) carriedIn += amount;
      if (row['source_pond_id'] == pondId) transferredOut += amount;
    }
    return PondCropFeedBreakdown(
      actualFeedKg: actual,
      carriedInKg: carriedIn,
      transferredOutKg: transferredOut,
    );
  }

  Future<List<Map<String, dynamic>>> _allRows(
    Future<List<Map<String, dynamic>>> Function(int start, int end) page,
  ) async {
    const pageSize = 1000;
    final result = <Map<String, dynamic>>[];
    while (true) {
      final rows = await page(result.length, result.length + pageSize - 1);
      result.addAll(rows);
      if (rows.length < pageSize) return result;
    }
  }
}
