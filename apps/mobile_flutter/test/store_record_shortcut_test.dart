import 'dart:async';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:aqualedger_mobile/features/farmer/inline_pond_record_form.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'record_form_test_support.dart';

const _shortage = 'Not enough stock. Reduce the quantity or add stock first.';

Finder _hint() => find.byWidgetPredicate(
  (widget) =>
      widget is Text &&
      (widget.key as ValueKey?)?.value.toString().startsWith(
            'store-record-shortcut-',
          ) ==
          true,
);

Finder _link() => find.byWidgetPredicate(
  (widget) =>
      widget is TextButton &&
      (widget.key as ValueKey?)?.value.toString().startsWith(
            'add-store-record-',
          ) ==
          true,
);

DateTime _today() => DateUtils.dateOnly(
  DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)),
);

InventoryPurchase _purchase(bool feed) =>
    feed ? recordFeedPurchase() : recordTreatmentPurchase();

class _ControlledStockRepository extends InventoryRepository {
  _ControlledStockRepository() : super(demo: true);

  Future<List<InventoryItem>>? response;
  int stockCalls = 0;

  @override
  Future<List<InventoryItem>> stock(String farm) {
    stockCalls++;
    return response ?? super.stock(farm);
  }
}

Future<void> _quantity(WidgetTester tester, String value) async {
  await tester.ensureVisible(recordQuantity().last);
  await tester.enterText(recordQuantity().last, value);
  await tester.pumpAndSettle();
}

Future<void> _openShortcut(WidgetTester tester, {bool first = false}) async {
  final link = first ? _link().first : _link().last;
  await tester.ensureVisible(link);
  await tester.tap(link);
  await tester.pumpAndSettle();
}

Future<void> _returnFromStore(WidgetTester tester) async {
  Navigator.of(tester.element(find.byType(InventoryManageItemScreen))).pop();
  await tester.pumpAndSettle();
}

void main() {
  setUp(seedRecordPond);

  for (final feed in [true, false]) {
    final title = feed ? 'Feed' : 'Treatment';

    testWidgets('$title Store shortcut follows the selected stock threshold', (
      tester,
    ) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(_purchase(feed), 'initial-stock');
      final item = (await repo.stock('farm')).single;
      await pumpRecordForm(tester, feed: feed, repo: repo);

      expect(_hint(), findsNothing);
      expect(find.byType(RadioGroup<bool>), findsNothing);
      expect(find.text('From Store'), findsNothing);
      expect(find.text('Yes'), findsNothing);
      expect(find.text('No'), findsNothing);
      await _quantity(tester, '101');
      expect(_hint(), findsNothing, reason: 'A product must be selected.');
      await chooseRecordProduct(tester, item.name);
      expect(_hint(), findsOneWidget);

      for (final value in [
        '100',
        '99.999',
        '',
        '0',
        '-1',
        'not a number',
        'NaN',
        'Infinity',
        '100.0001',
        '1000000000',
      ]) {
        await _quantity(tester, value);
        expect(_hint(), findsNothing, reason: 'Quantity: $value');
      }
      await _quantity(tester, '100.001');
      expect(_hint(), findsOneWidget);
      expect(
        tester
            .widget<Text>(_hint())
            .textSpan!
            .toPlainText()
            .replaceAll('\uFFFC', 'Here'),
        'You Can add the product to the Store by tapping Here',
      );
      await _quantity(tester, '100');
      expect(_hint(), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      '$title hides the shortage shortcut while stock reloads or fails',
      (tester) async {
        final repo = _ControlledStockRepository();
        await repo.purchase(_purchase(feed), 'initial-stock');
        final item = (await repo.stock('farm')).single;
        await pumpRecordForm(tester, feed: feed, repo: repo);
        await chooseRecordProduct(tester, item.name);
        await _quantity(tester, '101');
        expect(_hint(), findsOneWidget);

        final scope = ProviderScope.containerOf(
          tester.element(find.byType(InlinePondRecordForm)),
          listen: false,
        );
        final pending = Completer<List<InventoryItem>>();
        repo.response = pending.future;
        scope.invalidate(inventoryStockProvider('farm'));
        await tester.pump();
        await tester.pump();
        expect(_hint(), findsNothing, reason: 'Cached stock is refreshing.');
        pending.completeError(StateError('Store is unavailable'));
        await tester.pumpAndSettle();
        expect(_hint(), findsNothing);
        expect(find.text('Retry Store products'), findsOneWidget);

        repo.response = Future.value(<InventoryItem>[]);
        scope.invalidate(inventoryStockProvider('farm'));
        await tester.pumpAndSettle();
        expect(
          _hint(),
          findsOneWidget,
          reason: 'An empty Store offers restocking.',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '$title saved cards hide the shortcut while a new card can show it',
      (tester) async {
        final repo = InventoryRepository(demo: true);
        await repo.purchase(_purchase(feed), 'initial-stock');
        final item = (await repo.stock('farm')).single;
        await pumpRecordForm(tester, feed: feed, repo: repo);
        await chooseRecordProduct(tester, item.name);
        await _quantity(tester, '101');
        expect(_hint(), findsOneWidget);
        await _quantity(tester, '2');
        expect(_hint(), findsNothing);
        await saveRecordForm(tester, feed: feed);
        expect(_hint(), findsNothing);
        await addRecord(tester, feed: feed);
        if (!feed) await chooseRecordProduct(tester, item.name);
        await _quantity(tester, '99');
        expect(_hint(), findsOneWidget);
        expect(
          tester.widget<TextField>(recordQuantity().first).enabled,
          isFalse,
        );
        expect(tester.widget<TextField>(recordQuantity().last).enabled, isTrue);
        expect(
          await repo.recordEntries(
            testRecordPond(),
            feed: feed,
            date: _today(),
          ),
          hasLength(1),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '$title restocking clears a failed Save and preserves the draft',
      (tester) async {
        final repo = _ControlledStockRepository();
        await repo.purchase(_purchase(feed), 'initial-stock');
        final item = (await repo.stock('farm')).single;
        await pumpRecordForm(tester, feed: feed, repo: repo);
        await chooseRecordProduct(tester, item.name);
        await _quantity(tester, '101');
        await saveRecordForm(tester, feed: feed);
        expect(find.text(_shortage), findsOneWidget);
        final quantityKey = tester.widget<TextField>(recordQuantity()).key;
        final callsBefore = repo.stockCalls;
        await _openShortcut(tester);
        final store = tester.widget<InventoryManageItemScreen>(
          find.byType(InventoryManageItemScreen),
        );
        expect(store.farm.id, testRecordPond().farmId);
        expect(store.farm.name, testRecordPond().farmName);
        expect(store.initialCategory, feed ? 'Feed' : 'Probiotics');
        await repo.purchase(_purchase(feed), 'new-stock');
        await _returnFromStore(tester);

        expect(repo.stockCalls, greaterThan(callsBefore));
        expect(tester.widget<TextField>(recordQuantity()).key, quantityKey);
        expect(
          tester.widget<TextField>(recordQuantity()).controller!.text,
          '101',
        );
        expect(find.text(item.variantLabel), findsOneWidget);
        expect(find.text('200 kg available in Store'), findsOneWidget);
        expect(_hint(), findsNothing);
        expect(find.text(_shortage), findsNothing);
        expect(
          await repo.recordEntries(
            testRecordPond(),
            feed: feed,
            date: _today(),
          ),
          isEmpty,
        );
        await saveRecordForm(tester, feed: feed);
        expect((await repo.stock('farm')).single.remaining, 99);
        expect(
          (await repo.recordEntries(
            testRecordPond(),
            feed: feed,
            date: _today(),
          )).single.quantity,
          101,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '$title retains shortage errors after partial refill or failed refresh',
      (tester) async {
        final repo = _ControlledStockRepository();
        await repo.purchase(_purchase(feed), 'initial-stock');
        final item = (await repo.stock('farm')).single;
        await pumpRecordForm(tester, feed: feed, repo: repo);
        await chooseRecordProduct(tester, item.name);
        await _quantity(tester, '250');
        await saveRecordForm(tester, feed: feed);
        expect(find.text(_shortage), findsOneWidget);
        await _openShortcut(tester);
        await repo.purchase(_purchase(feed), 'partial-refill');
        await _returnFromStore(tester);
        expect(find.text('200 kg available in Store'), findsOneWidget);
        expect(find.text(_shortage), findsOneWidget);
        expect(_hint(), findsOneWidget);

        await _openShortcut(tester);
        await repo.purchase(_purchase(feed), 'sufficient-refill');
        final failed = Completer<List<InventoryItem>>();
        repo.response = failed.future;
        Navigator.of(
          tester.element(find.byType(InventoryManageItemScreen)),
        ).pop();
        await tester.pump();
        await tester.pump();
        expect(find.text(_shortage), findsOneWidget);
        failed.completeError(StateError('Store unavailable'));
        await tester.pumpAndSettle();
        expect(find.text(_shortage), findsOneWidget);
        expect(find.text('Retry Store products'), findsOneWidget);
        expect(
          tester.widget<TextField>(recordQuantity()).controller!.text,
          '250',
        );

        repo.response = null;
        await tester.tap(find.text('Retry Store products'));
        await tester.pumpAndSettle();
        expect(find.text(_shortage), findsNothing);
        expect(_hint(), findsNothing);
        expect(find.text('300 kg available in Store'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '$title restocking clears a shortage returned by Save after a stock race',
      (tester) async {
        final repo = InventoryRepository(demo: true);
        await repo.purchase(_purchase(feed), 'initial-stock');
        final item = (await repo.stock('farm')).single;
        await pumpRecordForm(tester, feed: feed, repo: repo);
        await chooseRecordProduct(tester, item.name);
        await _quantity(tester, '99');
        // Another inventory action consumes the cached stock before Save.
        await repo.removeStock(
          farmId: 'farm',
          productId: item.id,
          quantity: 100,
          unit: 'kg',
          request: 'concurrent-removal',
        );
        await saveRecordForm(tester, feed: feed);
        expect(find.text(_shortage), findsOneWidget);
        expect(_hint(), findsOneWidget);
        await _openShortcut(tester);
        await repo.purchase(_purchase(feed), 'refill-after-race');
        await _returnFromStore(tester);
        expect(find.text(_shortage), findsNothing);
        expect(_hint(), findsNothing);
        expect(
          tester.widget<TextField>(recordQuantity()).controller!.text,
          '99',
        );
        expect(await repo.recordEntries(testRecordPond(), feed: feed), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '$title shortage uses the credited balance for all edited rows',
      (tester) async {
        final repo = InventoryRepository(demo: true);
        await repo.purchase(_purchase(feed), 'initial-stock');
        final item = (await repo.stock('farm')).single;
        await pumpRecordForm(tester, feed: feed, repo: repo);
        await chooseRecordProduct(tester, item.name);
        await _quantity(tester, '40');
        await saveRecordForm(tester, feed: feed);
        await addRecord(tester, feed: feed);
        if (!feed) await chooseRecordProduct(tester, item.name);
        await _quantity(tester, '30');
        await saveRecordForm(tester, feed: feed);
        expect((await repo.stock('farm')).single.remaining, 30);
        await saveRecordForm(tester, feed: feed);
        expect(find.text('Save changes'), findsOneWidget);
        expect(_hint(), findsNothing);
        await tester.ensureVisible(recordQuantity().first);
        await tester.enterText(recordQuantity().first, '60');
        await _quantity(tester, '50');
        expect(_hint(), findsNWidgets(2));
        await saveRecordForm(tester, feed: feed);
        expect(find.text(_shortage), findsNWidgets(2));
        expect((await repo.stock('farm')).single.remaining, 30);
        await _quantity(tester, '40');
        expect(_hint(), findsNothing);
        await saveRecordForm(tester, feed: feed);
        expect((await repo.stock('farm')).single.remaining, 0);
        expect(
          (await repo.recordEntries(
            testRecordPond(),
            feed: feed,
            date: _today(),
          )).map((row) => row.quantity),
          [60, 40],
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('$title refresh clears only replenished product errors', (
      tester,
    ) async {
      final repo = InventoryRepository(demo: true);
      final firstPurchase = _purchase(feed);
      final secondPurchase = feed
          ? recordFeedPurchase(number: 3)
          : recordTreatmentPurchase(category: 'Minerals', name: 'Mineral care');
      await repo.purchase(firstPurchase, 'first-stock');
      await repo.purchase(secondPurchase, 'second-stock');
      final stock = await repo.stock('farm');
      final first = stock.firstWhere(
        (item) => item.category == (feed ? 'Feed' : 'Probiotics'),
      );
      final second = stock.firstWhere((item) => item.id != first.id);
      await repo.saveRecordEntries(testRecordPond(), [
        for (final (index, item) in [first, second].indexed)
          PondRecordEntry(
            id: 'saved-$index',
            date: _today(),
            name: item.name,
            quantity: 1,
            session: index + 1,
            inventoryProductId: item.id,
            unit: 'kg',
          ),
      ], feed: feed);
      await pumpRecordForm(tester, feed: feed, repo: repo);
      await saveRecordForm(tester, feed: feed);
      await tester.ensureVisible(recordQuantity().first);
      await tester.enterText(recordQuantity().first, '101');
      await _quantity(tester, '101');
      await saveRecordForm(tester, feed: feed);
      expect(find.text(_shortage), findsNWidgets(2));
      await _openShortcut(tester, first: true);
      await repo.purchase(firstPurchase, 'first-refill');
      await _returnFromStore(tester);
      expect(find.text(_shortage), findsOneWidget);
      expect(_hint(), findsOneWidget);
      expect(
        tester.widget<TextField>(recordQuantity().first).controller!.text,
        '101',
      );
      expect(
        tester.widget<TextField>(recordQuantity().last).controller!.text,
        '101',
      );
      await _openShortcut(tester);
      await _returnFromStore(tester);
      expect(find.text(_shortage), findsOneWidget);
      await _openShortcut(tester);
      await repo.purchase(secondPurchase, 'second-refill');
      await _returnFromStore(tester);
      expect(find.text(_shortage), findsNothing);
      expect(_hint(), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$title Store hint fits narrow cards with large text', (
      tester,
    ) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(_purchase(feed), 'initial-stock');
      final item = (await repo.stock('farm')).single;
      await pumpRecordForm(tester, feed: feed, repo: repo, textScale: 1.5);
      tester.view.physicalSize = const Size(320, 844);
      await tester.pumpAndSettle();
      await chooseRecordProduct(tester, item.name);
      await _quantity(tester, '101');
      await tester.ensureVisible(_hint());
      await tester.pumpAndSettle();
      final message = tester.widget<Text>(_hint());
      expect(message.style!.color, const Color(0xFF56686D));
      expect(message.style!.fontSize, 12);
      final link = tester.widget<TextButton>(_link());
      expect(link.style!.foregroundColor!.resolve({}), const Color(0xFF0A6074));
      expect(
        link.style!.textStyle!.resolve({})!.decoration,
        TextDecoration.underline,
      );
      final card = find
          .ancestor(
            of: _hint(),
            matching: find.byWidgetPredicate(
              (widget) => widget is Container && widget.key is GlobalKey,
            ),
          )
          .first;
      final cardBounds = tester.getRect(card);
      final hintBounds = tester.getRect(_hint());
      expect(
        hintBounds.top,
        greaterThanOrEqualTo(tester.getRect(recordQuantity()).bottom),
      );
      expect(hintBounds.left, greaterThan(cardBounds.left));
      expect(hintBounds.right, lessThan(cardBounds.right));
      expect(hintBounds.bottom, lessThan(cardBounds.bottom));
      expect(tester.takeException(), isNull);
    });
  }

  for (final category in [
    'Probiotics',
    'Minerals',
    'Chemicals',
    'Supplements',
    'Other',
  ]) {
    testWidgets('Treatment Here opens Add a Store Record in $category', (
      tester,
    ) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordTreatmentPurchase(category: category), 'stock');
      final item = (await repo.stock('farm')).single;
      // Keep a zero-balance product selectable as well as low-stock products.
      if (category == 'Probiotics') {
        await repo.removeStock(
          farmId: 'farm',
          productId: item.id,
          quantity: 100,
          unit: 'kg',
          request: 'empty-store',
        );
      }
      await pumpRecordForm(tester, feed: false, repo: repo);
      await chooseRecordProduct(tester, item.name);
      await _quantity(tester, '101');
      await _openShortcut(tester);
      expect(
        tester
            .widget<InventoryManageItemScreen>(
              find.byType(InventoryManageItemScreen),
            )
            .initialCategory,
        category,
      );
      expect(find.text('Add a Store Record'), findsOneWidget);
      await _returnFromStore(tester);
      expect(
        tester.widget<TextField>(recordQuantity()).controller!.text,
        '101',
      );
      expect(tester.takeException(), isNull);
    });
  }
}
