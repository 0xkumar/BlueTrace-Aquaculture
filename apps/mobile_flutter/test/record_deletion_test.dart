import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'record_form_test_support.dart';

void main() {
  setUp(seedRecordPond);
  final date = DateUtils.dateOnly(DateTime.now());
  for (final feed in [true, false]) {
    testWidgets(
      '${feed ? 'Feed' : 'Treatment'} card options edit saved records and delete the selected entry',
      (tester) async {
        final repo = InventoryRepository(demo: true);
        await repo.purchase(
          feed ? recordFeedPurchase() : recordTreatmentPurchase(),
          'initial-stock',
        );
        final product = (await repo.stock('farm')).single;
        await repo.saveRecordEntries(testRecordPond(), [
          for (final (id, session, quantity) in [('one', 1, 2), ('two', 2, 3)])
            PondRecordEntry(
              id: id,
              date: date,
              name: product.name,
              quantity: quantity.toDouble(),
              session: feed ? session : null,
              inventoryProductId: product.id,
              unit: 'kg',
            ),
        ], feed: feed);
        await pumpRecordForm(tester, feed: feed, repo: repo);
        expect(recordOptions(feed: feed), findsNWidgets(2));
        expect(
          find.byKey(ValueKey('save-${feed ? 'feed' : 'treatment'}')),
          findsNothing,
        );
        expect(find.text('Edit ${feed ? 'feed' : 'treatment'}'), findsNothing);
        await openRecordOptions(tester, feed: feed);
        expect(
          find.text('Edit ${feed ? 'feed' : 'treatment'}'),
          findsOneWidget,
        );
        expect(
          find.text(feed ? 'Delete Feed 2' : 'Delete treatment'),
          findsOneWidget,
        );
        await tester.tap(find.text('Edit ${feed ? 'feed' : 'treatment'}'));
        await tester.pumpAndSettle();
        expect(recordOptions(feed: feed), findsNothing);
        expect(tester.widget<TextField>(recordQuantity().last).enabled, isTrue);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Save changes'),
              )
              .onPressed,
          isNull,
        );
        await tester.enterText(recordQuantity().last, '4');
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(recordQuantity().last).controller!.text,
          '3',
        );
        expect((await repo.stock('farm')).single.remaining, 95);
        await editRecordForm(tester, feed: feed);
        await tester.enterText(recordQuantity().last, '4');
        await saveRecordForm(tester, feed: feed);
        expect((await repo.stock('farm')).single.remaining, 94);
        await openRecordOptions(tester, feed: feed);
        await tester.tap(
          find.text(feed ? 'Delete Feed 2' : 'Delete treatment'),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Delete ${feed ? 'Feed' : 'Treatment'} 2?'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('confirm-delete-record')));
        await tester.pumpAndSettle();
        final remaining = await repo.recordEntries(
          testRecordPond(),
          feed: feed,
          date: date,
        );
        expect(remaining.single.id, 'one');
        expect(remaining.single.quantity, 2);
        expect((await repo.stock('farm')).single.remaining, 98);
        expect(tester.takeException(), isNull);
      },
    );
    test(
      '${feed ? 'Feed' : 'Treatment'} deletion restores stock once, preserves other entries and blocks stale resurrection',
      () async {
        final repo = InventoryRepository(demo: true);
        await repo.purchase(
          feed
              ? recordFeedPurchase()
              : InventoryPurchase(
                  farmId: 'farm',
                  category: 'Minerals',
                  name: 'Mineral',
                  quantity: 100,
                  unit: 'kg',
                  packageWeight: 1,
                  packageUnit: 'packets',
                  price: 1000,
                ),
          'stock',
        );
        final item = (await repo.stock('farm')).single;
        PondRecordEntry entry(
          String id,
          int session,
          double quantity, {
          String? revision,
        }) => PondRecordEntry(
          id: id,
          date: date,
          name: item.name,
          quantity: quantity,
          session: session,
          inventoryProductId: item.id,
          expectedRevision: revision,
        );
        final saved = await repo.saveRecordEntries(testRecordPond(), [
          entry('one', 1, 10),
          entry('two', 2, 12),
        ], feed: feed);
        final stale = PondRecordEntry(
          id: saved.first.id,
          date: date,
          name: item.name,
          quantity: 10,
          revision: 'stale',
        );
        await expectLater(
          repo.deleteRecordEntry(testRecordPond(), stale, feed: feed),
          throwsFormatException,
        );
        expect((await repo.stock('farm')).single.remaining, 78);
        await repo.deleteRecordEntry(testRecordPond(), saved.first, feed: feed);
        await repo.deleteRecordEntry(testRecordPond(), saved.first, feed: feed);
        expect((await repo.stock('farm')).single.remaining, 88);
        final remaining = await repo.recordEntries(
          testRecordPond(),
          feed: feed,
          date: date,
        );
        expect(remaining.single.id, 'two');
        expect(remaining.single.quantity, 12);
        await expectLater(
          repo.saveRecordEntries(testRecordPond(), [
            entry('one', 1, 10),
          ], feed: feed),
          throwsFormatException,
        );
        final usage = await repo.cropUsage(
          'pond:${testRecordPond().data['stocking_date']}',
        );
        expect(usage.single['quantity'], 12);
        await repo.deleteRecordEntry(
          testRecordPond(),
          remaining.single,
          feed: feed,
        );
        expect((await repo.stock('farm')).single.remaining, 100);
        expect(
          await repo.cropUsage(
            'pond:${testRecordPond().data['stocking_date']}',
          ),
          isEmpty,
        );
      },
    );
    testWidgets(
      '${feed ? 'Feed' : 'Treatment'} Delete requires confirmation, updates totals and returns to a fresh draft',
      (tester) async {
        final repo = InventoryRepository(demo: true);
        await repo.purchase(
          feed ? recordFeedPurchase() : recordTreatmentPurchase(),
          'initial-stock',
        );
        await pumpRecordForm(tester, feed: feed, repo: repo);
        await chooseRecordProduct(
          tester,
          feed ? 'Avanti · Feed 2' : 'Pond Care',
        );
        await tester.enterText(recordQuantity(), '2');
        await saveRecordForm(tester, feed: feed);
        expect(recordOptions(feed: feed), findsOneWidget);
        expect(find.byIcon(Icons.delete_outline), findsNothing);
        expect(
          find.text(feed ? 'Delete Feed 1' : 'Delete treatment'),
          findsNothing,
        );
        await openRecordOptions(tester, feed: feed);
        final delete = find.text(feed ? 'Delete Feed 1' : 'Delete treatment');
        await tester.tap(delete);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('confirm-delete-record')),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(
          (await repo.recordEntries(testRecordPond(), feed: feed, date: date)),
          hasLength(1),
        );
        expect((await repo.stock('farm')).single.remaining, 98);
        await openRecordOptions(tester, feed: feed);
        await tester.tap(delete);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('confirm-delete-record')));
        await tester.pumpAndSettle();
        expect(
          (await repo.recordEntries(testRecordPond(), feed: feed, date: date)),
          isEmpty,
        );
        expect((await repo.stock('farm')).single.remaining, 100);
        expect(
          tester.widget<TextField>(recordQuantity()).controller!.text,
          isEmpty,
        );
        expect(find.text('Save'), findsOneWidget);
        if (feed) {
          expect(
            (await QuickInputRepository(
              demo: true,
            ).feedDay('pond', date)).total,
            0,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
