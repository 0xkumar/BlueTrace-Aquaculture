import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'dart:convert';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/local_feed_products_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'record_form_test_support.dart';

Future<void> selectTreatmentDate(WidgetTester tester, DateTime day) async {
  final button = find.byKey(const ValueKey('treatment-date'));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.edit_outlined).first);
  await tester.pumpAndSettle();
  await tester.enterText(
    find.byType(TextField).last,
    '${day.month}/${day.day}/${day.year}',
  );
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(seedRecordPond);
  testWidgets('Treatment fields and Save have the same dimensions as Feed', (
    tester,
  ) async {
    await pumpRecordForm(tester);
    final feedQuantitySize = tester.getSize(recordQuantity());
    final feedDateSize = tester.getSize(
      find.byKey(const ValueKey('feed-date')),
    );
    expect(find.byType(RadioGroup<bool>), findsNothing);
    final feedSaveSize = tester.getSize(
      find.byKey(const ValueKey('save-feed')),
    );
    final feedStyle = tester.widget<TextField>(recordQuantity()).style;
    await tester.pumpWidget(const SizedBox());
    await pumpRecordForm(tester, feed: false);
    expect(tester.getSize(recordQuantity()), feedQuantitySize);
    expect(
      tester.getSize(find.byKey(const ValueKey('treatment-date'))),
      feedDateSize,
    );
    expect(find.byType(RadioGroup<bool>), findsNothing);
    expect(find.text('From Store'), findsNothing);
    expect(find.text('Yes'), findsNothing);
    expect(find.text('No'), findsNothing);
    expect(find.text('Quantity *'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('save-treatment'))),
      feedSaveSize,
    );
    expect(tester.widget<TextField>(recordQuantity()).style, feedStyle);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Add Another keeps saved products locked and starts an empty treatment',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordTreatmentPurchase(name: 'Probiotic'), 'first');
      await repo.purchase(
        recordTreatmentPurchase(name: 'Second treatment'),
        'second',
      );
      await pumpRecordForm(tester, feed: false, repo: repo);
      await chooseRecordProduct(tester, 'Probiotic');
      await tester.enterText(recordQuantity(), '2');
      await saveRecordForm(tester, feed: false);
      expect(find.text('+ Add Another'), findsOneWidget);
      await addRecord(tester, feed: false);
      expect(tester.widget<TextField>(recordQuantity().first).enabled, isFalse);
      expect(
        tester.widget<TextField>(recordQuantity().last).controller!.text,
        isEmpty,
      );
      await chooseRecordProduct(tester, 'Second Treatment');
      await tester.enterText(recordQuantity().last, '3');
      await saveRecordForm(tester, feed: false);
      final records = await InventoryRepository(
        demo: true,
      ).recordEntries(testRecordPond(), feed: false);
      expect(records.map((row) => row.name), ['Probiotic', 'Second Treatment']);
      expect(records.map((row) => row.quantity), [2, 3]);
      expect(
        await LocalFeedProductsRepository(accountId: 'demo').products(),
        isEmpty,
      );
      expect(
        await LocalFeedProductsRepository(
          accountId: 'demo',
          storagePrefix: 'aqualedger.treatment-products.local.v1',
        ).products(),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('date selection isolates each day without losing other records', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    final india = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    final today = DateTime(india.year, india.month, india.day);
    final yesterday = today.subtract(const Duration(days: 1));
    await repo.purchase(
      recordTreatmentPurchase(name: 'Today care', recordDate: yesterday),
      'today-stock',
    );
    await repo.purchase(
      recordTreatmentPurchase(name: 'Earlier care', recordDate: yesterday),
      'earlier-stock',
    );
    final stock = await repo.stock('farm');
    final todayProduct = stock.firstWhere((item) => item.name == 'Today Care');
    final earlierProduct = stock.firstWhere(
      (item) => item.name == 'Earlier Care',
    );
    await repo.saveRecordEntries(testRecordPond(), [
      PondRecordEntry(
        id: 'today-entry',
        date: today,
        name: 'Today care',
        quantity: 1,
        inventoryProductId: todayProduct.id,
        unit: 'kg',
      ),
      PondRecordEntry(
        id: 'yesterday-entry',
        date: yesterday,
        name: 'Earlier care',
        quantity: 2,
        inventoryProductId: earlierProduct.id,
        unit: 'kg',
      ),
    ], feed: false);
    await pumpRecordForm(tester, feed: false, repo: repo);
    expect(find.text(todayProduct.variantLabel), findsOneWidget);
    expect(find.text(earlierProduct.variantLabel), findsNothing);
    await selectTreatmentDate(tester, yesterday);
    expect(find.text(earlierProduct.variantLabel), findsOneWidget);
    expect(find.text(todayProduct.variantLabel), findsNothing);
    await saveRecordForm(tester, feed: false);
    await tester.enterText(recordQuantity(), '4');
    await saveRecordForm(tester, feed: false);
    expect(
      (await repo.recordEntries(
        testRecordPond(),
        feed: false,
        date: today,
      )).single.quantity,
      1,
    );
    expect(
      (await repo.recordEntries(
        testRecordPond(),
        feed: false,
        date: yesterday,
      )).single.quantity,
      4,
    );
    expect(
      await repo.recordEntries(testRecordPond(), feed: false),
      hasLength(2),
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('Cancel restores a treatment date correction before saving', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(
      recordTreatmentPurchase(
        name: 'Probiotic',
        recordDate: DateTime.now().subtract(const Duration(days: 30)),
      ),
      'initial-stock',
    );
    await repo.purchase(
      recordTreatmentPurchase(name: 'More care'),
      'more-stock',
    );
    await pumpRecordForm(tester, feed: false, repo: repo);
    await chooseRecordProduct(tester, 'Probiotic');
    await tester.enterText(recordQuantity(), '2');
    await saveRecordForm(tester, feed: false);
    final original = (await repo.recordEntries(
      testRecordPond(),
      feed: false,
    )).single;
    await saveRecordForm(tester, feed: false);
    await selectTreatmentDate(
      tester,
      original.date.subtract(const Duration(days: 2)),
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(
      (await repo.recordEntries(testRecordPond(), feed: false)).single.date,
      original.date,
    );
    await addRecord(tester, feed: false);
    await chooseRecordProduct(tester, 'More Care');
    await tester.enterText(recordQuantity().last, '1');
    await saveRecordForm(tester, feed: false);
    expect(
      (await repo.recordEntries(
        testRecordPond(),
        feed: false,
      )).every((row) => row.date == original.date),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Treatment Save stays visible with larger text and keyboard space',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordTreatmentPurchase(), 'initial-stock');
      await pumpRecordForm(tester, feed: false, repo: repo, textScale: 1.4);
      await chooseRecordProduct(tester, 'Pond Care');
      await tester.enterText(recordQuantity(), '1');
      for (final width in [320.0, 360.0, 390.0]) {
        tester.view.physicalSize = Size(width, 844);
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byKey(const ValueKey('save-treatment'))).bottom,
          lessThanOrEqualTo(544),
        );
        expect(tester.takeException(), isNull);
      }
      tester.view.resetViewInsets();
    },
  );
  testWidgets('Treatment opens ready to enter with matching compact fields', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(
      recordTreatmentPurchase(name: 'Mineral mix'),
      'initial-stock',
    );
    await pumpRecordForm(tester, feed: false, repo: repo);
    expect(find.text('Treatment 1'), findsOneWidget);
    expect(find.text('New entry'), findsOneWidget);
    expect(find.text('Treatment Date *'), findsOneWidget);
    expect(find.byKey(const ValueKey('add-treatment')), findsNothing);
    expect(find.text('Save'), findsOneWidget);
    await addRecord(tester, feed: false);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(AquaDropdownFormField<String>), findsOneWidget);
    expect(find.text('Product Type'), findsNothing);
    expect(find.text('Powder'), findsNothing);
    expect(find.textContaining('Product Price'), findsNothing);
    await chooseRecordProduct(tester, 'Mineral Mix');
    await saveRecordForm(tester, feed: false);
    expect(find.textContaining('Enter a quantity above 0'), findsOneWidget);
    await tester.enterText(recordQuantity(), '5');
    await saveRecordForm(tester, feed: false);
    final rows = (await SharedPreferences.getInstance()).getStringList(
      'aqualedger.demo.applications.v1',
    )!;
    final row = jsonDecode(rows.single);
    expect(row['display_name'], 'Mineral Mix');
    expect(row['quantity'], 5);
    expect(row['amount'], 50);
    expect(row['inventory_product_id'], isNotNull);
    expect(row['unit'], 'kg');
    expect(row['product_type'], isNull);
    expect(recordOptions(feed: false), findsWidgets);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Store treatments list categories in order and exclude feed', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(recordFeedPurchase(), 'feed');
    for (final category in [
      'Other',
      'Supplements',
      'Chemicals',
      'Minerals',
      'Probiotics',
    ]) {
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: category,
          name: '$category product',
          quantity: 10,
          unit: 'kg',
          packageWeight: ['Probiotics', 'Minerals'].contains(category)
              ? 1
              : null,
          packageUnit: ['Probiotics', 'Minerals'].contains(category)
              ? 'packets'
              : null,
          price: 1000,
        ),
        category,
      );
    }
    await pumpRecordForm(tester, feed: false, repo: repo);
    await addRecord(tester, feed: false);
    final picker = tester.widget<AquaDropdownFormField<String>>(
      find.byType(AquaDropdownFormField<String>),
    );
    // Inspect the built dropdown: disabled headings retain category order.
    final dropdown = find.descendant(
      of: find.byType(AquaDropdownFormField<String>),
      matching: find.byType(AquaDropdownButton<String>),
    );
    final items = tester.widget<AquaDropdownButton<String>>(dropdown).items;
    expect(
      items
          .where((item) => !item.enabled)
          .map((item) => (item.child as Text).data),
      ['Probiotics', 'Minerals', 'Chemicals', 'Supplements', 'Other'],
    );
    expect(
      items.any((item) => (item.child as Text).data!.contains('Avanti')),
      isFalse,
    );
    expect(picker.onChanged, isNotNull);
    await chooseRecordProduct(tester, 'Probiotics Product');
    await tester.enterText(recordQuantity(), '2');
    await saveRecordForm(tester, feed: false);
    expect(
      (await repo.stock(
        'farm',
      )).firstWhere((item) => item.category == 'Probiotics').remaining,
      8,
    );
    await saveRecordForm(tester, feed: false);
    await tester.enterText(recordQuantity(), '3');
    await saveRecordForm(tester, feed: false);
    expect(
      (await repo.stock(
        'farm',
      )).firstWhere((item) => item.category == 'Probiotics').remaining,
      7,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'saved treatment can be backdated and new Store product fields stay blank',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(
        recordTreatmentPurchase(
          name: 'Probiotic',
          recordDate: DateTime.now().subtract(const Duration(days: 30)),
        ),
        'initial-stock',
      );
      await pumpRecordForm(tester, feed: false, repo: repo);
      await addRecord(tester, feed: false);
      await chooseRecordProduct(tester, 'Probiotic');
      await tester.enterText(recordQuantity(), '1');
      await saveRecordForm(tester, feed: false);
      await saveRecordForm(tester, feed: false);
      await tester.tap(find.byKey(const ValueKey('treatment-date')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await tester.pumpAndSettle();
      final chosen = DateTime.now().subtract(const Duration(days: 10));
      await tester.enterText(
        find.byType(TextField).last,
        '${chosen.month}/${chosen.day}/${chosen.year}',
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await saveRecordForm(tester, feed: false);
      final saved = await InventoryRepository(
        demo: true,
      ).recordEntries(testRecordPond(), feed: false);
      expect(saved.single.date.day, chosen.day);
      await addRecord(tester, feed: false);
      expect(find.text('+ Add Another'), findsNothing);
      expect(
        tester
            .widget<AquaDropdownFormField<String>>(
              find.byType(AquaDropdownFormField<String>).last,
            )
            .initialValue,
        isNull,
      );
      expect(
        tester.widget<TextField>(recordQuantity().last).controller!.text,
        isEmpty,
      );
      expect(find.byType(AquaDropdownFormField<String>), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'historical outside treatment stays readable and edits require Store selection',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordTreatmentPurchase(), 'initial-stock');
      final day = DateUtils.dateOnly(
        DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)),
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('aqualedger.demo.applications.v1', [
        jsonEncode({
          'id': 'legacy-treatment',
          'pond_id': 'pond',
          'treatment_date': day.toIso8601String().substring(0, 10),
          'application_date': day.toIso8601String(),
          'display_name': 'Earlier local care',
          'quantity': 2,
          'unit': 'kg',
          'amount': null,
        }),
      ]);
      await pumpRecordForm(tester, feed: false, repo: repo);
      expect(find.text('Earlier local care'), findsOneWidget);
      expect(tester.widget<TextField>(recordQuantity()).enabled, isFalse);
      expect(find.byType(RadioGroup<bool>), findsNothing);
      await saveRecordForm(tester, feed: false);
      await tester.enterText(recordQuantity(), '3');
      await saveRecordForm(tester, feed: false);
      expect(
        find.text('Select a product from this farm’s Store.'),
        findsOneWidget,
      );
      expect((await repo.stock('farm')).single.remaining, 100);
      await chooseRecordProduct(tester, 'Pond Care');
      await saveRecordForm(tester, feed: false);
      final saved = (await repo.recordEntries(
        testRecordPond(),
        feed: false,
      )).single;
      expect(saved.fromStore, isTrue);
      expect(saved.quantity, 3);
      expect((await repo.stock('farm')).single.remaining, 97);
      expect(tester.takeException(), isNull);
    },
  );
}
