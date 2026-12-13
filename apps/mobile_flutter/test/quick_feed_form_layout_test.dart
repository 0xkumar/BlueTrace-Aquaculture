import 'dart:convert';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'record_form_test_support.dart';

class _FailingStock extends InventoryRepository {
  _FailingStock() : super(demo: true);
  bool fail = true;
  @override
  Future<List<InventoryItem>> stock(String farm) async {
    if (fail) throw Exception('offline');
    return super.stock(farm);
  }
}

ScrollPosition _recordScroll(WidgetTester tester) =>
    tester.widget<ListView>(find.byType(ListView)).controller!.position;

void _expectInlineAddAtBottom(WidgetTester tester, {bool feed = true}) {
  final add = find.byKey(ValueKey('add-${feed ? 'feed' : 'treatment'}'));
  final save = find.byKey(ValueKey('save-${feed ? 'feed' : 'treatment'}'));
  final list = find.byType(ListView);
  expect(add.hitTestable(), findsOneWidget);
  expect(find.ancestor(of: add, matching: list), findsOneWidget);
  expect(save, findsNothing);
  final position = _recordScroll(tester);
  expect(position.pixels, closeTo(position.maxScrollExtent, .5));
  expect(
    tester.getRect(add).top,
    greaterThanOrEqualTo(tester.getRect(list).top),
  );
  expect(tester.getRect(add).bottom, lessThan(tester.getRect(list).bottom));
}

void main() {
  setUp(seedRecordPond);
  testWidgets(
    'feed opens ready to choose Store stock and Save deducts its quantity',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordFeedPurchase(), 'initial-feed');
      await pumpRecordForm(tester, repo: repo);
      expect(find.text('Feeding Date *'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(find.byKey(const ValueKey('add-feed')), findsNothing);
      expect(recordQuantity(), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Stock'), findsNothing);
      expect(find.text('Time *'), findsNothing);
      expect(find.byType(RadioGroup<bool>), findsNothing);
      expect(find.text('From Store'), findsNothing);
      expect(find.text('Quantity *'), findsOneWidget);
      expect(find.text('Feed 1 *'), findsNothing);
      await chooseRecordProduct(tester, 'Avanti · Feed 2');
      await tester.enterText(recordQuantity(), '12.5');
      await saveRecordForm(tester);
      expect(recordOptions(), findsWidgets);
      expect(tester.widget<TextField>(recordQuantity()).enabled, isFalse);
      final rows = (await SharedPreferences.getInstance()).getStringList(
        QuickInputRepository.feedKey,
      )!;
      final entry = jsonDecode(rows.single);
      expect(entry['quantity_kg'], 12.5);
      expect(entry['session_number'], 1);
      expect(entry['cost_snapshot'], 500);
      expect(entry['inventory_product_id'], isNotNull);
      expect((await repo.stock('farm')).single.remaining, 87.5);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'saving numbered feeds and corrections scrolls to the original inline Add',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordFeedPurchase(), 'first');
      await repo.purchase(recordFeedPurchase(number: 3), 'second');
      await pumpRecordForm(tester, repo: repo);
      for (var i = 1; i <= 7; i++) {
        await addRecord(tester);
        await chooseRecordProduct(
          tester,
          i.isEven ? 'Avanti · Feed 3' : 'Avanti · Feed 2',
        );
        await tester.ensureVisible(recordQuantity().last);
        expect(find.text('Feed $i'), findsOneWidget);
        final currentCard = find
            .ancestor(
              of: recordQuantity().last,
              matching: find.byWidgetPredicate(
                (widget) => widget is Container && widget.key is GlobalKey,
              ),
            )
            .first;
        expect(
          find.descendant(of: currentCard, matching: find.text('Quantity *')),
          findsOneWidget,
        );
        expect(find.textContaining('Morning Feed'), findsNothing);
        expect(find.textContaining('Afternoon Feed'), findsNothing);
        expect(find.textContaining('Evening Feed'), findsNothing);
        await tester.enterText(recordQuantity().last, '$i');
        await saveRecordForm(tester);
        _expectInlineAddAtBottom(tester);
      }
      expect(recordOptions(), findsWidgets);
      final entries = await repo.recordEntries(
        testRecordPond(),
        feed: true,
        date: DateTime.now(),
      );
      expect(entries, hasLength(7));
      expect(entries.map((row) => row.quantity), [1, 2, 3, 4, 5, 6, 7]);
      expect(
        entries[0].inventoryProductId,
        isNot(entries[1].inventoryProductId),
      );
      final stock = await repo.stock('farm');
      expect(stock.firstWhere((item) => item.name.endsWith('2')).remaining, 84);
      expect(stock.firstWhere((item) => item.name.endsWith('3')).remaining, 88);
      await saveRecordForm(tester);
      expect(find.text('Save changes'), findsOneWidget);
      _recordScroll(tester).jumpTo(0);
      await tester.pumpAndSettle();
      await tester.ensureVisible(recordQuantity().first);
      await tester.pumpAndSettle();
      await tester.enterText(recordQuantity().first, '1.5');
      _recordScroll(tester).jumpTo(0);
      await tester.pumpAndSettle();
      await saveRecordForm(tester);
      _expectInlineAddAtBottom(tester);
      expect(
        (await repo.recordEntries(
          testRecordPond(),
          feed: true,
          date: DateTime.now(),
        )).first.quantity,
        1.5,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('an untouched form can change date and save backdated feed', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(
      recordFeedPurchase(
        recordDate: DateTime.now().subtract(const Duration(days: 30)),
      ),
      'backdated-stock',
    );
    await pumpRecordForm(tester, repo: repo);
    final india = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    final today = DateTime(india.year, india.month, india.day);
    final yesterday = today.subtract(const Duration(days: 1));
    await tester.tap(find.byKey(const ValueKey('feed-date')));
    await tester.pumpAndSettle();
    if (today.day == 1) {
      await tester.tap(find.byTooltip('Previous month'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('${yesterday.day}').last);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Change feeding date?'), findsNothing);
    await chooseRecordProduct(tester, 'Avanti · Feed 2');
    await tester.enterText(recordQuantity(), '3');
    await saveRecordForm(tester);
    expect(
      (await repo.recordEntries(
        testRecordPond(),
        feed: true,
        date: yesterday,
      )).single.quantity,
      3,
    );
    expect(
      await repo.recordEntries(testRecordPond(), feed: true, date: today),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('Add after Save remembers feed and keeps old records locked', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(recordFeedPurchase(), 'initial-feed');
    await pumpRecordForm(tester, repo: repo);
    await addRecord(tester);
    await chooseRecordProduct(tester, 'Avanti · Feed 2');
    await tester.enterText(recordQuantity(), '5');
    await saveRecordForm(tester);
    await addRecord(tester);
    expect(recordQuantity(), findsNWidgets(2));
    expect(
      find.text((await repo.stock('farm')).single.variantLabel),
      findsNWidgets(2),
    );
    expect(
      tester.widget<TextField>(recordQuantity().last).controller!.text,
      isEmpty,
    );
    expect(
      tester.widget<TextField>(recordQuantity().last).focusNode!.hasFocus,
      isTrue,
    );
    await tester.enterText(recordQuantity().last, '6');
    await saveRecordForm(tester);
    final rows = await InventoryRepository(
      demo: true,
    ).recordEntries(testRecordPond(), feed: true, date: DateTime.now());
    expect(rows.map((row) => row.quantity), [5, 6]);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Edit and Cancel restore saved data; correction replaces Store usage',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordFeedPurchase(), 'first');
      await pumpRecordForm(tester, repo: repo);
      await addRecord(tester);
      await chooseRecordProduct(tester, 'Avanti · Feed 2');
      await tester.enterText(recordQuantity(), '10');
      await saveRecordForm(tester);
      await saveRecordForm(tester);
      expect(find.text('Save changes'), findsOneWidget);
      await tester.enterText(recordQuantity(), '15');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect((await repo.stock('farm')).single.remaining, 90);
      await saveRecordForm(tester);
      await tester.enterText(recordQuantity(), '15');
      await saveRecordForm(tester);
      expect((await repo.stock('farm')).single.remaining, 85);
      await tester.pumpWidget(const SizedBox());
      await pumpRecordForm(tester, repo: repo);
      expect(recordOptions(), findsWidgets);
      expect(recordQuantity(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'invalid quantities and Store oversell keep drafts and do not deduct',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordFeedPurchase(), 'first');
      await pumpRecordForm(tester, repo: repo);
      await addRecord(tester);
      await chooseRecordProduct(tester, 'Avanti · Feed 2');
      for (final value in ['', '0', '-1', '1.1234', '101']) {
        await tester.ensureVisible(recordQuantity());
        await tester.enterText(recordQuantity(), value);
        await saveRecordForm(tester);
        expect(find.text('Save'), findsOneWidget);
        expect((await repo.stock('farm')).single.remaining, 100);
      }
      expect(
        (await SharedPreferences.getInstance()).getStringList(
          QuickInputRepository.feedKey,
        ),
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Save remains visible with keyboard space at small widths', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(recordFeedPurchase(), 'initial-feed');
    await pumpRecordForm(tester, repo: repo);
    await addRecord(tester);
    await chooseRecordProduct(tester, 'Avanti · Feed 2');
    await tester.enterText(recordQuantity(), '1');
    for (final width in [320.0, 360.0, 390.0]) {
      tester.view.physicalSize = Size(width, 844);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byKey(const ValueKey('save-feed'))).bottom,
        lessThanOrEqualTo(544),
      );
      expect(tester.takeException(), isNull);
    }
    tester.view.resetViewInsets();
  });
  testWidgets(
    'Feed and Treatment scroll to inline Add on compact screens with larger text',
    (tester) async {
      for (final feed in [true, false]) {
        seedRecordPond();
        final repo = InventoryRepository(demo: true);
        await repo.purchase(
          feed ? recordFeedPurchase() : recordTreatmentPurchase(),
          'initial-stock',
        );
        await pumpRecordForm(tester, feed: feed, repo: repo, textScale: 1.4);
        tester.view.physicalSize = const Size(320, 640);
        await tester.pumpAndSettle();
        await chooseRecordProduct(
          tester,
          feed ? 'Avanti · Feed 2' : 'Pond Care',
        );
        await tester.ensureVisible(recordQuantity());
        await tester.enterText(recordQuantity(), '3');
        await saveRecordForm(tester, feed: feed);
        final add = find.byKey(ValueKey('add-${feed ? 'feed' : 'treatment'}'));
        _expectInlineAddAtBottom(tester, feed: feed);
        expect(tester.getRect(add).bottom, lessThan(640));
        await tester.tap(add);
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(recordQuantity().last).controller!.text,
          isEmpty,
        );
        expect(tester.widget<TextField>(recordQuantity().last).enabled, isTrue);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
  testWidgets(
    'successful Save follows the bottom as the keyboard closes on compact screens',
    (tester) async {
      for (final feed in [true, false]) {
        seedRecordPond();
        final repo = InventoryRepository(demo: true);
        await repo.purchase(
          feed ? recordFeedPurchase() : recordTreatmentPurchase(),
          'initial-stock',
        );
        await pumpRecordForm(tester, feed: feed, repo: repo, textScale: 1.4);
        tester.view.physicalSize = const Size(320, 640);
        await tester.pumpAndSettle();
        await chooseRecordProduct(
          tester,
          feed ? 'Avanti · Feed 2' : 'Pond Care',
        );
        await tester.ensureVisible(recordQuantity());
        await tester.pumpAndSettle();
        await tester.enterText(recordQuantity(), '3');
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        _recordScroll(tester).jumpTo(0);
        await tester.pumpAndSettle();
        await saveRecordForm(tester, feed: feed);
        _expectInlineAddAtBottom(tester, feed: feed);

        for (final inset in [240.0, 150.0, 60.0, 0.0]) {
          tester.view.viewInsets = FakeViewPadding(bottom: inset);
          await tester.pump(const Duration(milliseconds: 60));
        }
        await tester.pumpAndSettle();
        _expectInlineAddAtBottom(tester, feed: feed);

        await tester.tap(
          find.byKey(ValueKey('add-${feed ? 'feed' : 'treatment'}')),
        );
        await tester.pumpAndSettle();
        if (!feed) await chooseRecordProduct(tester, 'Pond Care');
        await tester.ensureVisible(recordQuantity().last);
        await tester.pumpAndSettle();
        await tester.enterText(recordQuantity().last, '4');
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        _recordScroll(tester).jumpTo(0);
        await tester.pumpAndSettle();
        await saveRecordForm(tester, feed: feed);
        _expectInlineAddAtBottom(tester, feed: feed);
        await tester.drag(find.byType(ListView), const Offset(0, 1500));
        await tester.pumpAndSettle();
        expect(_recordScroll(tester).pixels, closeTo(0, .5));
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(_recordScroll(tester).pixels, closeTo(0, .5));
        expect(_recordScroll(tester).maxScrollExtent, greaterThan(100));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        tester.view.resetViewInsets();
      }
    },
  );
  testWidgets(
    'failed saves reveal the invalid draft and preserve saved records',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordFeedPurchase(), 'first');
      await pumpRecordForm(tester, repo: repo);
      for (var feed = 1; feed <= 3; feed++) {
        await addRecord(tester);
        if (feed == 1) await chooseRecordProduct(tester, 'Avanti · Feed 2');
        await tester.ensureVisible(recordQuantity().last);
        await tester.pumpAndSettle();
        await tester.enterText(recordQuantity().last, '1');
        await saveRecordForm(tester);
      }
      await addRecord(tester);
      await tester.ensureVisible(recordQuantity().last);
      await tester.pumpAndSettle();
      await tester.enterText(recordQuantity().last, '101');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      _recordScroll(tester).jumpTo(0);
      await tester.pumpAndSettle();
      await saveRecordForm(tester);
      expect(find.byKey(const ValueKey('add-feed')), findsNothing);
      expect(find.text('Save'), findsOneWidget);
      expect(recordQuantity().last.hitTestable(), findsOneWidget);
      expect(find.textContaining('Not enough stock.').hitTestable(), findsOneWidget);
      expect(
        tester.widget<TextField>(recordQuantity().last).controller!.text,
        '101',
      );
      expect((await repo.stock('farm')).single.remaining, 97);
      expect(
        await repo.recordEntries(
          testRecordPond(),
          feed: true,
          date: DateTime.now(),
        ),
        hasLength(3),
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('a failed initial read can be retried before adding', (
    tester,
  ) async {
    final repo = _FailingStock();
    await pumpRecordForm(tester, repo: repo);
    expect(find.text('Retry loading records'), findsOneWidget);
    repo.fail = false;
    await tester.tap(find.text('Retry loading records'));
    await tester.pumpAndSettle();
    await addRecord(tester);
    expect(recordQuantity(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('entry fields fit narrow screens with larger text', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(recordFeedPurchase(), 'initial-feed');
    await pumpRecordForm(tester, repo: repo, textScale: 1.4);
    tester.view.physicalSize = const Size(320, 640);
    await addRecord(tester);
    await chooseRecordProduct(tester, 'Avanti · Feed 2');
    await tester.enterText(recordQuantity(), '4');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
