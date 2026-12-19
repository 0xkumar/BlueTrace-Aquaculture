import 'package:aqualedger_mobile/core/data/farm_activity_repository.dart';
import 'package:aqualedger_mobile/core/domain/farm_activity.dart';
import 'package:aqualedger_mobile/core/domain/pond_activity.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/farm_activity.dart';

void main() {
  test('uneven feeds merge in stable time order across every page', () async {
    final ponds = FarmPonds([
      for (final n in [12, 11, 10, 8, 4, 2]) farmPond('p$n', n),
    ]);
    final store = FarmStore([
      for (final n in [9, 7, 6, 5, 3, 1]) farmStore('s$n', n),
    ]);
    final repo = FarmActivityRepository(
      ponds: ponds,
      store: store,
      batchSize: 2,
    );
    FarmActivityCursor? cursor;
    final rows = <FarmActivity>[];
    do {
      final page = await repo.load('farm', before: cursor, pageSize: 3);
      rows.addAll(page.items);
      cursor = page.next;
    } while (cursor != null);
    expect(
      rows.map((r) => r.occurredAt.minute),
      List.generate(12, (i) => 12 - i),
    );
    expect(rows.map((r) => r.key).toSet(), hasLength(12));
    expect(ponds.farms.toSet(), {'farm'});
    expect(store.farms.toSet(), {'farm'});
  });

  test(
    'same-time source keys never collide or disappear at page boundaries',
    () async {
      final repo = FarmActivityRepository(
        ponds: FarmPonds([farmPond('same', 10), farmPond('older', 5)]),
        store: FarmStore([farmStore('same', 10), farmStore('older', 5)]),
        batchSize: 1,
      );
      final keys = <String>[];
      FarmActivityCursor? cursor;
      do {
        final page = await repo.load('farm', before: cursor, pageSize: 1);
        keys.addAll(page.items.map((r) => r.key));
        cursor = page.next;
      } while (cursor != null);
      expect(keys, ['store:same', 'ponds:same', 'store:older', 'ponds:older']);
    },
  );

  test(
    'product filters scan older pages, retain all ponds and exclude Store when requested',
    () async {
      final ponds = FarmPonds([
        for (var n = 10; n > 0; n--)
          farmPond(
            'p$n',
            n,
            category: n > 2 ? 'Feed' : 'Minerals',
            pond: 'Pond $n',
          ),
      ]);
      final store = FarmStore([farmStore('s', 20, category: 'Minerals')]);
      final repo = FarmActivityRepository(
        ponds: ponds,
        store: store,
        batchSize: 2,
        maxScanPerLoad: 2,
      );
      const filter = FarmActivityFilter(
        source: FarmActivitySource.ponds,
        product: FarmActivityProduct.minerals,
      );
      FarmActivityCursor? cursor;
      final matches = <FarmActivity>[];
      var emptyPages = 0;
      do {
        final page = await repo.load('farm', filter: filter, before: cursor);
        if (page.items.isEmpty) emptyPages++;
        matches.addAll(page.items);
        cursor = page.next;
      } while (cursor != null);
      expect(emptyPages, greaterThan(0));
      expect(matches.map((r) => r.name), ['Pond 2', 'Pond 1']);
      expect(store.farms, isEmpty);
    },
  );

  test('Store-only query does not call a forbidden Pond feed', () async {
    final ponds = FarmPonds([], fail: true);
    final repo = FarmActivityRepository(
      ponds: ponds,
      store: FarmStore([farmStore('s', 1)]),
    );
    final page = await repo.load(
      'farm',
      filter: const FarmActivityFilter(source: FarmActivitySource.store),
    );
    expect(page.items.single.source, FarmActivitySource.store);
    expect(ponds.farms, isEmpty);
  });

  test(
    'combined feed fails visibly when either authorized source fails',
    () async {
      final repo = FarmActivityRepository(
        ponds: FarmPonds([], fail: true),
        store: FarmStore([farmStore('s', 1)]),
      );
      await expectLater(repo.load('farm'), throwsStateError);
    },
  );

  test(
    'cursors cannot be reused for another farm, product, or search',
    () async {
      final repo = FarmActivityRepository(
        ponds: FarmPonds([farmPond('p', 2), farmPond('q', 1)]),
        store: FarmStore([]),
      );
      final first = await repo.load('farm', pageSize: 1);
      expect(first.next, isNotNull);
      await expectLater(
        repo.load('other', before: first.next),
        throwsArgumentError,
      );
      await expectLater(
        repo.load(
          'farm',
          before: first.next,
          filter: const FarmActivityFilter(product: FarmActivityProduct.feed),
        ),
        throwsArgumentError,
      );
      await expectLater(
        repo.load(
          'farm',
          before: first.next,
          filter: const FarmActivityFilter(query: 'Pond'),
        ),
        throwsArgumentError,
      );
    },
  );

  test(
    'search reaches older pages and cannot match a different farm',
    () async {
      final repo = FarmActivityRepository(
        ponds: FarmPonds([
          farmPond('new', 3),
          farmPond('old', 1, pond: 'West pond'),
        ]),
        store: FarmStore([]),
        batchSize: 1,
      );
      final page = await repo.load(
        'farm',
        filter: const FarmActivityFilter(query: 'West pond'),
      );
      expect(page.items.single.pond!.key, 'old');
    },
  );

  test(
    'mineral and probiotic categories work for branded products and deletions',
    () {
      final mineral = FarmActivity.pond(
        farmPond('m', 1, category: 'Minerals', type: 'Delete'),
      );
      final probiotic = FarmActivity.store(
        farmStore('b', 1, category: 'Probiotics', type: 'purchase_deleted'),
      );
      expect(
        const FarmActivityFilter(
          product: FarmActivityProduct.minerals,
        ).accepts(mineral),
        isTrue,
      );
      expect(
        const FarmActivityFilter(
          product: FarmActivityProduct.probiotics,
        ).accepts(probiotic),
        isTrue,
      );
      expect(
        const FarmActivityFilter(
          product: FarmActivityProduct.feed,
        ).accepts(probiotic),
        isFalse,
      );
      expect(mineral.quantity, '15 kg');
    },
  );

  test(
    'edits can be found by either historical category without changing snapshots',
    () {
      final item = FarmActivity.pond(
        PondActivity.fromJson({
          'event_key': 'edit',
          'activity_type': 'Edit',
          'category': 'Probiotics',
          'pond_name': 'Pond 1',
          'actor_name': 'Ravi',
          'occurred_at': '2026-12-18T08:00:00Z',
          'activity_date': '2026-12-18',
          'activity_time': '13:30',
          'before_value': {
            'category': 'Minerals',
            'product': 'Brand A',
            'quantity': 1,
            'unit': 'kg',
          },
          'after_value': {
            'category': 'Probiotics',
            'product': 'Brand B',
            'quantity': 2,
            'unit': 'kg',
          },
        }),
      );
      expect(
        const FarmActivityFilter(
          product: FarmActivityProduct.minerals,
        ).accepts(item),
        isTrue,
      );
      expect(
        const FarmActivityFilter(
          product: FarmActivityProduct.probiotics,
        ).accepts(item),
        isTrue,
      );
      expect(item.pond!.before!['product'], 'Brand A');
      expect(item.pond!.after!['product'], 'Brand B');
    },
  );
}
