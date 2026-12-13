import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:flutter_test/flutter_test.dart';

import 'record_form_test_support.dart';
import 'store_purchase_package_form_test.dart' show enter;
import 'store_record_tabs_test.dart';
import 'store_repeat_purchase_form_test.dart' show seedRepeatProduct;
import 'store_unified_purchase_form_test.dart' show saveEdit;

void main() {
  setUp(seedRecordPond);
  testWidgets(
    'consumption after opening an edit still blocks a smaller purchase',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await seedRepeatProduct(repo, 'Probiotics', package: 'packets');
      final entry = (await repo.editHistory('farm')).single;
      await pumpStoreManage(
        t,
        repo,
        category: 'Probiotics',
        editingEntry: entry,
      );
      await t.runAsync(
        () async => repo.treatment(
          request: 'used-after-opening',
          pond: testRecordPond(),
          date: storePlToday(),
          item: (await repo.stock('farm')).single,
          quantity: 1.5,
        ),
      );
      await enter(t, 'quantity', '2.5');
      await saveEdit(t);
      expect((await repo.editHistory('farm')).single.revision, 0);
      expect((await repo.stockHistory('farm')).single.quantity, 10);
      expect((await repo.stock('farm')).single.remaining, 8.5);
      await enter(t, 'quantity', '3');
      await saveEdit(t);
      expect((await repo.stockHistory('farm')).single.quantity, 1.5);
      expect((await repo.stock('farm')).single.remaining, 0);
      expect(t.takeException(), isNull);
    },
  );
  for (final unit in ['kg', 'L']) {
    for (final size in [(390.0, 1.0), (320.0, 1.5)]) {
      testWidgets(
        'used $unit packets reject a lower count before rounding at ${size.$1}px',
        (t) async {
          final repo = InventoryRepository(demo: true);
          await seedRepeatProduct(
            repo,
            'Probiotics',
            unit: unit,
            package: 'packets',
          );
          await t.runAsync(
            () async => repo.treatment(
              request: 'used-packets',
              pond: testRecordPond(),
              date: storePlToday(),
              item: (await repo.stock('farm')).single,
              quantity: 1.25,
            ),
          );
          final entry = (await repo.editHistory('farm')).single;
          await pumpStoreManage(
            t,
            repo,
            category: 'Probiotics',
            editingEntry: entry,
            width: size.$1,
            scale: size.$2,
          );
          await enter(t, 'quantity', '2.499');
          await saveEdit(t);
          expect((await repo.editHistory('farm')).single.revision, 0);
          expect((await repo.stockHistory('farm')).single.quantity, 10);
          expect(find.textContaining('At least 1.25'), findsWidgets);
          await enter(t, 'quantity', '2.5');
          await saveEdit(t);
          final saved = (await repo.stockHistory('farm')).single;
          expect(saved.quantity, 1.25);
          expect(saved.packageWeight, .5);
          expect(saved.packageUnit, 'packets');
          expect(saved.unit, unit);
          expect((await repo.stock('farm')).single.remaining, 0);
          expect(t.takeException(), isNull);
        },
      );
    }
  }
}
