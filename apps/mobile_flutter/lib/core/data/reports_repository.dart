import 'farm_workspace.dart';
import 'seed_repository.dart';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import '../domain/cycle_report.dart';
import '../domain/pond_organization.dart';
import 'app_repository.dart';
import 'pond_cycle_history_repository.dart';
import 'pond_organization_repository.dart';
import 'pond_overview_repository.dart';
import 'quick_input_repository.dart';
import 'session_provider.dart';
import 'farm_local_data.dart';

final reportsRepositoryProvider = Provider((ref) {
  final account = ref.watch(authUserIdProvider);
  return ReportsRepository(
    accountId: account,
    farmScope: ref.watch(activeFarmProvider.future),
  );
});
final reportsWorkspaceProvider = FutureProvider.autoDispose((ref) async {
  final catalog = await ref.watch(reportsRepositoryProvider).catalog();
  final organization = await ref.watch(pondOrganizationProvider.future);
  return ReportsWorkspace(
    catalog,
    catalog.populatedBlocks(organization.blocks),
  );
}, retry: (_, _) => null);
final savedCycleReportsProvider = FutureProvider.autoDispose
    .family<List<SavedCycleReport>, String>(
      (ref, farm) => ref.watch(reportsRepositoryProvider).saved(farm),
      retry: (_, _) => null,
    );

class ReportsWorkspace {
  const ReportsWorkspace(this.catalog, this.blocks);
  final ReportCatalog catalog;
  final List<PondBlock> blocks;
}

class ReportsRepository {
  ReportsRepository({bool? demo, this.client, this.accountId, this.farmScope})
    : demo = demo ?? AppConfig.demoMode;
  final bool demo;
  final SupabaseClient? client;
  final String? accountId;
  final Future<FarmChoice?>? farmScope;
  SupabaseClient get db => client ?? Supabase.instance.client;
  Future<T> _live<T>(Future<T> Function() operation) async {
    try {
      return await operation().timeout(const Duration(seconds: 45));
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST202' ||
          error.code == '42P01' ||
          error.code == '42883') {
        throw const FormatException(
          'Reports needs the latest database update. Please contact support.',
        );
      }
      if (error.code == '42501') {
        throw const FormatException(
          'Your access to this farm or report has changed. Refresh and try again.',
        );
      }
      if (error.code == '23505') {
        throw const FormatException(
          'A saved report already has that name. Choose another name.',
        );
      }
      if (error.code == '22023') throw FormatException(error.message);
      rethrow;
    }
  }

  Future<ReportCatalog> catalog() async {
    final selected = farmScope == null ? null : await farmScope;
    if (farmScope != null && selected == null) {
      throw const FormatException('Choose a farm in Farm Settings.');
    }
    if (!demo) {
      return _live(
        () async => ReportCatalog.fromJson(
          Map<String, dynamic>.from(
            await db.rpc(
                  selected == null
                      ? 'get_farmer_report_cycles'
                      : 'get_farm_report_cycles',
                  params: selected == null ? {} : {'p_farm': selected.id},
                )
                as Map,
          ),
        ),
      );
    }
    final identity = await DemoAppRepository(farm: farmScope).farmerIdentity();
    final ponds = await QuickInputRepository(
      demo: true,
      farm: farmScope,
    ).ponds();
    final farmId = selected?.id ?? ponds.firstOrNull?.farmId ?? 'demo-farm';
    final current = ponds.where((p) => p.farmId == farmId).toList();
    final cycles = <Map<String, dynamic>>[];
    final overview = PondOverviewRepository(demo: true);
    for (final pond in current) {
      for (final cycle in await overview.cycles(pond.id)) {
        cycles.add({
          'id': cycle.id,
          'pond_id': pond.id,
          'stocking_date': cycle.stockingDate.toIso8601String(),
          'closed_at': cycle.closedAt?.toIso8601String(),
          'cycle_number': cycle.number,
          'harvest_date': cycle.harvestDate?.toIso8601String(),
          'total_feed_kg': cycle.totalFeedKg,
          'total_harvest_kg': cycle.totalHarvestKg,
        });
      }
    }
    return ReportCatalog.fromJson({
      'farm': {'id': farmId, 'name': identity.farmName},
      'ponds': current
          .map(
            (p) => {
              'id': p.id,
              'name': p.name,
              'area_square_meters': p.data['area_square_meters'],
            },
          )
          .toList(),
      'cycles': cycles,
    });
  }

  Future<void> _requireFarm(String id) async {
    if (farmScope != null && (await farmScope)?.id != id) {
      throw const FormatException('Choose this farm in Farm Settings first.');
    }
  }

  Future<String> _key(String farm) async {
    final prefs = await SharedPreferences.getInstance();
    final account =
        accountId ??
        prefs.getString('aqualedger.demo.account-phone.v1') ??
        'demo';
    return 'bluetrace.reports.v1:$account:$farm';
  }

  Future<List<SavedCycleReport>> saved(String farm) async {
    await _requireFarm(farm);
    if (!demo) {
      final rows = await _live(
        () async =>
            (await db
                    .from('farmer_report_selections')
                    .select()
                    .eq('farm_id', farm)
                    .order('updated_at', ascending: false))
                .map(SavedCycleReport.fromJson)
                .toList(),
      );
      final settings = await _editorSettings(farm);
      return rows.map((row) {
        final cached = settings.where((r) => r.id == row.id).firstOrNull;
        if (row.filters != null ||
            cached?.filters == null ||
            !cached!.updatedAt.isAtSameMomentAs(row.updatedAt) ||
            cached.cycleIds.length != row.cycleIds.length ||
            !cached.cycleIds.toSet().containsAll(row.cycleIds)) {
          return row;
        }
        return row.withEditorSettings(cached.filters!, cached.searchQuery);
      }).toList();
    }
    final raw =
        (await SharedPreferences.getInstance()).getStringList(
          await _key(farm),
        ) ??
        [];
    return raw
        .map(
          (s) => SavedCycleReport.fromJson(
            Map<String, dynamic>.from(jsonDecode(s)),
          ),
        )
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  Future<List<SavedCycleReport>> _editorSettings(String farm) async {
    final prefs = await SharedPreferences.getInstance();
    final rows = <SavedCycleReport>[];
    for (final raw
        in prefs.getStringList('${await _key(farm)}:editor') ?? <String>[]) {
      try {
        rows.add(
          SavedCycleReport.fromJson(
            Map<String, dynamic>.from(jsonDecode(raw) as Map),
          ),
        );
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      }
    }
    return rows;
  }

  Future<void> _rememberEditor(
    String farm,
    SavedCycleReport row,
  ) => FarmLocalData.serialized(() async {
    final rows = await _editorSettings(farm);
    final prefs = await SharedPreferences.getInstance();
    FarmLocalData.assertActive(prefs, farm);
    if (!await prefs.setStringList(
      '${await _key(farm)}:editor',
      [
        row,
        ...rows.where((r) => r.id != row.id),
      ].map((r) => jsonEncode(r.toJson())).toList(),
    )) {
      throw const FormatException(
        'The report was saved, but its filters could not be kept on this device. Please retry.',
      );
    }
  });

  Future<void> _write(String farm, List<SavedCycleReport> rows) =>
      FarmLocalData.serialized(() async {
        FarmLocalData.assertActive(await SharedPreferences.getInstance(), farm);
        if (!await (await SharedPreferences.getInstance()).setStringList(
          await _key(farm),
          rows.map((r) => jsonEncode(r.toJson())).toList(),
        )) {
          throw const FormatException(
            'The report selection could not be saved. Please retry.',
          );
        }
      });

  Future<SavedCycleReport> save({
    required String farm,
    required String name,
    required Iterable<String> cycleIds,
    ReportFilters? filters,
    String searchQuery = '',
    String? id,
  }) async {
    await _requireFarm(farm);
    final clean = name.trim().replaceAll(RegExp(r'\s+'), ' '),
        ids = cycleIds.toSet().toList();
    if (clean.isEmpty || clean.runes.length > 60) {
      throw const FormatException('Enter a report name, up to 60 characters.');
    }
    if (ids.isEmpty) throw const FormatException('Choose at least one cycle.');
    if (!demo) {
      return _live(() async {
        final params = <String, dynamic>{
          'p_farm': farm,
          'p_name': clean,
          'p_cycle_ids': ids,
          'p_id': id,
        };
        dynamic response;
        var localSettingsOnly = false;
        if (filters != null) {
          try {
            response = await db.rpc(
              'save_farmer_report_selection_with_filters',
              params: {
                ...params,
                'p_filters': {...filters.toJson(), 'search': searchQuery},
              },
            );
          } on PostgrestException catch (error) {
            // Existing servers can keep working until the additive migration
            // is applied. Only a missing RPC uses device-scoped metadata.
            if (error.code != 'PGRST202') rethrow;
            localSettingsOnly = true;
            response = await db.rpc(
              'save_farmer_report_selection',
              params: params,
            );
          }
        } else {
          response = await db.rpc(
            'save_farmer_report_selection',
            params: params,
          );
        }
        var row = SavedCycleReport.fromJson(
          Map<String, dynamic>.from(response as Map),
        );
        if (filters != null) row = row.withEditorSettings(filters, searchQuery);
        if (localSettingsOnly) await _rememberEditor(farm, row);
        return row;
      });
    }
    final current = await catalog();
    if (farm != current.farmId ||
        !ids.every(current.cycles.map((c) => c.id).toSet().contains)) {
      throw const FormatException('Choose cycles in the current farm.');
    }
    final rows = await saved(farm);
    if (rows.any(
      (r) => r.id != id && r.name.toLowerCase() == clean.toLowerCase(),
    )) {
      throw const FormatException('A saved report already has that name.');
    }
    final previous = rows.where((r) => r.id == id).firstOrNull;
    if (id != null && previous == null) {
      throw const FormatException('This saved report is no longer available.');
    }
    final row = SavedCycleReport(
      id: id ?? const Uuid().v4(),
      name: clean,
      cycleIds: List.unmodifiable(ids),
      updatedAt: DateTime.now().toUtc(),
      viewedAt: previous?.viewedAt,
      filters: filters ?? previous?.filters,
      searchQuery: filters == null
          ? previous?.searchQuery ?? searchQuery
          : searchQuery,
    );
    await _write(farm, [row, ...rows.where((r) => r.id != row.id)]);
    return row;
  }

  Future<void> delete(String farm, String id) async {
    await _requireFarm(farm);
    if (!demo) {
      await _live(
        () => db.rpc(
          'delete_farmer_report_selection',
          params: {'p_farm': farm, 'p_id': id},
        ),
      );
      return;
    }
    await _write(farm, (await saved(farm)).where((r) => r.id != id).toList());
  }

  Future<CycleReportResult> generate({
    required ReportCatalog catalog,
    required Iterable<String> cycleIds,
    SavedCycleReport? saved,
  }) async {
    await _requireFarm(catalog.farmId);
    final ids = cycleIds.toSet().toList();
    if (ids.isEmpty) throw const FormatException('Choose at least one cycle.');
    if (!demo) {
      return _live(() async {
        final response = Map<String, dynamic>.from(
          await db.rpc(
                'generate_farmer_cycle_report',
                params: {
                  'p_farm': catalog.farmId,
                  'p_cycle_ids': ids,
                  'p_saved_id': saved?.id,
                },
              )
              as Map,
        );
        if (response['farm_id'] != catalog.farmId) {
          throw const FormatException('The report farm could not be verified.');
        }
        final entries = <ReportCycleResult>[];
        final seen = <String>{};
        for (final raw in response['archives'] as List) {
          final row = Map<String, dynamic>.from(raw);
          final pond = ReportPond.fromJson(
            Map<String, dynamic>.from(row['pond']),
          );
          final archive = PondCycleArchive.fromJson(
            Map<String, dynamic>.from(row['archive']),
            pond.id,
            includeRecordedFeedPrices: true,
          );
          if (!ids.contains(archive.cycle.id) || !seen.add(archive.cycle.id)) {
            throw const FormatException(
              'The report cycle list could not be verified.',
            );
          }
          entries.add(
            ReportCycleResult(
              entry: ReportCycle(
                pond: pond,
                cycle: archive.cycle,
                number: row['display_number'] as int,
              ),
              archive: archive,
            ),
          );
        }
        if (entries.isEmpty) {
          throw const FormatException(
            'These cycles are no longer available. Refresh the cycle list.',
          );
        }
        return CycleReportResult(
          farmId: catalog.farmId,
          farmName: response['farm_name'] as String,
          generatedAt: DateTime.parse(response['generated_at'] as String),
          cycles: entries,
          unavailable: (response['unavailable'] as num).toInt(),
          name: saved?.name,
          savedId: saved?.id,
        );
      });
    }
    final entries = <ReportCycleResult>[];
    final byId = {for (final c in catalog.cycles) c.id: c};
    final repository = PondCycleHistoryRepository(demo: true);
    for (final id in ids) {
      final entry = byId[id];
      if (entry == null) continue;
      entries.add(
        ReportCycleResult(
          entry: entry,
          archive: await repository.load(entry.pond.id, id),
        ),
      );
    }
    if (entries.isEmpty) {
      throw const FormatException(
        'These saved cycles are no longer available. Choose other cycles.',
      );
    }
    if (saved != null) {
      final rows = await this.saved(catalog.farmId);
      await _write(
        catalog.farmId,
        rows
            .map(
              (r) => r.id == saved.id
                  ? SavedCycleReport(
                      id: r.id,
                      name: r.name,
                      cycleIds: r.cycleIds,
                      updatedAt: r.updatedAt,
                      viewedAt: DateTime.now().toUtc(),
                      filters: r.filters,
                      searchQuery: r.searchQuery,
                    )
                  : r,
            )
            .toList(),
      );
    }
    return CycleReportResult(
      farmId: catalog.farmId,
      farmName: catalog.farmName,
      generatedAt: DateTime.now().toUtc(),
      cycles: entries,
      unavailable: ids.length - entries.length,
      name: saved?.name,
      savedId: saved?.id,
    );
  }
}
