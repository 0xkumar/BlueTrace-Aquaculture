import 'dart:async';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/session_provider.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class PendingPonds implements AppRepository {
  final result = Completer<List<PondSummary>>();
  @override
  Future<List<PondSummary>> farmerPonds() => result.future;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('account changes rebuild repositories that hold pond data', () async {
    final container = ProviderContainer(
      overrides: [authUserIdProvider.overrideWithValue('owner-a')],
    );
    addTearDown(container.dispose);
    final app = container.read(appRepositoryProvider);
    final quick = container.read(quickInputRepositoryProvider);
    final seed = container.read(seedRepositoryProvider);
    container.updateOverrides([
      authUserIdProvider.overrideWithValue('owner-b'),
    ]);
    await container.pump();
    expect(identical(app, container.read(appRepositoryProvider)), isFalse);
    expect(
      identical(quick, container.read(quickInputRepositoryProvider)),
      isFalse,
    );
    expect(identical(seed, container.read(seedRepositoryProvider)), isFalse);
  });

  test(
    'a late response from a previous owner cannot replace current ponds',
    () async {
      final first = PendingPonds();
      final second = PendingPonds();
      final repository = appRepositoryProvider.overrideWith(
        (ref) => ref.watch(authUserIdProvider) == 'owner-a' ? first : second,
      );
      final container = ProviderContainer(
        overrides: [
          authUserIdProvider.overrideWithValue('owner-a'),
          repository,
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(pondsProvider, (_, _) {});
      addTearDown(subscription.close);
      container.updateOverrides([
        authUserIdProvider.overrideWithValue('owner-b'),
        repository,
      ]);
      await container.pump();
      second.result.complete([]);
      expect(await container.read(pondsProvider.future), isEmpty);
      first.result.complete([
        const PondSummary(
          id: 'private-owner-a',
          name: 'Private pond',
          species: Species.vannamei,
          doc: 0,
          todayFeedKg: 0,
          latestCount: null,
          countAgeDays: null,
          estimatedBiomassKg: null,
          status: DataStatus.unstocked,
        ),
      ]);
      await container.pump();
      expect(container.read(pondsProvider).requireValue, isEmpty);
    },
  );
}
