import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/feed_rules.dart';
import '../models/models.dart';
import 'app_repository.dart';
import 'pond_cycle_history_repository.dart';
import 'pond_overview_repository.dart';

typedef PondCycleValuation = ({
  double? feedPercent,
  Map<double, double> prices,
});

/// Direct pond pages never fall back to a previous closed crop.
final runningPondCycleProvider = FutureProvider.autoDispose
    .family<PondCycleArchive?, String>((ref, pondId) async {
      final cycles = await ref.watch(pondCyclesProvider(pondId).future);
      final running = cycles.where((cycle) => cycle.isRunning).toList()
        ..sort((a, b) => b.stockingDate.compareTo(a.stockingDate));
      if (running.isEmpty) return null;
      final cycle = running.first;
      final archive = await ref.watch(
        pondCycleHistoryProvider((pondId: pondId, cycleId: cycle.id)).future,
      );
      if (!archive.cycle.isRunning || archive.cycle.id != cycle.id) {
        throw const FormatException(
          'The running cycle changed. Please refresh.',
        );
      }
      return archive;
    }, retry: (_, _) => null);

/// Only current reference prices and the approved feed rate are fetched here;
/// quantities and financial totals come exclusively from the selected crop.
final runningPondValuationProvider = FutureProvider.autoDispose
    .family<PondCycleValuation?, String>((ref, pondId) async {
      final archive = await ref.watch(runningPondCycleProvider(pondId).future);
      if (archive == null || archive.history.financials == null) return null;
      final counts = [...archive.history.counts]
        ..sort((a, b) => b.date.compareTo(a.date));
      final count = counts.firstOrNull?.count;
      final repository = ref.watch(appRepositoryProvider);
      if (repository is SupabaseAppRepository) {
        return repository.pondCycleValuation(pondId, count);
      }
      final species = archive.cycle.species == 'TIGER'
          ? Species.tiger
          : Species.vannamei;
      return (
        feedPercent: count == null || count <= 0
            ? null
            : ShrimpFeedRules.percentFor(
                species: species,
                averageBodyWeightG: 1000 / count,
              ),
        prices: <double, double>{},
      );
    }, retry: (_, _) => null);

void invalidateRunningPondCycle(WidgetRef ref, String pondId) {
  final current = ref.read(runningPondCycleProvider(pondId)).asData?.value;
  if (current != null) {
    ref.invalidate(
      pondCycleHistoryProvider((pondId: pondId, cycleId: current.cycle.id)),
    );
  }
  ref.invalidate(pondCyclesProvider(pondId));
  ref.invalidate(runningPondCycleProvider(pondId));
  ref.invalidate(runningPondValuationProvider(pondId));
}
