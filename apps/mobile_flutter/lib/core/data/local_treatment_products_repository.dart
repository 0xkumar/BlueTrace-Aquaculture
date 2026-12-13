import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'local_feed_products_repository.dart';
import 'session_provider.dart';

final localTreatmentProductsRepositoryProvider = Provider((ref) {
  return LocalFeedProductsRepository(
    accountId: ref.watch(authUserIdProvider) ?? 'demo',
    storagePrefix: 'aqualedger.treatment-products.local.v1',
  );
});

final localTreatmentProductsProvider = FutureProvider.autoDispose((ref) {
  return ref.watch(localTreatmentProductsRepositoryProvider).products();
});
