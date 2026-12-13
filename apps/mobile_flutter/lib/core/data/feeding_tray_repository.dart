import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/tray_observation.dart';
import 'quick_input_repository.dart';
import 'seed_repository.dart';

final feedingTrayRepositoryProvider = Provider(
  (ref) => FeedingTrayRepository(ref.watch(quickInputRepositoryProvider)),
);

final trayFeedChoicesProvider = FutureProvider.autoDispose
    .family<List<TrayFeedChoice>, ({String pondId, DateTime date})>(
      (ref, key) => ref
          .watch(feedingTrayRepositoryProvider)
          .feedChoicesFor(key.pondId, key.date),
    );

class FeedingTrayRepository {
  FeedingTrayRepository(this.repo);
  final QuickInputRepository repo;
  static const demoKey = 'aqualedger.demo.pond_tray_checks.v1';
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

  Future<List<TrayObservation>> observations(
    QuickPond pond,
    DateTime date,
  ) async {
    List<Map<String, dynamic>> rows;
    if (repo.demo) {
      final prefs = await SharedPreferences.getInstance();
      rows = (prefs.getStringList(demoKey) ?? [])
          .map((s) => Map<String, dynamic>.from(jsonDecode(s)))
          .where((row) => row['pond_id'] == pond.id)
          .toList();
      // Older demo records stored exact times. Derive their date/sequence without changing them.
      rows.sort(
        (a, b) => '${a['feeding_at'] ?? a['created_at']}'.compareTo(
          '${b['feeding_at'] ?? b['created_at']}',
        ),
      );
      final numbers = <String, int>{};
      for (final row in rows) {
        final day =
            row['feeding_date'] ??
            seedDate(DateTime.parse(row['feeding_at']).toLocal());
        row['feeding_date'] = day;
        row['feed_number'] ??= (numbers[day] ?? 0) + 1;
        final n = row['feed_number'] as int;
        if (n > (numbers[day] ?? 0)) numbers[day] = n;
        row['updated_at'] ??= row['created_at'] ?? row['id'];
      }
    } else {
      rows = await repo.db
          .from('pond_tray_checks')
          .select()
          .eq('pond_id', pond.id)
          .eq('feeding_date', seedDate(date))
          .order('feed_number');
    }
    return rows
        .where(
          (r) => r['feeding_date'] == seedDate(date) && r['deleted'] != true,
        )
        .map(TrayObservation.fromJson)
        .toList()
      ..sort((a, b) => a.feedNumber.compareTo(b.feedNumber));
  }

  Future<List<TrayFeedChoice>> feedChoices(QuickPond pond, DateTime date) =>
      feedChoicesFor(pond.id, date);

  Future<List<TrayFeedChoice>> feedChoicesFor(
    String pondId,
    DateTime date,
  ) async {
    final day = await repo.feedDay(pondId, date);
    return day.rows
        .where(
          (row) =>
              (row['session_number'] as num).toInt() > 0 &&
              (row['quantity_kg'] as num) > 0,
        )
        .map(
          (row) => TrayFeedChoice(
            (row['session_number'] as num).toInt(),
            quantity: (row['quantity_kg'] as num).toDouble(),
            label: row['session_label'] == 'Daily balance'
                ? 'Earlier daily total'
                : null,
          ),
        )
        .toList()
      ..sort((a, b) => a.number.compareTo(b.number));
  }

  Future<void> _validate(QuickPond pond, List<TrayObservation> values) async {
    final india = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    if (!pond.active) {
      throw const FormatException('Start an active pond cycle first.');
    }
    if (values.isEmpty ||
        values.length > 100 ||
        values.map((v) => v.id).toSet().length != values.length ||
        values.map((v) => v.feedNumber).toSet().length != values.length ||
        values.map((v) => seedDate(v.date)).toSet().length != 1) {
      throw const FormatException(
        'Save distinct feed observations for one date.',
      );
    }
    final saved = await observations(pond, values.first.date);
    for (final value in values) {
      final original = saved.where((row) => row.id == value.id).firstOrNull;
      value.validate(
        pond.firstRecordDate!,
        DateTime(india.year, india.month, india.day),
        original?.readings.length ?? pond.trayCount,
      );
    }
  }

  // Kept for existing single-entry callers; the new form uses one atomic batch.
  Future<TrayObservation> save(QuickPond pond, TrayObservation value) async {
    await _validate(pond, [value]);
    if (!repo.demo) {
      final row = await repo.db.rpc(
        'save_feeding_tray_observation',
        params: {'p_pond': pond.id, 'p_entry': value.toJson()},
      );
      return TrayObservation.fromJson(Map<String, dynamic>.from(row as Map));
    }
    return (await _saveDemo(pond, [value], requireRecordedFeed: false)).single;
  }

  Future<List<TrayObservation>> saveAll(
    QuickPond pond,
    List<TrayObservation> values,
  ) async {
    await _validate(pond, values);
    if (!repo.demo) {
      final result = await repo.db.rpc(
        'save_feeding_tray_observations',
        params: {
          'p_pond': pond.id,
          'p_entries': values.map((v) => v.toJson()).toList(),
        },
      );
      return (result as List)
          .map(
            (row) =>
                TrayObservation.fromJson(Map<String, dynamic>.from(row as Map)),
          )
          .toList();
    }
    return _saveDemo(pond, values, requireRecordedFeed: true);
  }

  Future<void> delete(QuickPond pond, TrayObservation value) async {
    if (!repo.demo) {
      await repo.db.rpc(
        'delete_feeding_tray_observation',
        params: {
          'p_pond': pond.id,
          'p_entry': value.id,
          'p_expected_revision': value.revision,
        },
      );
      return;
    }
    await _serialized(() async {
      final india = DateTime.now().toUtc().add(
        const Duration(hours: 5, minutes: 30),
      );
      if (!pond.active ||
          pond.firstRecordDate == null ||
          value.date.isBefore(pond.firstRecordDate!) ||
          value.date.isAfter(DateTime(india.year, india.month, india.day))) {
        throw const FormatException(
          'Choose an observation during the active pond cycle.',
        );
      }
      final prefs = await SharedPreferences.getInstance();
      final rows = (prefs.getStringList(demoKey) ?? [])
          .map((s) => Map<String, dynamic>.from(jsonDecode(s)))
          .toList();
      final raw = rows.where((r) => r['id'] == value.id).firstOrNull;
      if (raw == null) return;
      if (raw['pond_id'] != pond.id) {
        throw const FormatException(
          'This observation belongs to another pond.',
        );
      }
      if (raw['deleted'] == true) return;
      final old = (await observations(
        pond,
        value.date,
      )).where((r) => r.id == value.id).firstOrNull;
      if (old == null ||
          value.revision == null ||
          old.revision != value.revision) {
        throw const FormatException(
          'This observation changed elsewhere. Reload before deleting it.',
        );
      }
      // Keep a tombstone in the same atomic write so a stale editor cannot restore it.
      raw['deleted'] = true;
      if (!await prefs.setStringList(demoKey, rows.map(jsonEncode).toList())) {
        throw const FormatException(
          'Could not delete on this device. Try again.',
        );
      }
    });
  }

  Future<List<TrayObservation>> _saveDemo(
    QuickPond pond,
    List<TrayObservation> values, {
    required bool requireRecordedFeed,
  }) => _serialized(() async {
    final prefs = await SharedPreferences.getInstance();
    final rows = (prefs.getStringList(demoKey) ?? [])
        .map((s) => Map<String, dynamic>.from(jsonDecode(s)))
        .toList();
    final sameDay = await observations(pond, values.first.date);
    final choices = requireRecordedFeed
        ? await feedChoices(pond, values.first.date)
        : <TrayFeedChoice>[];
    final saved = <TrayObservation>[];
    for (final value in values) {
      if (rows.any((r) => r['id'] == value.id && r['deleted'] == true)) {
        throw const FormatException(
          'This observation was deleted elsewhere. Reload before adding a new observation.',
        );
      }
      final old = sameDay.where((r) => r.id == value.id).firstOrNull;
      if (rows.any(
            (r) =>
                r['id'] == value.id &&
                (r['pond_id'] != pond.id ||
                    old == null ||
                    !requireRecordedFeed && old.feedNumber != value.feedNumber),
          ) ||
          sameDay.any(
            (r) =>
                r.feedNumber == value.feedNumber &&
                !values.any((v) => v.id == r.id),
          )) {
        throw const FormatException(
          'Another tray observation was added. Reload this date before saving.',
        );
      }
      if (requireRecordedFeed &&
          (old == null || old.feedNumber != value.feedNumber) &&
          !choices.any((f) => f.number == value.feedNumber)) {
        throw const FormatException(
          'Select a feed recorded for this pond and date.',
        );
      }
      final same =
          old != null &&
          old.feedNumber == value.feedNumber &&
          old.minutes == value.minutes &&
          old.readings.map((r) => r.code).join(',') ==
              value.readings.map((r) => r.code).join(',');
      if (old != null && old.revision != value.revision && !same) {
        throw const FormatException(
          'This observation changed elsewhere. Reload before editing it.',
        );
      }
      final raw = {
        ...value.toJson(),
        'pond_id': pond.id,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      rows.removeWhere((r) => r['id'] == value.id);
      rows.add(raw);
      saved.add(TrayObservation.fromJson(raw));
    }
    if (!await prefs.setStringList(demoKey, rows.map(jsonEncode).toList())) {
      throw const FormatException('Could not save on this device. Try again.');
    }
    return saved;
  });
}
