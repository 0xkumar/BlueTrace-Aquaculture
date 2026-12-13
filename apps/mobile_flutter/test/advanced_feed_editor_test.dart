import 'dart:convert';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/quick_feed_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'record_form_test_support.dart'
    show recordFeedPurchase, recordQuantity, recordOptions, saveRecordForm;

void main() {
  testWidgets(
    'legacy mixed-product sessions require Store products for corrections',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final farmDay = now.toUtc().add(const Duration(hours: 5, minutes: 30));
      final date = DateTime(farmDay.year, farmDay.month, farmDay.day);
      final day = seedDate(date);
      final pond = QuickPond({
        'id': 'mixed-pond',
        'name': 'Mixed Pond',
        'farm_id': 'farm',
        'farms': {'name': 'Test Farm'},
        'status': 'ACTIVE',
        'stocking_date': seedDate(date.subtract(const Duration(days: 5))),
        'purchased_pl': 10000,
        'bonus_pl': 0,
      });
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [jsonEncode(pond.data)],
        QuickInputRepository.feedKey: [
          jsonEncode({
            'pond_id': pond.id,
            'feed_date': day,
            'session_number': 1,
            'feed_product_id': 'feed-a',
            'feed_products': {'brand': 'Retired', 'product_name': 'Grower'},
            'quantity_kg': 2,
            'created_at': now
                .toUtc()
                .subtract(const Duration(hours: 72))
                .toIso8601String(),
          }),
          jsonEncode({
            'pond_id': pond.id,
            'feed_date': day,
            'session_number': 5,
            'feed_product_id': 'feed-b',
            'quantity_kg': 3,
            'created_at': now.toUtc().toIso8601String(),
          }),
        ],
      });

      final stock = InventoryRepository(demo: true);
      await stock.purchase(recordFeedPurchase(), 'stored-feed-two');
      await stock.purchase(recordFeedPurchase(number: 3), 'stored-feed-three');
      final products = await stock.stock(pond.farmId);
      final feedTwo = products.singleWhere(
        (item) => item.name == 'Avanti · Feed 2',
      );
      final feedThree = products.singleWhere(
        (item) => item.name == 'Avanti · Feed 3',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            inventoryRepositoryProvider.overrideWithValue(stock),
            quickInputRepositoryProvider.overrideWithValue(
              QuickInputRepository(demo: true),
            ),
            appRepositoryProvider.overrideWithValue(DemoAppRepository()),
            feedProductsProvider.overrideWith(
              (ref) async => const [
                FeedProductInfo(id: 'feed-b', label: 'Feed B'),
              ],
            ),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: Scaffold(body: QuickFeedForm(pond: pond)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(recordOptions(), findsWidgets);
      expect(find.text('Retired · Grower'), findsOneWidget);
      expect(find.text('Saved feed product'), findsOneWidget);
      expect(find.text('Feed 1'), findsOneWidget);
      expect(find.text('Feed 5'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      final historicalRows = List<String>.of(
        prefs.getStringList(QuickInputRepository.feedKey)!,
      );
      final historicalEntries = historicalRows
          .map((row) => jsonDecode(row) as Map<String, dynamic>)
          .toList();

      await saveRecordForm(tester);
      expect(find.text('Save changes'), findsOneWidget);
      await tester.ensureVisible(recordQuantity().first);
      await tester.enterText(recordQuantity().first, '2.5');
      await tester.ensureVisible(recordQuantity().last);
      await tester.enterText(recordQuantity().last, '4');
      await saveRecordForm(tester);
      expect(find.text('Save changes'), findsOneWidget);
      expect(
        find.text('Select a product from this farm’s Store.'),
        findsWidgets,
      );
      expect(prefs.getStringList(QuickInputRepository.feedKey), historicalRows);
      expect((await stock.stock(pond.farmId)).map((item) => item.remaining), [
        100,
        100,
      ]);

      final productFields = find.byType(AquaDropdownFormField<String>);
      await tester.ensureVisible(productFields.first);
      await tester.tap(productFields.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(feedTwo.variantLabel).last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(productFields.last);
      await tester.tap(productFields.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(feedThree.variantLabel).last);
      await tester.pumpAndSettle();
      await saveRecordForm(tester);

      final saved = prefs
          .getStringList(QuickInputRepository.feedKey)!
          .map((row) => jsonDecode(row) as Map<String, dynamic>)
          .toList();
      expect(saved, hasLength(2));
      final first = saved.singleWhere((row) => row['session_number'] == 1);
      final last = saved.singleWhere((row) => row['session_number'] == 5);
      expect(
        first['id'],
        historicalEntries.singleWhere(
          (row) => row['session_number'] == 1,
        )['id'],
      );
      expect(
        last['id'],
        historicalEntries.singleWhere(
          (row) => row['session_number'] == 5,
        )['id'],
      );
      expect(first['quantity_kg'], 2.5);
      expect(last['quantity_kg'], 4);
      expect(first['inventory_product_id'], feedTwo.id);
      expect(last['inventory_product_id'], feedThree.id);
      expect(first['feed_product_id'], feedTwo.feedProductId);
      expect(last['feed_product_id'], feedThree.feedProductId);
      expect(first['feed_product_id'], isNot('feed-a'));
      expect(last['feed_product_id'], isNot('feed-b'));
      final remaining = await stock.stock(pond.farmId);
      expect(
        remaining.singleWhere((item) => item.id == feedTwo.id).remaining,
        97.5,
      );
      expect(
        remaining.singleWhere((item) => item.id == feedThree.id).remaining,
        96,
      );
      expect(recordOptions(), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}
