import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'local_feed_products_repository.dart';
import 'session_provider.dart';

/// Farmer-entered choices stay on this device and belong to this account.
/// They do not publish a hatchery or create a registered hatchery profile.
final localHatcheriesRepositoryProvider = Provider(
  (ref) => LocalFeedProductsRepository(
    accountId: ref.watch(authUserIdProvider) ?? 'demo',
    storagePrefix: 'aqualedger.hatcheries.local.v1',
  ),
);

final localHatcheriesProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(localHatcheriesRepositoryProvider).products(),
);

final farmHatcheriesRepositoryProvider =
    Provider.family<LocalFeedProductsRepository, String>(
      (ref, farm) => LocalFeedProductsRepository(
        accountId: ref.watch(authUserIdProvider) ?? 'demo',
        storagePrefix: 'aqualedger.hatcheries.local.v1',
        farmId: farm,
      ),
    );
final farmHatcheriesProvider = FutureProvider.autoDispose
    .family<List<String>, String>(
      (ref, farm) =>
          ref.watch(farmHatcheriesRepositoryProvider(farm)).products(),
    );
