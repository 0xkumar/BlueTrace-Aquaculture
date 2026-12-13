import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'record_form_test_support.dart';

void main() {
  setUp(seedRecordPond);

  testWidgets('future consumption offers only the latest moved category', (
    t,
  ) async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(recordTreatmentPurchase(), 'purchase');
    for (final category in ['Minerals', 'Chemicals', 'Probiotics']) {
      final purchase = (await repo.editHistory('farm')).single;
      await repo.editPurchase(
        farmId: 'farm',
        receiptId: purchase.id,
        quantity: purchase.quantity,
        unit: purchase.unit,
        category: category,
        recordDate: purchase.recordDate!,
        expectedRevision: purchase.revision,
        request: 'move-$category',
      );
      await pumpRecordForm(t, feed: false, repo: repo);
      final dropdown = t.widget<AquaDropdownFormField<String>>(
        find.byType(AquaDropdownFormField<String>).last,
      );
      final stock = await repo.stock('farm');
      final current = stock.singleWhere((item) => item.remaining > 0);
      expect(current.category, category);
      expect(current.remaining, 100);
      expect(dropdown.items.where((item) => item.enabled).map((e) => e.value), [
        current.id,
      ]);
      expect(
        dropdown.items.where((item) => !item.enabled).map((e) => e.value),
        ['__category_$category'],
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
    }
  });

  testWidgets(
    'moving used stock keeps past consumption and hides its old picker entry',
    (t) async {
      final repo = InventoryRepository(demo: true);
      final yesterday = storePlToday().subtract(const Duration(days: 1));
      await repo.purchase(
        recordTreatmentPurchase(recordDate: yesterday),
        'purchase',
      );
      final original = (await repo.stock('farm')).single;
      await t.runAsync(
        () => repo.treatment(
          request: 'past-use',
          pond: testRecordPond(),
          date: yesterday,
          item: original,
          quantity: 2,
        ),
      );
      final purchase = (await repo.editHistory('farm')).single;
      await repo.editPurchase(
        farmId: 'farm',
        receiptId: purchase.id,
        quantity: purchase.quantity,
        unit: purchase.unit,
        category: 'Minerals',
        recordDate: purchase.recordDate!,
        expectedRevision: purchase.revision,
        request: 'move-used',
      );
      await pumpRecordForm(t, feed: false, repo: repo);
      final dropdown = t.widget<AquaDropdownFormField<String>>(
        find.byType(AquaDropdownFormField<String>).last,
      );
      expect(dropdown.items.any((item) => item.value == original.id), isFalse);
      expect(
        dropdown.items.any((item) => item.value == '__category_Probiotics'),
        isFalse,
      );
      await chooseRecordProduct(t, 'Pond Care');
      await t.enterText(recordQuantity(), '3');
      await saveRecordForm(t, feed: false);
      final past = await repo.recordEntries(
        testRecordPond(),
        feed: false,
        date: yesterday,
      );
      expect(past.single.inventoryProductId, original.id);
      expect(past.single.quantity, 2);
      final current = (await repo.stock(
        'farm',
      )).singleWhere((item) => item.remaining > 0);
      expect(current.category, 'Minerals');
      expect(current.remaining, 95);
      expect(
        (await repo.recordEntries(
          testRecordPond(),
          feed: false,
          date: storePlToday(),
        )).single.inventoryProductId,
        current.id,
      );
      expect(t.takeException(), isNull);
    },
  );
}
