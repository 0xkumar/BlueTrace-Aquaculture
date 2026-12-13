import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'pond_overview_repository.dart';
import 'quick_input_repository.dart';
import 'seed_repository.dart';
import '../domain/store_pl_purchase.dart' show storePlToday;
import 'pond_preparation_repository.dart';

const otherExpenseTypes = [
  'Labour',
  'Electricity',
  'Machinery repairs',
  'Generator costs',
];

final otherExpensesRepositoryProvider = Provider(
  (ref) => OtherExpensesRepository(ref.watch(quickInputRepositoryProvider)),
);

class OtherExpenseContext {
  const OtherExpenseContext(this.cycleId, this.firstDate, this.rows);
  final String? cycleId;
  final DateTime firstDate;
  final List<Map<String, dynamic>> rows;
}

class OtherExpensesRepository {
  OtherExpensesRepository(this.repo);
  final QuickInputRepository repo;
  static const demoKey = 'aqualedger.demo.daily_other_expenses.v1';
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

  Future<T> _live<T>(Future<T> Function() action) async {
    try {
      return await action().timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const FormatException(
        'Expenses are taking too long. Your draft is kept; retry saving or reload.',
      );
    } on PostgrestException catch (error) {
      if (['PGRST202', 'PGRST204', '42703', '42883'].contains(error.code)) {
        throw const FormatException(
          'Other Expenses needs the latest database update. Apply the Other Expenses update and retry.',
        );
      }
      throw FormatException(error.message);
    }
  }

  Future<OtherExpenseContext> load(QuickPond pond) async {
    if (!repo.demo) {
      return _live(() async {
        final raw = Map<String, dynamic>.from(
          await repo.db.rpc(
                'get_other_expense_input',
                params: {'p_pond': pond.id},
              )
              as Map,
        );
        return OtherExpenseContext(
          raw['cycle_id'] as String?,
          DateTime.parse(raw['first_record_date'] as String),
          (raw['expenses'] as List)
              .map((row) => Map<String, dynamic>.from(row as Map))
              .toList(),
        );
      });
    }
    final current = (await repo.ponds())
        .where((p) => p.id == pond.id)
        .firstOrNull;
    if (current == null || (!current.active && !current.supportsPreparation)) {
      throw const FormatException('Start a running pond cycle first.');
    }
    final cycle = (await PondOverviewRepository(
      demo: true,
    ).cycles(pond.id)).where((c) => c.isRunning).firstOrNull;
    if (cycle == null && current.active) {
      throw const FormatException('This pond cycle is unavailable. Reload.');
    }
    final rows = _rows(await SharedPreferences.getInstance())
        .where(
          (row) =>
              row['pond_id'] == pond.id &&
              row['crop_id'] == cycle?.id &&
              (cycle != null || row['preparation_id'] != null) &&
              row['deleted'] != true,
        )
        .toList();
    return OtherExpenseContext(
      cycle?.id,
      current.recordFirstDate(preparation: true)!,
      rows,
    );
  }

  static List<Map<String, dynamic>> _rows(SharedPreferences prefs) =>
      (prefs.getStringList(demoKey) ?? [])
          .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
          .toList();

  static void validateEntry(Map<String, dynamic> entry) {
    final type = (entry['type'] as String? ?? '').trim();
    final amount = entry['amount'] as num?;
    final note = (entry['note'] as String? ?? '').trim();
    if (type.isEmpty || type.length > 80 || type == 'Enter Manually') {
      throw const FormatException(
        'Enter an expense type of up to 80 characters.',
      );
    }
    if (amount == null ||
        !amount.isFinite ||
        amount <= 0 ||
        amount > 999999999.99 ||
        ((amount * 100).roundToDouble() - amount * 100).abs() > .00001) {
      throw const FormatException(
        'Enter an amount above ₹0, with up to 2 decimals.',
      );
    }
    if (note.length > 300) {
      throw const FormatException('Keep the note within 300 characters.');
    }
  }

  Future<List<Map<String, dynamic>>> save({
    required QuickPond pond,
    required String? cycleId,
    required DateTime date,
    required List<Map<String, dynamic>> entries,
  }) async {
    if (entries.isEmpty ||
        entries.length > 50 ||
        entries.map((e) => e['id']).toSet().length != entries.length) {
      throw const FormatException(
        'Save between 1 and 50 different expenses at a time.',
      );
    }
    for (final entry in entries) {
      validateEntry(entry);
    }
    final day = seedDate(date);
    if (!repo.demo) {
      return _live(
        () async =>
            (await repo.db.rpc(
                      'save_other_expense_inputs',
                      params: {
                        'p_pond': pond.id,
                        'p_crop': cycleId,
                        'p_date': day,
                        'p_entries': entries,
                      },
                    )
                    as List)
                .map((row) => Map<String, dynamic>.from(row as Map))
                .toList(),
      );
    }
    return _serialized(() async {
      final context = await load(pond);
      final today = storePlToday();
      if (context.cycleId != cycleId ||
          date.isBefore(context.firstDate) ||
          day.compareTo(seedDate(today)) > 0) {
        throw const FormatException(
          'This cycle or expense date changed. Reload before saving.',
        );
      }
      final prefs = await SharedPreferences.getInstance();
      final rows = _rows(prefs);
      final result = <Map<String, dynamic>>[];
      for (final entry in entries) {
        final old = rows.where((row) => row['id'] == entry['id']).firstOrNull;
        final type = (entry['type'] as String).trim();
        final note = (entry['note'] as String? ?? '').trim();
        if (old != null) {
          if (old['pond_id'] != pond.id ||
              old['crop_id'] != cycleId ||
              old['deleted'] == true) {
            throw const FormatException(
              'This expense was removed or belongs to another cycle. Reload.',
            );
          }
          if (old['expense_date'] == day &&
              old['daily_input_type'] == type &&
              old['amount'] == entry['amount'] &&
              (old['description'] ?? '') == note) {
            result.add({...old});
            continue;
          }
          if (entry['revision'] == null ||
              old['updated_at'] != entry['revision']) {
            throw const FormatException(
              'This expense changed elsewhere. Reload before editing.',
            );
          }
        } else if (entry['revision'] != null) {
          throw const FormatException(
            'This expense was removed elsewhere. Reload.',
          );
        }
        final saved = <String, dynamic>{
          'id': entry['id'],
          'pond_id': pond.id,
          'crop_id': cycleId,
          if (pond.supportsPreparation &&
              (!pond.active || date.isBefore(pond.stockingDate!)))
            'preparation_id': await PondPreparationRepository.ensureDemo(
              prefs,
              pondId: pond.id,
              cropId: cycleId,
            ),
          if (old?['preparation_id'] != null)
            'preparation_id': old!['preparation_id'],
          'expense_date': day,
          'category': 'Other expenses',
          'daily_input_type': type,
          'description': note,
          'amount': entry['amount'],
          'created_at':
              old?['created_at'] ?? DateTime.now().toUtc().toIso8601String(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        };
        rows.removeWhere((row) => row['id'] == entry['id']);
        rows.add(saved);
        result.add(saved);
      }
      if (!await prefs.setStringList(demoKey, rows.map(jsonEncode).toList())) {
        throw const FormatException(
          'Could not save expenses on this device. Retry.',
        );
      }
      return result;
    });
  }

  Future<void> delete(
    QuickPond pond,
    String? cycleId,
    Map<String, dynamic> original,
  ) async {
    if (!repo.demo) {
      return _live(() async {
        await repo.db.rpc(
          'delete_other_expense_input',
          params: {
            'p_pond': pond.id,
            'p_crop': cycleId,
            'p_entry': original['id'],
            'p_revision': original['updated_at'],
          },
        );
      });
    }
    await _serialized(() async {
      final context = await load(pond);
      if (context.cycleId != cycleId) {
        throw const FormatException('This cycle changed. Reload.');
      }
      final prefs = await SharedPreferences.getInstance();
      final rows = _rows(prefs);
      final old = rows.where((row) => row['id'] == original['id']).firstOrNull;
      if (old == null || old['deleted'] == true) return;
      if (old['pond_id'] != pond.id ||
          old['crop_id'] != cycleId ||
          old['updated_at'] != original['updated_at']) {
        throw const FormatException(
          'This expense changed elsewhere. Reload before deleting.',
        );
      }
      old['deleted'] = true;
      if (!await prefs.setStringList(demoKey, rows.map(jsonEncode).toList())) {
        throw const FormatException('Could not delete the expense. Retry.');
      }
    });
  }
}
