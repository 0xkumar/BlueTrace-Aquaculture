import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// Preparation is a pond-owned period, not a stocked or fabricated crop.
/// Its canonical records remain in the existing treatment/expense/lab ledgers.
class PondPreparationRepository {
  PondPreparationRepository({required this.demo, this.client});
  final bool demo;
  final SupabaseClient? client;
  SupabaseClient get _db => client ?? Supabase.instance.client;

  static const demoKey = 'aqualedger.demo.pond_preparations.v1';
  static const recordKeys = {
    'applications': 'aqualedger.demo.applications.v1',
    'expenses': 'aqualedger.demo.daily_other_expenses.v1',
    'water_reports': 'aqualedger.demo.pond_water_reports.v1',
    'microbiology_reports': 'aqualedger.demo.pond_vibrio_reports.v1',
  };

  static List<Map<String, dynamic>> readRows(
    SharedPreferences prefs,
    String key,
  ) => (prefs.getStringList(key) ?? const [])
      .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
      .toList();

  static Future<void> writeRows(
    SharedPreferences prefs,
    String key,
    List<Map<String, dynamic>> rows,
  ) async {
    if (!await prefs.setStringList(key, rows.map(jsonEncode).toList())) {
      throw const FormatException('Could not save preparation. Retry saving.');
    }
  }

  Future<Map<String, Map<String, dynamic>>> summaries() async {
    if (!demo) {
      try {
        final rows = await _db.rpc('get_pond_preparation_summaries') as List;
        return {
          for (final row in rows.whereType<Map>())
            row['pond_id'] as String: {
              ...Map<String, dynamic>.from(row),
              'preparation_supported': true,
            },
        };
      } on PostgrestException catch (error) {
        // Older databases keep their existing running-crop behavior until the
        // additive preparation migration is installed.
        if (['PGRST202', '42883'].contains(error.code)) return {};
        rethrow;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await _bindDemoStockedPonds(prefs);
    final ponds = readRows(prefs, 'aqualedger.demo.ponds.v1');
    final sessions = readRows(prefs, demoKey);
    return {
      for (final pond in ponds)
        pond['id'] as String: _demoSummary(prefs, pond, sessions),
    };
  }

  static bool _running(Map<String, dynamic> pond) =>
      (pond['status'] ?? 'ACTIVE') == 'ACTIVE' &&
      pond['stocking_date'] != null &&
      ((pond['purchased_pl'] as num? ?? 0) + (pond['bonus_pl'] as num? ?? 0)) >
          0;

  static String? _demoCropId(
    SharedPreferences prefs,
    Map<String, dynamic> pond,
  ) =>
      pond['current_crop_id'] as String? ??
      readRows(prefs, 'aqualedger.demo.pond_crop_cycles.v1')
              .where(
                (c) =>
                    c['pond_id'] == pond['id'] &&
                    c['closed_at'] == null &&
                    c['stocking_date'] == pond['stocking_date'],
              )
              .lastOrNull?['id']
          as String?;

  static String _floor(
    SharedPreferences prefs,
    String pondId, {
    String? cropId,
  }) {
    final dates =
        readRows(prefs, 'aqualedger.demo.pond_crop_cycles.v1')
            .where((row) => row['pond_id'] == pondId && row['id'] != cropId)
            .map((row) => row['closed_at'] as String?)
            .whereType<String>()
            .map((value) {
              final local = DateTime.parse(
                value,
              ).toUtc().add(const Duration(hours: 5, minutes: 30));
              return local.toIso8601String().substring(0, 10);
            })
            .toList()
          ..sort();
    return dates.lastOrNull ?? '2000-01-01';
  }

  static Map<String, dynamic> _demoSummary(
    SharedPreferences prefs,
    Map<String, dynamic> pond,
    List<Map<String, dynamic>> sessions,
  ) {
    final running = _running(pond);
    final cropId = running ? _demoCropId(prefs, pond) : null;
    final session = sessions
        .where((s) => s['pond_id'] == pond['id'] && s['crop_id'] == cropId)
        .firstOrNull;
    var count = 0;
    var cost = 0.0;
    if (session != null) {
      for (final entry in recordKeys.entries) {
        for (final row in readRows(prefs, entry.value).where(
          (r) => r['preparation_id'] == session['id'] && r['deleted'] != true,
        )) {
          count++;
          if (entry.key == 'applications' || entry.key == 'expenses') {
            cost += (row['amount'] as num? ?? 0).toDouble();
          }
        }
      }
    }
    return {
      'pond_id': pond['id'],
      'current_crop_id': cropId,
      'preparation_id': session?['id'],
      'preparation_first_date':
          session?['first_record_date'] ??
          _floor(prefs, pond['id'] as String, cropId: cropId),
      'preparation_record_count': count,
      'preparation_cost_rupees': cost,
      'preparation_supported': true,
      'stocking_date': running ? pond['stocking_date'] : null,
      'can_write_records': true,
      'can_view_financials': true,
    };
  }

  /// Called only by a successful record save, never by opening a pond.
  static Future<String> ensureDemo(
    SharedPreferences prefs, {
    required String pondId,
    String? cropId,
  }) async {
    final rows = readRows(prefs, demoKey);
    final existing = rows
        .where((s) => s['pond_id'] == pondId && s['crop_id'] == cropId)
        .firstOrNull;
    if (existing != null) return existing['id'] as String;
    final id = const Uuid().v4();
    rows.add({
      'id': id,
      'pond_id': pondId,
      'crop_id': cropId,
      'first_record_date': _floor(prefs, pondId, cropId: cropId),
    });
    await writeRows(prefs, demoKey, rows);
    return id;
  }

  static Future<void> _bindDemoStockedPonds(SharedPreferences prefs) async {
    final sessions = readRows(prefs, demoKey);
    var changed = false;
    for (final transfer in readRows(
      prefs,
      'aqualedger.demo.nursery_transfers.v1',
    )) {
      final previous = transfer['requested_destination_pond_id'];
      if (previous == null) continue;
      final pending = sessions
          .where((s) => s['pond_id'] == previous && s['crop_id'] == null)
          .firstOrNull;
      if (pending == null) continue;
      pending['pond_id'] = transfer['destination_pond_id'];
      for (final key in recordKeys.values) {
        final rows = readRows(prefs, key);
        for (final row in rows.where(
          (r) => r['preparation_id'] == pending['id'],
        )) {
          row['pond_id'] = transfer['destination_pond_id'];
        }
        await writeRows(prefs, key, rows);
      }
      changed = true;
    }
    for (final pond in readRows(prefs, 'aqualedger.demo.ponds.v1')) {
      if (!_running(pond)) continue;
      final crop = _demoCropId(prefs, pond);
      if (crop == null) continue;
      final pending = sessions
          .where((s) => s['pond_id'] == pond['id'] && s['crop_id'] == null)
          .firstOrNull;
      if (pending == null) continue;
      pending['crop_id'] = crop;
      for (final key in recordKeys.values) {
        final rows = readRows(prefs, key);
        for (final row in rows.where(
          (r) => r['preparation_id'] == pending['id'],
        )) {
          row['crop_id'] = crop;
        }
        await writeRows(prefs, key, rows);
      }
      final rawInventory = prefs.getString('aqualedger.demo.inventory.v1');
      if (rawInventory != null) {
        final inventory = Map<String, dynamic>.from(
          jsonDecode(rawInventory) as Map,
        );
        for (final usage in inventory['usage'] as List? ?? const []) {
          if (usage['preparation_id'] == pending['id']) {
            usage['crop_id'] = crop;
            usage['pond_id'] = pond['id'];
          }
        }
        if (!await prefs.setString(
          'aqualedger.demo.inventory.v1',
          jsonEncode(inventory),
        )) {
          throw const FormatException(
            'Could not attach preparation stock. Retry loading.',
          );
        }
      }
      changed = true;
    }
    if (changed) await writeRows(prefs, demoKey, sessions);
  }

  Future<Map<String, dynamic>> history(String pondId) async {
    if (!demo) {
      return Map<String, dynamic>.from(
        await _db.rpc(
              'get_pond_preparation_history',
              params: {'p_pond': pondId},
            )
            as Map,
      );
    }
    final summary = (await summaries())[pondId];
    final prefs = await SharedPreferences.getInstance();
    final preparationId = summary?['preparation_id'];
    return {
      ...?summary,
      for (final section in recordKeys.entries)
        section.key: preparationId == null
            ? <Map<String, dynamic>>[]
            : readRows(prefs, section.value)
                  .where(
                    (r) =>
                        r['preparation_id'] == preparationId &&
                        r['deleted'] != true,
                  )
                  .toList(),
    };
  }

  Future<Map<String, dynamic>> currentRecords(
    String pondId,
    String? cropId,
  ) async {
    if (cropId == null) return history(pondId);
    if (demo) {
      final summariesById = await summaries();
      final summary = summariesById[pondId] ?? {};
      final prefs = await SharedPreferences.getInstance();
      final cycle = readRows(
        prefs,
        'aqualedger.demo.pond_crop_cycles.v1',
      ).where((r) => r['id'] == cropId && r['pond_id'] == pondId).firstOrNull;
      final day =
          cycle?['stocking_date'] as String? ??
          summary['stocking_date'] as String? ??
          '9999-12-31';
      const sections = {
        ...recordKeys,
        'feeds': 'aqualedger.demo.feed.v1',
        'counts': 'aqualedger.demo.counts.v1',
        'trays': 'aqualedger.demo.pond_tray_checks.v1',
        'harvests': 'aqualedger.demo.pond_harvest_records.v1',
      };
      return {
        ...summary,
        'cycle': ?cycle,
        'stocking_date': day,
        for (final section in sections.entries)
          section.key: readRows(prefs, section.value).where((r) {
            if (r['pond_id'] != pondId || r['deleted'] == true) return false;
            if (r['crop_id'] != null) return r['crop_id'] == cropId;
            final date =
                r['treatment_date'] ??
                r['expense_date'] ??
                r['report_date'] ??
                r['feed_date'] ??
                r['sample_date'] ??
                r['harvest_date'] ??
                '';
            return date.toString().compareTo(day) >= 0;
          }).toList(),
      };
    }
    return Map<String, dynamic>.from(
      await _db.rpc(
            'get_pond_cycle_history',
            params: {'p_pond': pondId, 'p_crop': cropId},
          )
          as Map,
    );
  }
}
