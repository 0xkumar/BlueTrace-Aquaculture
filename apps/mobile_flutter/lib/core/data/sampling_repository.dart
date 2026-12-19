import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/count_protocol.dart';
import '../domain/crop_feed_accounting.dart';
import 'quick_input_repository.dart';
import 'seed_repository.dart';

final samplingRepositoryProvider = Provider(
  (ref) => SamplingRepository(ref.watch(quickInputRepositoryProvider)),
);

/// One measured sample per pond/day. Edits and deletes identify the saved
/// observation, rather than replacing whichever row happens to occupy a date.
class SamplingRepository {
  SamplingRepository(this.repo);
  final QuickInputRepository repo;
  static const demoKey = 'aqualedger.demo.counts.v1';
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

  Future<Map<String, dynamic>> save({
    required QuickPond pond,
    required String id,
    required DateTime date,
    required double count,
    required String notes,
    Map<String, dynamic>? original,
  }) async {
    PondCountProtocol.validateSampleCount(count);
    _validate(pond, date);
    if (!repo.demo) {
      try {
        final result = await repo.db.rpc(
          'save_sampling_observation',
          params: {
            'p_pond': pond.id,
            'p_entry': id,
            'p_date': seedDate(date),
            'p_count': count,
            'p_notes': notes.trim(),
            'p_expected_revision': original?['updated_at'],
          },
        );
        return Map<String, dynamic>.from(result as Map);
      } on PostgrestException catch (e) {
        if (['PGRST202', 'PGRST204', '42703'].contains(e.code)) {
          throw const FormatException(
            'Sampling needs the latest database update. Apply the sampling update and retry.',
          );
        }
        rethrow;
      }
    }
    return _serialized(() async {
      final prefs = await SharedPreferences.getInstance();
      final rows = _rows(prefs);
      if (rows.any((r) => r['id'] == id && r['deleted'] == true)) {
        throw const FormatException(
          'This sample was deleted elsewhere. Reload before adding a new observation.',
        );
      }
      final old = original == null ? null : _original(rows, pond, original);
      if (original != null && (old == null || !_same(old, original))) {
        throw const FormatException(
          'This sample changed elsewhere. Reload before editing it.',
        );
      }
      if (rows.any(
        (r) =>
            r != old &&
            r['deleted'] != true &&
            (r['id'] == id ||
                recordBelongsToCrop(r, pond.data, 'sample_date') &&
                    r['sample_date'] == seedDate(date)),
      )) {
        throw const FormatException(
          'A sample already exists for this date. Reload before editing it.',
        );
      }
      final result = <String, dynamic>{
        ...?old,
        'id': id,
        'pond_id': pond.id,
        'sample_date': seedDate(date),
        'count_value': count,
        'notes': notes.trim(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'crop_id': demoCropId(pond.data),
      };
      if (old != null) rows.remove(old);
      rows.add(result);
      if (!await prefs.setStringList(demoKey, rows.map(jsonEncode).toList())) {
        throw const FormatException('Could not save this sample. Try again.');
      }
      await prefs.remove('aqualedger.demo.pond-insights.v4.${pond.id}');
      return result;
    });
  }

  Future<void> delete(QuickPond pond, Map<String, dynamic> original) async {
    _validate(pond, DateTime.parse(original['sample_date'] as String));
    if (!repo.demo) {
      try {
        await repo.db.rpc(
          'delete_sampling_observation',
          params: {
            'p_pond': pond.id,
            'p_entry': original['id'],
            'p_expected_revision': original['updated_at'],
          },
        );
      } on PostgrestException catch (e) {
        if (['PGRST202', 'PGRST204', '42703'].contains(e.code)) {
          throw const FormatException(
            'Sampling needs the latest database update. Apply the sampling update and retry.',
          );
        }
        rethrow;
      }
      return;
    }
    await _serialized(() async {
      final prefs = await SharedPreferences.getInstance();
      final rows = _rows(prefs);
      final old = _original(rows, pond, original);
      if (old == null) return;
      if (!_same(old, original)) {
        throw const FormatException(
          'This sample changed elsewhere. Reload before deleting it.',
        );
      }
      // A tombstone is stored in the same write as the removal. Reads exclude
      // it, and stale editors cannot recreate its ID.
      old['deleted'] = true;
      if (!await prefs.setStringList(demoKey, rows.map(jsonEncode).toList())) {
        throw const FormatException('Could not delete this sample. Try again.');
      }
      await prefs.remove('aqualedger.demo.pond-insights.v4.${pond.id}');
    });
  }

  List<Map<String, dynamic>> _rows(SharedPreferences prefs) =>
      (prefs.getStringList(demoKey) ?? [])
          .map((s) => Map<String, dynamic>.from(jsonDecode(s) as Map))
          .toList();

  Map<String, dynamic>? _original(
    List<Map<String, dynamic>> rows,
    QuickPond pond,
    Map<String, dynamic> original,
  ) => rows
      .where(
        (r) =>
            recordBelongsToCrop(r, pond.data, 'sample_date') &&
            r['deleted'] != true &&
            (original['id'] == null
                ? r['sample_date'] == original['sample_date']
                : r['id'] == original['id']),
      )
      .firstOrNull;

  bool _same(Map<String, dynamic> row, Map<String, dynamic> original) =>
      row['updated_at'] == original['updated_at'] &&
      row['sample_date'] == original['sample_date'] &&
      row['count_value'] == original['count_value'] &&
      row['notes'] == original['notes'];

  void _validate(QuickPond pond, DateTime date) {
    final india = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    if (!pond.active ||
        pond.firstRecordDate == null ||
        date.isBefore(pond.firstRecordDate!) ||
        date.isAfter(DateTime(india.year, india.month, india.day))) {
      throw const FormatException(
        'Choose a sampling date during the active pond cycle.',
      );
    }
  }
}
