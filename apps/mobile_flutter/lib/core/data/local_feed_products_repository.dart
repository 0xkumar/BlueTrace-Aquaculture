import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'session_provider.dart';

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

/// Device-only picker choices, isolated between signed-in accounts.
class LocalFeedProductsRepository {
  LocalFeedProductsRepository({
    required String accountId,
    String storagePrefix = 'aqualedger.feed-products.local.v1',
  }) : storageKey = '$storagePrefix:$accountId';
  final String storageKey;
  Future<void> _writes = Future.value();

  Future<List<String>> products() async {
    final prefs = await SharedPreferences.getInstance();
    final unique = <String, String>{};
    for (final raw in prefs.getStringList(storageKey) ?? <String>[]) {
      final name = cleanFeedProductName(raw);
      if (name.isNotEmpty && name.length <= 120) {
        unique.putIfAbsent(feedProductNameKey(name), () => name);
      }
    }
    return unique.values.toList()
      ..sort((a, b) => feedProductNameKey(a).compareTo(feedProductNameKey(b)));
  }

  Future<String> add(String raw) {
    final result = _writes.then((_) async {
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
    _writes = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace stack) {},
    );
    return result;
  }
}
