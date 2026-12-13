import 'package:aqualedger_mobile/core/data/local_feed_products_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'manual names survive reopening and stay private to each account',
    () async {
      await LocalFeedProductsRepository(
        accountId: 'owner',
      ).add('  Local   shrimp feed  ');
      expect(await LocalFeedProductsRepository(accountId: 'owner').products(), [
        'Local shrimp feed',
      ]);
      expect(
        await LocalFeedProductsRepository(accountId: 'manager').products(),
        isEmpty,
      );
    },
  );
  test('case and whitespace duplicates reuse the first name', () async {
    final repo = LocalFeedProductsRepository(accountId: 'owner');
    expect(await repo.add('Local Feed'), 'Local Feed');
    expect(await repo.add('  LOCAL  feed '), 'Local Feed');
    expect(await repo.products(), ['Local Feed']);
  });
  test('simultaneous additions retain every product', () async {
    final repo = LocalFeedProductsRepository(accountId: 'owner');
    await Future.wait([
      repo.add('Feed B'),
      repo.add('Feed A'),
      repo.add('feed b'),
    ]);
    expect(await repo.products(), ['Feed A', 'Feed B']);
  });
  test('invalid names do not prevent subsequent valid additions', () async {
    final repo = LocalFeedProductsRepository(accountId: 'owner');
    for (final name in ['   ', 'x' * 121]) {
      await expectLater(repo.add(name), throwsFormatException);
    }
    await repo.add('Valid feed');
    expect(await repo.products(), ['Valid feed']);
  });
}
