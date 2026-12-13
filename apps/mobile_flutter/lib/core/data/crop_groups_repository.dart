import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../domain/crop_name.dart';
import '../models/models.dart';
import 'pond_overview_repository.dart';
import 'ponds_provider.dart';
import 'quick_input_repository.dart';
import 'session_provider.dart';

final cropGroupsRepositoryProvider = Provider((ref) {
  ref.watch(authUserIdProvider);
  return CropGroupsRepository();
});

final cropGroupsProvider = FutureProvider.autoDispose((ref) async {
  final repository = ref.watch(cropGroupsRepositoryProvider);
  final ponds = await ref.watch(pondsProvider.future);
  return repository.groups(ponds);
}, retry: (_, _) => null);

class CropCycleEntry {
  const CropCycleEntry({
    required this.pond,
    required this.cycle,
    required this.number,
  });
  final PondSummary pond;
  final PondCycle cycle;
  final int number;
}

class CropGroup {
  const CropGroup({required this.id, required this.name, required this.cycles});
  final String id, name;
  final List<CropCycleEntry> cycles;
  int get pondCount => cycles.map((entry) => entry.pond.id).toSet().length;
  bool matches(String search) =>
      name.toLowerCase().contains(search) ||
      cycles.any((entry) => entry.pond.name.toLowerCase().contains(search));
}

class CropGroupsRepository {
  CropGroupsRepository({bool? demo, this.client})
    : demo = demo ?? AppConfig.demoMode;
  final bool demo;
  final SupabaseClient? client;

  Future<List<CropGroup>> groups(List<PondSummary> ponds) async {
    if (ponds.isEmpty) return [];
    final List<Map<String, dynamic>> rows;
    if (demo) {
      final prefs = await SharedPreferences.getInstance();
      rows = (prefs.getStringList(QuickInputRepository.cyclesKey) ?? [])
          .map((raw) => Map<String, dynamic>.from(jsonDecode(raw)))
          .toList();
      final accessible = ponds.map((pond) => pond.id).toSet();
      for (final raw
          in prefs.getStringList(QuickInputRepository.pondsKey) ?? []) {
        final pond = jsonDecode(raw) as Map<String, dynamic>;
        if (accessible.contains(pond['id']) &&
            pond['stocking_date'] != null &&
            !rows.any(
              (row) =>
                  row['pond_id'] == pond['id'] &&
                  row['stocking_date'] == pond['stocking_date'],
            )) {
          rows.add({
            ...pond,
            'id': 'legacy-${pond['id']}',
            'pond_id': pond['id'],
            'total_seed':
                (pond['purchased_pl'] as num? ?? 0) +
                (pond['bonus_pl'] as num? ?? 0),
          });
        }
      }
    } else {
      // RLS enforces access; the explicit pond set also excludes public bookmarks.
      rows = [];
      final ids = ponds.map((pond) => pond.id).toList();
      for (var start = 0; start < ids.length; start += 100) {
        final batch = ids.sublist(start, (start + 100).clamp(0, ids.length));
        var offset = 0;
        while (true) {
          final page = await (client ?? Supabase.instance.client)
              .from('pond_crop_cycles')
              .select(
                'id,pond_id,stocking_date,closed_at,crop_name,batch_month,cycle_number,pond_seed_stockings(purchased_pl,bonus_pl)',
              )
              .inFilter('pond_id', batch)
              .order('id')
              .range(offset, offset + 499);
          rows.addAll(page);
          if (page.length < 500) break;
          offset += page.length;
        }
      }
    }
    return groupCycles(rows, ponds);
  }

  static List<CropGroup> groupCycles(
    List<Map<String, dynamic>> rows,
    List<PondSummary> ponds,
  ) {
    final accessible = {for (final pond in ponds) pond.id: pond};
    final byPond = <String, List<PondCycle>>{};
    for (final row in rows) {
      final pondId = row['pond_id'] as String;
      if (!accessible.containsKey(pondId)) continue;
      byPond.putIfAbsent(pondId, () => []).add(PondCycle.fromRow(row));
    }
    final entries = <String, List<CropCycleEntry>>{};
    final labels = <String, String>{};
    for (final pond in byPond.entries) {
      final numbers = yearlyPondCycleNumbers(pond.value);
      for (final cycle in pond.value) {
        final name = CropName.clean(cycle.cropName ?? '');
        final key = name.isEmpty ? 'unassigned' : 'crop:${CropName.key(name)}';
        labels.putIfAbsent(key, () => name.isEmpty ? 'Unassigned' : name);
        entries
            .putIfAbsent(key, () => [])
            .add(
              CropCycleEntry(
                pond: accessible[pond.key]!,
                cycle: cycle,
                number: numbers[cycle.id]!,
              ),
            );
      }
    }
    final groups = [
      for (final entry in entries.entries)
        CropGroup(
          id: entry.key,
          name: labels[entry.key]!,
          cycles: entry.value
            ..sort(
              (a, b) => b.cycle.stockingDate.compareTo(a.cycle.stockingDate),
            ),
        ),
    ];
    groups.sort((a, b) {
      if (a.id == 'unassigned') return 1;
      if (b.id == 'unassigned') return -1;
      final date = b.cycles.first.cycle.stockingDate.compareTo(
        a.cycles.first.cycle.stockingDate,
      );
      return date != 0
          ? date
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return groups;
  }
}
