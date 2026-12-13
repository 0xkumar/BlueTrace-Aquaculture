import 'dart:async';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/features/farmer/quick_record_forms.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'record_form_test_support.dart';
import 'treatment_form_test.dart' show selectTreatmentDate;

class _ControlledHistoryRepository extends InventoryRepository {
  _ControlledHistoryRepository() : super(demo: true);

  Completer<List<StoreStockAddition>>? pendingHistory;
  bool failHistory = false;
  DateTime? legacyAddedAt;

  @override
  Future<List<StoreStockAddition>> stockHistory(String farm) async {
    if (pendingHistory != null) return pendingHistory!.future;
    if (failHistory) throw StateError('History is temporarily unavailable');
    final history = await super.stockHistory(farm);
    if (legacyAddedAt == null) return history;
    return [
      for (final row in history)
        StoreStockAddition({
          ...row.data,
          'record_date': null,
          'purchase_date': null,
          'received_at': legacyAddedAt!.toUtc().toIso8601String(),
        }),
    ];
  }
}

DateTime get _today {
  final india = DateTime.now().toUtc().add(
    const Duration(hours: 5, minutes: 30),
  );
  return DateTime(india.year, india.month, india.day);
}

String _dateNotice(DateTime added, DateTime consumed) =>
    'Pond Care was added to Store on ${DateFormat('d MMM yyyy').format(added)}, '
    "but You're trying to consume on ${DateFormat('d MMM yyyy').format(consumed)}.";

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(QuickRecordForm)));

Future<void> _chooseDate(WidgetTester tester, DateTime date) async {
  await selectTreatmentDate(tester, date);
  if (find.text('Change date').evaluate().isNotEmpty) {
    await tester.tap(find.text('Change date'));
    await tester.pumpAndSettle();
  }
}

void main() {
  setUp(seedRecordPond);

  for (final category in ['Probiotics', 'Minerals', 'Supplements']) {
    testWidgets(
      '$category shows purchase and consumption dates immediately and blocks an earlier use',
      (tester) async {
        final repo = InventoryRepository(demo: true);
        final purchase = _today.subtract(const Duration(days: 2));
        final consumption = purchase.subtract(const Duration(days: 1));
        await repo.purchase(
          recordTreatmentPurchase(category: category, recordDate: purchase),
          'receipt',
        );
        await pumpRecordForm(tester, feed: false, repo: repo);
        await _chooseDate(tester, consumption);
        await chooseRecordProduct(tester, 'Pond Care');

        // A chosen product explains the date problem before quantity entry or Save.
        expect(find.text(_dateNotice(purchase, consumption)), findsOneWidget);
        expect(find.text('0 kg available in Store'), findsOneWidget);
        expect(find.text('100 kg available in Store'), findsNothing);
        await tester.enterText(recordQuantity(), '1');
        await saveRecordForm(tester, feed: false);

        expect(find.text(_dateNotice(purchase, consumption)), findsWidgets);
        expect((await repo.stock('farm')).single.remaining, 100);
        expect(
          await repo.recordEntries(testRecordPond(), feed: false),
          isEmpty,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'same-day and later dates clear the notice and allow consumption',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      final purchase = _today.subtract(const Duration(days: 2));
      final before = purchase.subtract(const Duration(days: 1));
      await repo.purchase(
        recordTreatmentPurchase(recordDate: purchase),
        'receipt',
      );
      await pumpRecordForm(tester, feed: false, repo: repo);
      await _chooseDate(tester, before);
      await chooseRecordProduct(tester, 'Pond Care');
      expect(find.text(_dateNotice(purchase, before)), findsOneWidget);

      await _chooseDate(tester, purchase);
      await chooseRecordProduct(tester, 'Pond Care');
      expect(find.textContaining('was added to Store on'), findsNothing);
      expect(find.text('100 kg available in Store'), findsOneWidget);
      await tester.enterText(recordQuantity(), '2');
      await saveRecordForm(tester, feed: false);
      expect((await repo.stock('farm')).single.remaining, 98);

      await _chooseDate(tester, purchase.add(const Duration(days: 1)));
      await chooseRecordProduct(tester, 'Pond Care');
      expect(find.textContaining('was added to Store on'), findsNothing);
      expect(find.text('98 kg available in Store'), findsOneWidget);
      await tester.enterText(recordQuantity(), '3');
      await saveRecordForm(tester, feed: false);
      expect((await repo.stock('farm')).single.remaining, 95);
      expect(
        await repo.recordEntries(testRecordPond(), feed: false),
        hasLength(2),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'backdating an edited treatment shows zero before adding saved stock back',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      final purchase = _today.subtract(const Duration(days: 2));
      final before = purchase.subtract(const Duration(days: 1));
      await repo.purchase(
        recordTreatmentPurchase(recordDate: purchase),
        'receipt',
      );
      final product = (await repo.stock('farm')).single;
      await repo.saveRecordEntries(testRecordPond(), [
        PondRecordEntry(
          id: 'saved-treatment',
          date: purchase,
          name: product.name,
          quantity: 2,
          inventoryProductId: product.id,
          unit: product.unit,
        ),
      ], feed: false);
      await pumpRecordForm(tester, feed: false, repo: repo);
      await _chooseDate(tester, purchase);
      await editRecordForm(tester, feed: false);
      expect(find.text('100 kg available in Store'), findsOneWidget);
      await _chooseDate(tester, before);

      expect(find.text(_dateNotice(purchase, before)), findsOneWidget);
      expect(find.text('0 kg available in Store'), findsOneWidget);
      expect(find.text('100 kg available in Store'), findsNothing);
      await saveRecordForm(tester, feed: false);
      expect((await repo.stock('farm')).single.remaining, 98);
      final unchanged = (await repo.recordEntries(
        testRecordPond(),
        feed: false,
      )).single;
      expect(unchanged.date, purchase);
      expect(unchanged.quantity, 2);

      await _chooseDate(tester, purchase);
      expect(find.textContaining('was added to Store on'), findsNothing);
      expect(find.text('100 kg available in Store'), findsOneWidget);
      await tester.enterText(recordQuantity(), '3');
      await saveRecordForm(tester, feed: false);
      expect((await repo.stock('farm')).single.remaining, 97);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'repeated purchases use the earliest Store date even when entered last',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      final firstPurchase = _today.subtract(const Duration(days: 4));
      final before = firstPurchase.subtract(const Duration(days: 1));
      await repo.purchase(
        recordTreatmentPurchase(recordDate: _today),
        'newer-first',
      );
      await repo.purchase(
        recordTreatmentPurchase(recordDate: firstPurchase),
        'older-last',
      );
      await pumpRecordForm(tester, feed: false, repo: repo);
      await _chooseDate(tester, before);
      await chooseRecordProduct(tester, 'Pond Care');
      expect(find.text(_dateNotice(firstPurchase, before)), findsOneWidget);
      expect(find.text('0 kg available in Store'), findsOneWidget);

      await _chooseDate(tester, firstPurchase);
      await chooseRecordProduct(tester, 'Pond Care');
      expect(find.textContaining('was added to Store on'), findsNothing);
      expect(find.text('0 kg available in Store'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('legacy receipt timestamp uses its India Store addition day', (
    tester,
  ) async {
    final repo = _ControlledHistoryRepository();
    final purchase = _today.subtract(const Duration(days: 2));
    final before = purchase.subtract(const Duration(days: 1));
    // 20:00 UTC is 01:30 on the following India farm day.
    repo.legacyAddedAt = DateTime.utc(
      before.year,
      before.month,
      before.day,
      20,
    );
    await repo.purchase(
      recordTreatmentPurchase(recordDate: purchase),
      'legacy-receipt',
    );
    await pumpRecordForm(tester, feed: false, repo: repo);
    await _chooseDate(tester, before);
    await chooseRecordProduct(tester, 'Pond Care');
    expect(find.text(_dateNotice(purchase, before)), findsOneWidget);
    expect(find.text('0 kg available in Store'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a stock refresh keeps the date warning and zero quantity', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    final purchase = _today.subtract(const Duration(days: 2));
    final before = purchase.subtract(const Duration(days: 1));
    await repo.purchase(
      recordTreatmentPurchase(recordDate: purchase),
      'receipt',
    );
    await pumpRecordForm(tester, feed: false, repo: repo);
    await _chooseDate(tester, before);
    await chooseRecordProduct(tester, 'Pond Care');
    await tester.enterText(recordQuantity(), '1');
    await saveRecordForm(tester, feed: false);
    _container(tester).invalidate(inventoryStockProvider('farm'));
    await tester.pumpAndSettle();
    expect(find.text(_dateNotice(purchase, before)), findsWidgets);
    expect(find.text('0 kg available in Store'), findsOneWidget);
    expect(find.text('100 kg available in Store'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'history refresh hides a positive balance until the dates are verified',
    (tester) async {
      final repo = _ControlledHistoryRepository();
      final purchase = _today.subtract(const Duration(days: 2));
      await repo.purchase(
        recordTreatmentPurchase(recordDate: purchase),
        'receipt',
      );
      await pumpRecordForm(tester, feed: false, repo: repo);
      await _chooseDate(tester, purchase);
      await chooseRecordProduct(tester, 'Pond Care');
      expect(find.text('100 kg available in Store'), findsOneWidget);
      await tester.enterText(recordQuantity(), '1');

      final history = await repo.stockHistory('farm');
      final gate = Completer<List<StoreStockAddition>>();
      repo.pendingHistory = gate;
      _container(tester).invalidate(storeStockHistoryProvider('farm'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('100 kg available in Store'), findsNothing);
      expect(find.text('Checking Store availability…'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('save-treatment')));
      await tester.pump(const Duration(milliseconds: 100));
      expect((await repo.stock('farm')).single.remaining, 100);
      expect(await repo.recordEntries(testRecordPond(), feed: false), isEmpty);
      expect(tester.takeException(), isNull);

      gate.complete(history);
      repo.pendingHistory = null;
      await tester.pumpAndSettle();
      expect(find.text('100 kg available in Store'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed purchase history cannot expose an unverified positive balance',
    (tester) async {
      final repo = _ControlledHistoryRepository()..failHistory = true;
      final purchase = _today.subtract(const Duration(days: 2));
      await repo.purchase(
        recordTreatmentPurchase(recordDate: purchase),
        'receipt',
      );
      await pumpRecordForm(tester, feed: false, repo: repo);
      await _chooseDate(tester, purchase);
      await chooseRecordProduct(tester, 'Pond Care');
      expect(find.text('100 kg available in Store'), findsNothing);
      await tester.enterText(recordQuantity(), '1');
      await saveRecordForm(tester, feed: false);
      expect((await repo.stock('farm')).single.remaining, 100);
      expect(await repo.recordEntries(testRecordPond(), feed: false), isEmpty);

      repo.failHistory = false;
      final retry = find.text('Retry Store purchase dates');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.text('100 kg available in Store'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the purchase-date explanation wraps at 320px with larger text', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    final purchase = _today.subtract(const Duration(days: 2));
    final before = purchase.subtract(const Duration(days: 1));
    await repo.purchase(
      recordTreatmentPurchase(recordDate: purchase),
      'receipt',
    );
    await pumpRecordForm(tester, feed: false, repo: repo, textScale: 1.4);
    tester.view.physicalSize = const Size(320, 844);
    await tester.pumpAndSettle();
    await _chooseDate(tester, before);
    await chooseRecordProduct(tester, 'Pond Care');
    final notice = find.text(_dateNotice(purchase, before));
    expect(notice, findsOneWidget);
    await tester.ensureVisible(notice);
    await tester.pumpAndSettle();
    expect(tester.getRect(notice).right, lessThanOrEqualTo(320));
    expect(find.text('0 kg available in Store'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
