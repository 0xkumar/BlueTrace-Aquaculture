import 'farm_workspace.dart';
import 'seed_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../domain/farm_overview.dart';
import '../models/models.dart';
import 'app_repository.dart';
import 'pond_cycle_history_repository.dart';
import 'pond_overview_repository.dart';
import 'session_provider.dart';

export '../domain/farm_overview.dart';

String referencePriceDay(DateTime now) => now
    .toUtc()
    .add(const Duration(hours: 5, minutes: 30))
    .toIso8601String()
    .substring(0, 10);

final farmerDashboardRepositoryProvider = Provider((ref) {
  ref.watch(authUserIdProvider);
  return FarmerDashboardRepository(farm: ref.watch(activeFarmProvider.future));
});
final todayReferencePricesProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(farmerDashboardRepositoryProvider).todayPrices(),
  retry: (count, error) => null,
);

class FarmerDashboardRepository {
  FarmerDashboardRepository({bool? demo, this.client, this.farm})
    : demo = demo ?? AppConfig.demoMode;
  final bool demo;
  final Future<FarmChoice?>? farm;
  final SupabaseClient? client;
  SupabaseClient get db => client ?? Supabase.instance.client;

  Future<FarmOverviewTotals> overview(
    List<PondSummary> ponds,
    AppRepository repository,
  ) async {
    final selected = farm == null ? null : await farm;
    if (farm != null && selected == null) {
      return FarmOverviewTotals.fromInputs([], prices: []);
    }
    final List<RunningFarmPondData> inputs;
    if (demo) {
      inputs = await _demoOverviewInputs(ponds, repository);
    } else {
      dynamic result;
      try {
        result = await db
            .rpc(
              selected == null
                  ? 'get_running_farm_overview_inputs'
                  : 'get_farm_overview_inputs',
              params: selected == null ? {} : {'p_farm': selected.id},
            )
            .timeout(const Duration(seconds: 30));
      } on PostgrestException catch (error) {
        if (error.code == 'PGRST202' || error.code == '42883') {
          throw const FormatException(
            'Farm Overview requires the latest database update. Please contact support.',
          );
        }
        rethrow;
      }
      if (result is! List) {
        throw const FormatException(
          'Running farm totals could not be verified.',
        );
      }
      final selectedPonds = ponds.map((pond) => pond.id).toSet();
      inputs = result
          .map((row) {
            if (row is! Map) {
              throw const FormatException(
                'A running pond could not be verified.',
              );
            }
            return RunningFarmPondData.fromJson(Map<String, dynamic>.from(row));
          })
          .where((pond) => farm == null || selectedPonds.contains(pond.pondId))
          .toList();
    }

    List<ReferencePrice>? prices;
    if (inputs.any(
      (pond) => pond.count != null && pond.count! > 0 && pond.count! <= 200,
    )) {
      try {
        prices = await todayPrices();
      } catch (_) {
        // Price availability must not hide independently verified feed/biology.
        prices = null;
      }
    }
    return FarmOverviewTotals.fromInputs(inputs, prices: prices);
  }

  Future<List<RunningFarmPondData>> _demoOverviewInputs(
    List<PondSummary> ponds,
    AppRepository repository,
  ) async {
    final running = ponds.where((pond) => pond.isStocked && !pond.cycleClosed);
    final cycleRepository = PondOverviewRepository(demo: true);
    final historyRepository = PondCycleHistoryRepository(demo: true);
    return Future.wait(
      running.map((pond) async {
        final cycles = (await cycleRepository.cycles(
          pond.id,
        )).where((cycle) => cycle.isRunning).toList();
        if (cycles.length != 1 ||
            pond.cultureStartDate == null ||
            cycles.single.stockingDate != pond.cultureStartDate) {
          throw const FormatException(
            'The running cycle changed. Please refresh.',
          );
        }
        final cycle = cycles.single;
        final archive = await historyRepository.load(pond.id, cycle.id);
        if (!archive.cycle.isRunning || archive.cycle.id != cycle.id) {
          throw const FormatException(
            'The running cycle changed. Please refresh.',
          );
        }
        final metrics = await repository.pondInsights(pond.id);
        final counts =
            archive.history.counts
                .where((entry) => !entry.date.isAfter(DateTime.now()))
                .toList()
              ..sort((a, b) => b.date.compareTo(a.date));
        final basis = metrics.estimateBasisDate;
        final today = DateTime.now();
        final todayDay = DateTime(today.year, today.month, today.day);
        final available = metrics.availablePl?.toDouble();
        final fullyShifted = available == 0;
        return RunningFarmPondData(
          pondId: pond.id,
          cropId: cycle.id,
          species: cycle.species == 'TIGER' ? Species.tiger : Species.vannamei,
          count: counts.firstOrNull?.count,
          biomassKg: fullyShifted ? 0 : metrics.estimatedBiomassKg,
          population: fullyShifted
              ? 0
              : metrics.estimatedPopulation?.toDouble(),
          availablePl: available,
          survivalPercent: metrics.estimatedSurvivalPercent,
          feedKg: archive.totalFeedUsed,
          feedComplete: metrics.totalFeedComplete,
          canViewValue: archive.history.financials != null,
          hasRetainedEstimate:
              metrics.fcrFrozen || (basis != null && basis.isBefore(todayDay)),
        );
      }),
    );
  }

  Future<List<ReferencePrice>> todayPrices() async {
    if (demo) return [];
    final rows = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += 500) {
      final page = await db
          .from('current_reference_shrimp_prices')
          .select('id,species,count_value,price_per_kg,market_location')
          .eq('market_location', 'India')
          .lte('count_value', 200)
          .order('id')
          .range(offset, offset + 499);
      rows.addAll(page);
      if (page.length < 500) break;
    }
    final prices = <ReferencePrice>[];
    for (final row in rows) {
      final species = switch (row['species']) {
        'VANNAMEI' => Species.vannamei,
        'TIGER' => Species.tiger,
        _ => null,
      };
      final rawCount = row['count_value'];
      final rawPrice = row['price_per_kg'];
      final count = rawCount is num ? rawCount.toDouble() : null;
      final price = rawPrice is num ? rawPrice.toDouble() : null;
      if (species == null ||
          row['market_location'] != 'India' ||
          count == null ||
          !count.isFinite ||
          count <= 0 ||
          count > 200 ||
          price == null ||
          !price.isFinite ||
          price < 0) {
        continue;
      }
      prices.add(
        ReferencePrice(
          species: species,
          count: count,
          pricePerKg: price,
          market: 'India',
        ),
      );
    }
    return prices;
  }
}
