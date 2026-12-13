import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';

PondCycleArchive runningArchive(
  PondHistory history, {
  String id = 'running-crop',
  List<Map<String, dynamic>> transfers = const [],
}) => PondCycleArchive(
  cycle: PondCycle.fromRow({
    'id': id,
    'stocking_date': (history.currentCropStartDate ?? DateTime(2025, 1, 1))
        .toIso8601String(),
    'species': 'VANNAMEI',
    'cycle_number': 2,
  }),
  history: history,
  transfers: transfers,
  costsComplete: history.financials?.costsComplete != false,
  revenueComplete: history.financials?.revenueComplete != false,
);
