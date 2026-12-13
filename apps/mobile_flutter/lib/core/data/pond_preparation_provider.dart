import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pond_preparation_repository.dart';
import 'quick_input_repository.dart';

final pondPreparationHistoryProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, pondId) {
      final quick = ref.watch(quickInputRepositoryProvider);
      return PondPreparationRepository(
        demo: quick.demo,
        client: quick.client,
      ).history(pondId);
    }, retry: (_, _) => null);

final pondCurrentRecordHistoryProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, pondId) async {
      final quick = ref.watch(quickInputRepositoryProvider);
      final pond = (await ref.watch(
        quickPondsProvider.future,
      )).where((p) => p.id == pondId).firstOrNull;
      if (pond == null || !pond.active) return {};
      final repository = PondPreparationRepository(
        demo: quick.demo,
        client: quick.client,
      );
      return {
        ...await repository.currentRecords(
          pondId,
          pond.data['current_crop_id'] as String?,
        ),
        'stocking_date': pond.data['stocking_date'],
        'current_crop_id': pond.data['current_crop_id'],
        'can_write_records':
            pond.data['can_write_records'] == true || quick.demo,
      };
    }, retry: (_, _) => null);

/// Raw, authorized records for the selected crop, including its preparation.
final pondCycleRecordHistoryProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, ({String pondId, String cropId})>((
      ref,
      key,
    ) async {
      final quick = ref.watch(quickInputRepositoryProvider);
      final result = await PondPreparationRepository(
        demo: quick.demo,
        client: quick.client,
      ).currentRecords(key.pondId, key.cropId);
      final cycle = result['cycle'] as Map?;
      return {
        ...result,
        'stocking_date': cycle?['stocking_date'] ?? result['stocking_date'],
        'current_crop_id': key.cropId,
        'can_write_records': false,
      };
    }, retry: (_, _) => null);
