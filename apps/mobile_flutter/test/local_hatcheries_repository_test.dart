import 'package:aqualedger_mobile/core/data/local_feed_products_repository.dart';
import 'package:aqualedger_mobile/core/data/local_hatcheries_repository.dart';
import 'package:aqualedger_mobile/core/data/session_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ProviderContainer account(String id) =>
      ProviderContainer(overrides: [authUserIdProvider.overrideWithValue(id)]);

  test(
    'manual hatcheries persist across reopening and stay account-local',
    () async {
      final first = account('farmer-a');
      await first
          .read(localHatcheriesRepositoryProvider)
          .add('  Coastal   Hatchery ');
      first.dispose();

      final reopened = account('farmer-a');
      final other = account('farmer-b');
      addTearDown(reopened.dispose);
      addTearDown(other.dispose);
      expect(await reopened.read(localHatcheriesProvider.future), [
        'Coastal Hatchery',
      ]);
      expect(await other.read(localHatcheriesProvider.future), isEmpty);
      expect(await reopened.read(localFeedProductsProvider.future), isEmpty);
    },
  );

  test(
    'remembered hatcheries normalize duplicate names and concurrent additions',
    () async {
      final container = account('farmer-a');
      addTearDown(container.dispose);
      final repository = container.read(localHatcheriesRepositoryProvider);
      await Future.wait([
        repository.add('Coastal Hatchery'),
        repository.add(' coastal  hatchery '),
        repository.add('Blue Water Hatchery'),
      ]);
      expect(await repository.products(), [
        'Blue Water Hatchery',
        'Coastal Hatchery',
      ]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), {'aqualedger.hatcheries.local.v1:farmer-a'});
    },
  );

  test(
    'switching accounts replaces the remembered hatchery repository',
    () async {
      final container = account('farmer-a');
      addTearDown(container.dispose);
      final first = container.read(localHatcheriesRepositoryProvider);
      await first.add('Farmer A Hatchery');
      container.updateOverrides([
        authUserIdProvider.overrideWithValue('farmer-b'),
      ]);
      final second = container.read(localHatcheriesRepositoryProvider);
      expect(identical(first, second), isFalse);
      expect(await second.products(), isEmpty);
    },
  );
}
