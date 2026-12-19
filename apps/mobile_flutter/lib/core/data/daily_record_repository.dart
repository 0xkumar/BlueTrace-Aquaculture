import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import '../domain/crop_feed_accounting.dart';
import 'feeding_tray_repository.dart';
import 'quick_input_repository.dart';
import 'seed_repository.dart';
import 'session_provider.dart';
import 'pond_preparation_repository.dart';

enum DailyRecordKind {
  feed,
  treatment,
  tray,
  sampling,
  harvest,
  water,
  microbiology,
}

typedef DailyRecordDatesKey = ({QuickPond pond, DailyRecordKind kind});
typedef DailyRecordDayKey = ({
  QuickPond pond,
  DailyRecordKind kind,
  DateTime date,
});
typedef _RecordRows = Map<DailyRecordKind, List<Map<String, dynamic>>>;

final dailyRecordRepositoryProvider = Provider((ref) {
  ref.watch(authUserIdProvider);
  final quick = ref.watch(quickInputRepositoryProvider);
  return DailyRecordRepository(demo: quick.demo, client: quick.client);
});

final dailyRecordDatesProvider = FutureProvider.autoDispose
    .family<List<DateTime>, DailyRecordDatesKey>(
      (ref, key) => ref
          .watch(dailyRecordRepositoryProvider)
          .recordedDates(key.pond, key.kind),
      retry: (_, _) => null,
    );

final latestDailyRecordProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, DailyRecordDayKey>(
      (ref, key) => ref
          .watch(dailyRecordRepositoryProvider)
          .latestForDate(key.pond, key.kind, key.date),
      retry: (_, _) => null,
    );

/// All editable records on a date, including legacy duplicate harvests that
/// must remain accessible for correction or deletion.
final dailyRecordRowsProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, DailyRecordDayKey>(
      (ref, key) => ref
          .watch(dailyRecordRepositoryProvider)
          .recordsForDate(key.pond, key.kind, key.date),
      retry: (_, _) => null,
    );

/// Saved inputs for Daily Records. All live reads use the existing authorized
/// cycle-history RPC: legacy feed, treatment and sampling rows have permanent
/// cycle links that are deliberately not readable directly by clients.
class DailyRecordRepository {
  DailyRecordRepository({bool? demo, this.client, DateTime Function()? now})
    : demo = demo ?? AppConfig.demoMode,
      _now = now ?? DateTime.now;

  final bool demo;
  final SupabaseClient? client;
  final DateTime Function() _now;
  final _inflight = <String, Future<_RecordRows>>{};
  SupabaseClient get _db => client ?? Supabase.instance.client;

  /// A successful write must not join a snapshot that started before it.
  /// Existing callers can finish; subsequent reads start a fresh snapshot.
  void invalidatePond(String pondId) {
    _inflight.removeWhere((key, _) => key.startsWith('$pondId:'));
  }

  static const _sections = {
    DailyRecordKind.feed: 'feeds',
    DailyRecordKind.treatment: 'applications',
    DailyRecordKind.tray: 'trays',
    DailyRecordKind.sampling: 'counts',
    DailyRecordKind.harvest: 'harvests',
    DailyRecordKind.water: 'water_reports',
    DailyRecordKind.microbiology: 'microbiology_reports',
  };
  static const _demoKeys = {
    DailyRecordKind.feed: QuickInputRepository.feedKey,
    DailyRecordKind.treatment: 'aqualedger.demo.applications.v1',
    DailyRecordKind.tray: FeedingTrayRepository.demoKey,
    DailyRecordKind.sampling: 'aqualedger.demo.counts.v1',
    DailyRecordKind.harvest: 'aqualedger.demo.pond_harvest_records.v1',
    DailyRecordKind.water: 'aqualedger.demo.pond_water_reports.v1',
    DailyRecordKind.microbiology: 'aqualedger.demo.pond_vibrio_reports.v1',
  };

  Future<List<DateTime>> recordedDates(
    QuickPond pond,
    DailyRecordKind kind,
  ) async {
    final rows = (await _records(pond))[kind] ?? const [];
    return rows
        .map((row) => _recordDate(kind, row))
        .whereType<DateTime>()
        .toSet()
        .toList()
      ..sort((a, b) => b.compareTo(a));
  }

  Future<Map<String, dynamic>?> latestForDate(
    QuickPond pond,
    DailyRecordKind kind,
    DateTime date,
  ) async {
    return (await recordsForDate(pond, kind, date)).firstOrNull;
  }

  Future<List<Map<String, dynamic>>> recordsForDate(
    QuickPond pond,
    DailyRecordKind kind,
    DateTime date,
  ) async {
    final day = _dateOnly(date);
    if (!_dateInCycle(pond, day)) return [];
    final rows = ((await _records(pond))[kind] ?? const [])
        .where((row) => _recordDate(kind, row) == day)
        .toList();
    if (rows.isEmpty) return [];
    // In demo mode older rows lack timestamps; the last stored input wins.
    final ranked = rows.indexed.toList()
      ..sort((a, b) {
        for (final key in ['saved_at', 'created_at']) {
          DateTime? timestamp(Map<String, dynamic> row) => key == 'saved_at'
              ? DateTime.tryParse(row['updated_at']?.toString() ?? '') ??
                    DateTime.tryParse(row['created_at']?.toString() ?? '')
              : DateTime.tryParse(row[key]?.toString() ?? '');
          final left = timestamp(a.$2);
          final right = timestamp(b.$2);
          final order = (right?.microsecondsSinceEpoch ?? -1).compareTo(
            left?.microsecondsSinceEpoch ?? -1,
          );
          if (order != 0) return order;
        }
        return b.$1.compareTo(a.$1);
      });
    return ranked.map((r) => Map<String, dynamic>.from(r.$2)).toList();
  }

  Future<_RecordRows> _records(QuickPond pond) async {
    if ((!pond.active && pond.supportsPreparation)) {
      final history = await PondPreparationRepository(
        demo: demo,
        client: client,
      ).history(pond.id);
      return {
        for (final kind in [
          DailyRecordKind.treatment,
          DailyRecordKind.water,
          DailyRecordKind.microbiology,
        ])
          kind: (history[_sections[kind]] as List? ?? const [])
              .whereType<Map>()
              .map((r) => Map<String, dynamic>.from(r))
              .toList(),
      };
    }
    if (pond.stockingDate == null || pond.firstRecordDate == null) return {};
    final key =
        '${pond.id}:${seedDate(pond.stockingDate!)}:'
        '${pond.data['current_crop_id']}:${pond.closedAt}';
    final pending = _inflight[key];
    if (pending != null) return pending;
    final future = demo ? _demoRecords(pond) : _liveRecords(pond);
    _inflight[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inflight[key], future)) _inflight.remove(key);
    }
  }

  Future<_RecordRows> _liveRecords(QuickPond pond) async {
    try {
      var query = _db
          .from('pond_crop_cycles')
          .select('id,pond_id,stocking_date')
          .eq('pond_id', pond.id)
          .eq('stocking_date', seedDate(pond.stockingDate!));
      final suppliedCrop = pond.data['current_crop_id'];
      if (suppliedCrop is String) query = query.eq('id', suppliedCrop);
      final crop = await query
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (crop == null) return {};
      final cropId = crop['id'] as String;
      final response = await _db
          .rpc(
            'get_pond_cycle_history',
            params: {'p_pond': pond.id, 'p_crop': cropId},
          )
          .timeout(const Duration(seconds: 20));
      if (response is! Map ||
          response['cycle'] is! Map ||
          response['cycle']['id'] != cropId ||
          response['cycle']['pond_id'] != pond.id) {
        throw const FormatException(
          'Saved records could not be verified. Retry loading this pond.',
        );
      }
      return {
        for (final kind in DailyRecordKind.values)
          kind: (response[_sections[kind]] as List? ?? const [])
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .where((row) => _belongs(row, pond, kind, cropId))
              .map(
                (row) => kind == DailyRecordKind.harvest
                    ? <String, dynamic>{
                        ...row,
                        '_can_view_financials':
                            response['can_view_financials'] as bool? ??
                            row.containsKey('price_per_kg'),
                      }
                    : row,
              )
              .toList(),
      };
    } on TimeoutException {
      throw const FormatException(
        'Saved records are taking too long to load. Try again.',
      );
    } on PostgrestException catch (error) {
      if ({'42501', '403', '401'}.contains(error.code)) {
        throw const FormatException(
          'You do not have access to this pond’s saved records.',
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
          'Apply the latest database update to load saved records.',
        );
      }
      rethrow;
    }
  }

  Future<_RecordRows> _demoRecords(QuickPond pond) async {
    final prefs = await SharedPreferences.getInstance();
    List<Map<String, dynamic>> read(String key) =>
        (prefs.getStringList(key) ?? const [])
            .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
            .toList();
    // Persist identity/revision for legacy local observations before editing.
    for (final (key, dayKey) in [
      ('aqualedger.demo.counts.v1', 'sample_date'),
      ('aqualedger.demo.pond_harvest_records.v1', 'harvest_date'),
    ]) {
      final observations = read(key);
      var migrated = false;
      for (final (index, row) in observations.indexed) {
        if (row['id'] == null) {
          row['id'] = const Uuid().v5(
            Namespace.url.value,
            '$key:${row['pond_id']}:${row[dayKey]}:$index',
          );
          migrated = true;
        }
        if (row['updated_at'] == null) {
          row['updated_at'] = row['created_at'] ?? 'legacy-${row['id']}';
          migrated = true;
        }
      }
      if (migrated &&
          !await prefs.setStringList(
            key,
            observations.map(jsonEncode).toList(),
          )) {
        throw const FormatException(
          'Could not load saved observations on this device. Try again.',
        );
      }
    }
    final crop = read(QuickInputRepository.cyclesKey)
        .where(
          (row) =>
              row['pond_id'] == pond.id &&
              row['stocking_date'] == seedDate(pond.stockingDate!),
        )
        .lastOrNull;
    final cropId =
        pond.data['current_crop_id'] as String? ??
        crop?['id'] as String? ??
        'legacy-${pond.id}';
    final deleted =
        (prefs.getStringList('aqualedger.demo.deleted-pond-records.v1') ??
                const [])
            .toSet();
    return {
      for (final kind in DailyRecordKind.values)
        kind: read(_demoKeys[kind]!)
            .where(
              (row) =>
                  !deleted.contains(row['id']) &&
                  _belongs(row, pond, kind, cropId),
            )
            .map(
              (row) => kind == DailyRecordKind.harvest
                  ? <String, dynamic>{...row, '_can_view_financials': true}
                  : row,
            )
            .toList(),
    };
  }

  bool _belongs(
    Map<String, dynamic> row,
    QuickPond pond,
    DailyRecordKind kind,
    String cropId,
  ) {
    if (row['pond_id'] != pond.id ||
        row['deleted'] == true ||
        row['deleted_at'] != null ||
        // Sampling and feed use the pond/date identity for local crops that
        // predate an explicit cycle ID. Read that identity as well as the
        // saved cycle ID used by harvest and report writers.
        (row['crop_id'] != null &&
            row['crop_id'] != cropId &&
            row['crop_id'] != demoCropId(pond.data)) ||
        (kind == DailyRecordKind.harvest &&
            row['source'] == 'DEAL_FINALIZATION')) {
      return false;
    }
    final day = _recordDate(kind, row);
    if (day == null) return false;
    if (row['crop_id'] == null && row['preparation_id'] != null) {
      return false;
    }
    if (row['crop_id'] == null &&
        pond.stockingDate != null &&
        day.isBefore(_dateOnly(pond.stockingDate!))) {
      return false;
    }
    return _dateInCycle(pond, day);
  }

  bool _dateInCycle(QuickPond pond, DateTime day) {
    final first = pond.recordFirstDate(preparation: true);
    final end = pond.active || pond.supportsPreparation || pond.closedAt == null
        ? _indiaDay(_now())
        : _indiaDay(pond.closedAt!);
    return first != null &&
        !day.isBefore(_dateOnly(first)) &&
        !day.isAfter(end);
  }

  DateTime? _recordDate(DailyRecordKind kind, Map<String, dynamic> row) {
    final key = switch (kind) {
      DailyRecordKind.feed => 'feed_date',
      DailyRecordKind.treatment => 'treatment_date',
      DailyRecordKind.tray => 'feeding_date',
      DailyRecordKind.sampling => 'sample_date',
      DailyRecordKind.harvest => 'harvest_date',
      DailyRecordKind.water || DailyRecordKind.microbiology => 'report_date',
    };
    final value = DateTime.tryParse(row[key]?.toString() ?? '');
    if (value != null) return _dateOnly(value);
    final legacy = switch (kind) {
      DailyRecordKind.treatment => row['application_date'],
      DailyRecordKind.tray => row['feeding_at'],
      _ => null,
    };
    final timestamp = DateTime.tryParse(legacy?.toString() ?? '');
    return timestamp == null ? null : _indiaDay(timestamp);
  }

  static DateTime _dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);
  static DateTime _indiaDay(DateTime date) =>
      _dateOnly(date.toUtc().add(const Duration(hours: 5, minutes: 30)));
}
