import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'session_provider.dart';
import 'farm_local_data.dart';

String cleanFeedProductName(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ');
String feedProductNameKey(String name) =>
    cleanFeedProductName(name).toLowerCase();

final localFeedProductsRepositoryProvider = Provider((ref) {
  final account = ref.watch(authUserIdProvider) ?? 'demo';
  return LocalFeedProductsRepository(accountId: account);
});
final localFeedProductsProvider = FutureProvider.autoDispose((ref) {
  return ref.watch(localFeedProductsRepositoryProvider).products();
});

final farmFeedProductsRepositoryProvider =
    Provider.family<LocalFeedProductsRepository, String>(
      (ref, farm) => LocalFeedProductsRepository(
        accountId: ref.watch(authUserIdProvider) ?? 'demo',
        farmId: farm,
      ),
    );
final farmFeedProductsProvider = FutureProvider.autoDispose
    .family<List<String>, String>(
      (ref, farm) =>
          ref.watch(farmFeedProductsRepositoryProvider(farm)).products(),
    );

/// Device-only picker choices, isolated between signed-in accounts.
class LocalFeedProductsRepository {
  LocalFeedProductsRepository({
    required String accountId,
    String storagePrefix = 'aqualedger.feed-products.local.v1',
    this.farmId,
  }) : storageKey = farmId == null
           ? '$storagePrefix:$accountId'
           : '$storagePrefix:$accountId:farm:$farmId';
  final String? farmId;
  final String storageKey;

  Future<List<String>> products() async {
    final prefs = await SharedPreferences.getInstance();
    FarmLocalData.assertActive(prefs, farmId);
    final unique = <String, String>{};
    final stored = prefs.getStringList(storageKey) ?? <String>[];
    for (final raw in stored) {
      final name = cleanFeedProductName(raw);
      if (name.isNotEmpty && name.length <= 120) {
        unique.putIfAbsent(feedProductNameKey(name), () => name);
      }
    }
    return unique.values.toList()
      ..sort((a, b) => feedProductNameKey(a).compareTo(feedProductNameKey(b)));
  }

  Future<String> add(String raw) {
    return FarmLocalData.serialized(() async {
      final name = cleanFeedProductName(raw);
      if (name.isEmpty || name.length > 120) {
        throw const FormatException(
          'Enter a product name, up to 120 characters.',
        );
      }
      final names = await products();
      final existing = names
          .where(
            (value) => feedProductNameKey(value) == feedProductNameKey(name),
          )
          .firstOrNull;
      if (existing != null) return existing;
      names.add(name);
      names.sort(
        (a, b) => feedProductNameKey(a).compareTo(feedProductNameKey(b)),
      );
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setStringList(storageKey, names)) {
        throw const FormatException(
          'Could not remember this product. Try again.',
        );
      }
      return name;
    });
  }
}
