import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'pond_overview_repository.dart';
import 'quick_input_repository.dart';

final pondSelectionRepositoryProvider = Provider((ref) {
  final repository = ref.watch(quickInputRepositoryProvider);
  return PondSelectionRepository(
    demo: repository.demo,
    client: repository.client,
  );
});

final pondSelectionsProvider = FutureProvider.autoDispose((ref) {
  final repository = ref.watch(pondSelectionRepositoryProvider);
  final operation = ref
      .watch(quickPondsProvider.future)
      .then(repository.options);
  final result = Completer<List<PondSelection>>();
  final timer = Timer(const Duration(seconds: 30), () {
    if (!result.isCompleted) {
      result.completeError(
        const FormatException(
          'Loading your ponds timed out. Check your connection and retry.',
        ),
      );
    }
  });
  ref.onDispose(timer.cancel);
  operation.then(
    (rows) {
      timer.cancel();
      if (!result.isCompleted) result.complete(rows);
    },
    onError: (Object error, StackTrace stack) {
      timer.cancel();
      if (!result.isCompleted) result.completeError(error, stack);
    },
  );
  return result.future;
}, retry: (_, _) => null);

class PondSelection {
  const PondSelection({required this.pond, this.cycleNumber, this.cycleId});
  final QuickPond pond;
  final int? cycleNumber;
  final String? cycleId;

  String get label => cycleNumber == null
      ? '${pond.name} - Not started'
      : '${pond.name} - Cycle$cycleNumber - ${DateFormat('dd/MM/yyyy').format(pond.stockingDate!)}';

  bool matches(QuickPond current) =>
      current.id == pond.id &&
      current.active == pond.active &&
      current.stockingDate == pond.stockingDate &&
      (current.data['current_crop_id'] == null ||
          current.data['current_crop_id'] == cycleId);
}

/// Loads cycle identity without financial fields or seasonal grouping.
class PondSelectionRepository {
  PondSelectionRepository({required this.demo, this.client});
  final bool demo;
  final SupabaseClient? client;

  Future<List<PondSelection>> options(List<QuickPond> ponds) async {
    final available = ponds
        .where((pond) => !pond.closed || pond.supportsPreparation)
        .toList();
    final active = available.where((pond) => pond.active).toList();
    final cycles = <String, List<PondCycle>>{};
    if (demo) {
      // Reuse the legacy local-cycle adapter, including permanent identities.
      final repository = PondOverviewRepository(demo: true);
      for (final pond in active) {
        cycles[pond.id] = await repository.cycles(pond.id);
      }
    } else if (active.isNotEmpty) {
      final db = client ?? Supabase.instance.client;
      final ids = active.map((pond) => pond.id).toList();
      // Fetch all years before numbering; queries remain bounded and RLS-scoped.
      for (var start = 0; start < ids.length; start += 100) {
        final batch = ids.sublist(start, (start + 100).clamp(0, ids.length));
        for (var offset = 0; ; offset += 500) {
          final rows = await db
              .from('pond_crop_cycles')
              .select('id,pond_id,stocking_date,closed_at,cycle_number')
              .inFilter('pond_id', batch)
              .order('id')
              .range(offset, offset + 499);
          for (final row in rows) {
            final pondId = row['pond_id'] as String;
            if (!batch.contains(pondId)) continue;
            cycles.putIfAbsent(pondId, () => []).add(PondCycle.fromRow(row));
          }
          if (rows.length < 500) break;
        }
      }
    }
    return buildOptions(available, cycles);
  }

  static List<PondSelection> buildOptions(
    List<QuickPond> ponds,
    Map<String, List<PondCycle>> byPond,
  ) {
    final choices = <PondSelection>[];
    for (final pond in ponds) {
      if (pond.closed && !pond.supportsPreparation) continue;
      if (!pond.active) {
        choices.add(PondSelection(pond: pond));
        continue;
      }
      final cycles = byPond[pond.id] ?? const <PondCycle>[];
      final currentId = pond.data['current_crop_id'];
      final running = cycles
          .where(
            (cycle) =>
                cycle.isRunning &&
                cycle.stockingDate == pond.stockingDate &&
                (currentId == null || cycle.id == currentId),
          )
          .toList();
      if (running.length != 1) {
        throw const FormatException(
          'The running cycle details changed. Retry loading your ponds.',
        );
      }
      final current = running.single;
      choices.add(
        PondSelection(
          pond: pond,
          cycleNumber: yearlyPondCycleNumbers(cycles)[current.id]!,
          cycleId: current.id,
        ),
      );
    }
    choices.sort((a, b) {
      final farm = a.pond.farmName.toLowerCase().compareTo(
        b.pond.farmName.toLowerCase(),
      );
      final name = a.pond.name.toLowerCase().compareTo(
        b.pond.name.toLowerCase(),
      );
      final farmId = a.pond.farmId.compareTo(b.pond.farmId);
      return farm != 0
          ? farm
          : farmId != 0
          ? farmId
          : name != 0
          ? name
          : a.pond.id.compareTo(b.pond.id);
    });
    return choices;
  }
}
