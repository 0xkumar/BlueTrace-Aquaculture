import 'dart:async';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/inline_pond_record_form.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'record_form_test_support.dart';

Finder keyed(String prefix) => find.byWidgetPredicate(
  (w) =>
      w.key is ValueKey &&
      (w.key as ValueKey).value.toString().startsWith(prefix),
);
Finder categoryLink(String category) => find.byWidgetPredicate(
  (w) =>
      w is TextButton &&
      w.key is ValueKey &&
      (w.key as ValueKey).value.toString().startsWith('empty-add-store-') &&
      (w.key as ValueKey).value.toString().endsWith('-$category'),
);
Future<void> backFromStore(WidgetTester t) async {
  final screen = find.byType(InventoryScreen).evaluate().isNotEmpty
      ? find.byType(InventoryScreen)
      : find.byType(InventoryManageItemScreen);
  Navigator.of(t.element(screen)).pop();
  await t.pumpAndSettle();
}

class ControlledEmptyStock extends InventoryRepository {
  ControlledEmptyStock() : super(demo: true);
  Future<List<InventoryItem>>? response;
  @override
  Future<List<InventoryItem>> stock(String farm) =>
      response ?? super.stock(farm);
}

void main() {
  setUp(seedRecordPond);
  for (final category in inventoryCategories) {
    testWidgets(
      'empty ${category == 'Feed' ? 'Feed' : 'Treatment'} link can restock $category and refresh on return',
      (t) async {
        final feed = category == 'Feed', repo = InventoryRepository(demo: true);
        await pumpRecordForm(
          t,
          feed: feed,
          repo: repo,
          storeFarms: const [
            FarmChoice('other-farm', 'Other farm'),
            FarmChoice('farm', 'Pond farm'),
          ],
        );
        final link = categoryLink(feed ? 'Feed' : 'Treatment');
        expect(keyed('empty-store-notice-'), findsNothing);
        expect(find.text('Add to Store'), findsNothing);
        final picker = find.byType(AquaDropdownFormField<String>).last;
        expect(t.widget<AquaDropdownFormField<String>>(picker).items, isEmpty);
        await t.tap(picker);
        await t.pumpAndSettle();
        expect(keyed('empty-store-notice-'), findsOneWidget);
        expect(
          find.textContaining('No Product is Available in Store.'),
          findsOneWidget,
        );
        expect(find.text('Add to Store'), findsOneWidget);
        expect(
          t.getRect(keyed('empty-store-notice-')).top,
          greaterThanOrEqualTo(t.getRect(picker).bottom),
        );
        await t.ensureVisible(recordQuantity());
        await t.enterText(recordQuantity(), '9');
        await t.pumpAndSettle();
        await t.ensureVisible(link);
        await t.tap(link);
        await t.pumpAndSettle();
        expect(
          find.descendant(
            of: find.descendant(
              of: find.byType(InventoryScreen),
              matching: find.byType(AppBar),
            ),
            matching: find.text('Store'),
          ),
          findsOneWidget,
        );
        expect(find.byType(InventoryManageItemScreen), findsNothing);
        expect(
          t.widget<InventoryScreen>(find.byType(InventoryScreen)).initialFarmId,
          testRecordPond().farmId,
        );
        expect(
          t
              .state<FormFieldState<String>>(
                find.byType(AquaDropdownFormField<String>).first,
              )
              .value,
          testRecordPond().farmId,
        );
        await repo.purchase(
          feed
              ? recordFeedPurchase()
              : recordTreatmentPurchase(category: category),
          'added-product',
        );
        await backFromStore(t);
        expect(keyed('empty-store-notice-'), findsNothing);
        expect(link, findsNothing);
        expect(t.widget<TextField>(recordQuantity()).controller!.text, '9');
        expect(
          await repo.recordEntries(
            testRecordPond(),
            feed: feed,
            date: DateUtils.dateOnly(
              DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)),
            ),
          ),
          isEmpty,
        );
        final item = (await repo.stock('farm')).single;
        await chooseRecordProduct(t, item.name);
        await saveRecordForm(t, feed: feed);
        expect(
          await repo.recordEntries(
            testRecordPond(),
            feed: feed,
            date: DateUtils.dateOnly(
              DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)),
            ),
          ),
          hasLength(1),
        );
        expect(t.takeException(), isNull);
      },
    );
  }
  for (final category in inventoryCategories.where((c) => c != 'Feed')) {
    testWidgets(
      'Treatment picker shows stocked $category and hides all empty categories',
      (t) async {
        final repo = InventoryRepository(demo: true);
        await repo.purchase(
          recordTreatmentPurchase(
            category: category,
            name: 'Available treatment',
          ),
          'treatment',
        );
        await repo.purchase(recordFeedPurchase(), 'feed');
        await pumpRecordForm(t, feed: false, repo: repo);
        expect(keyed('empty-store-notice-'), findsNothing);
        final picker = find.byType(AquaDropdownFormField<String>).last;
        final options = t.widget<AquaDropdownFormField<String>>(picker).items;
        final item = (await repo.stock(
          'farm',
        )).singleWhere((item) => item.category == category);
        expect(options.map((o) => o.value), ['__category_$category', item.id]);
        await t.tap(picker);
        await t.pumpAndSettle();
        expect(find.text(category), findsOneWidget);
        for (final empty in inventoryCategories.where((c) => c != category)) {
          expect(find.text(empty), findsNothing);
        }
        expect(keyed('empty-store-choice-'), findsNothing);
        expect(find.textContaining('Store has no'), findsNothing);
        expect(find.text('Add to Store'), findsNothing);
        await t.tap(find.text(item.variantLabel).last);
        await t.pumpAndSettle();
        await t.enterText(recordQuantity(), '2');
        await saveRecordForm(t, feed: false);
        expect(
          await repo.recordEntries(testRecordPond(), feed: false),
          hasLength(1),
        );
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'Feed stock alone still shows the single empty Treatment notice',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordFeedPurchase(), 'feed');
      await pumpRecordForm(t, feed: false, repo: repo);
      expect(keyed('empty-store-notice-'), findsNothing);
      await t.tap(find.byType(AquaDropdownFormField<String>).last);
      await t.pumpAndSettle();
      expect(keyed('empty-store-notice-'), findsOneWidget);
      expect(categoryLink('Treatment'), findsOneWidget);
      expect(find.textContaining('Store has no'), findsNothing);
      expect(
        t
            .widget<AquaDropdownFormField<String>>(
              find.byType(AquaDropdownFormField<String>).last,
            )
            .items,
        isEmpty,
      );
    },
  );
  for (final feed in [true, false]) {
    testWidgets(
      'empty ${feed ? 'Feed' : 'Treatment'} taps reveal one notice without opening a menu',
      (t) async {
        await pumpRecordForm(
          t,
          feed: feed,
          repo: InventoryRepository(demo: true),
        );
        final picker = find.byType(AquaDropdownFormField<String>).last;
        expect(keyed('empty-store-notice-'), findsNothing);
        for (var attempt = 0; attempt < 2; attempt++) {
          await t.tap(picker);
          await t.pumpAndSettle();
          expect(keyed('empty-store-notice-'), findsOneWidget);
          expect(find.byType(PopupMenuItem), findsNothing);
          expect(find.byType(InventoryScreen), findsNothing);
          expect(keyed('empty-store-choice-'), findsNothing);
        }
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'loading and failed stock never show a false empty-store message',
    (t) async {
      final repo = ControlledEmptyStock();
      await pumpRecordForm(t, feed: false, repo: repo);
      expect(keyed('empty-store-notice-'), findsNothing);
      await t.tap(find.byType(AquaDropdownFormField<String>).last);
      await t.pumpAndSettle();
      expect(keyed('empty-store-notice-'), findsOneWidget);
      final scope = ProviderScope.containerOf(
        t.element(find.byType(InlinePondRecordForm)),
        listen: false,
      );
      final pending = Completer<List<InventoryItem>>();
      repo.response = pending.future;
      scope.invalidate(inventoryStockProvider('farm'));
      await t.pump();
      await t.pump();
      expect(keyed('empty-store-notice-'), findsNothing);
      pending.completeError(StateError('offline'));
      await t.pumpAndSettle();
      expect(keyed('empty-store-notice-'), findsNothing);
      expect(find.text('Retry Store products'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  for (final feed in [false, true]) {
    testWidgets(
      'empty ${feed ? 'Feed' : 'Treatment'} links fit with large text',
      (t) async {
        await pumpRecordForm(
          t,
          feed: feed,
          repo: InventoryRepository(demo: true),
          textScale: 1.5,
        );
        t.view.physicalSize = const Size(320, 740);
        await t.pumpAndSettle();
        await t.tap(find.byType(AquaDropdownFormField<String>).last);
        await t.pumpAndSettle();
        for (final category in [feed ? 'Feed' : 'Treatment']) {
          await t.ensureVisible(categoryLink(category));
          await t.pumpAndSettle();
          expect(
            t.getRect(categoryLink(category)).right,
            lessThanOrEqualTo(320),
          );
        }
        expect(t.takeException(), isNull);
      },
    );
  }
}
