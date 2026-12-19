import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'local_feed_products_repository.dart';
import 'session_provider.dart';

final localStoreBrandsRepositoryProvider = Provider(
  (ref) => LocalFeedProductsRepository(
    accountId: ref.watch(authUserIdProvider) ?? 'demo',
    storagePrefix: 'aqualedger.store-brands.local.v1',
  ),
);
final localStoreBrandsProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(localStoreBrandsRepositoryProvider).products(),
);

final farmStoreBrandsRepositoryProvider =
    Provider.family<LocalFeedProductsRepository, String>(
      (ref, farm) => LocalFeedProductsRepository(
        accountId: ref.watch(authUserIdProvider) ?? 'demo',
        storagePrefix: 'aqualedger.store-brands.local.v1',
        farmId: farm,
      ),
    );
final farmStoreBrandsProvider = FutureProvider.autoDispose
    .family<List<String>, String>(
      (ref, farm) =>
          ref.watch(farmStoreBrandsRepositoryProvider(farm)).products(),
    );
