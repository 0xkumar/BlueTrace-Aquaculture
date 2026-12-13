import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'record_form_test_support.dart';
import 'store_purchase_package_form_test.dart' show enter, field, select;
import 'store_record_tabs_test.dart';
import 'store_pl_purchase_form_test.dart' show enterPl, plField;
import 'store_repeat_purchase_form_test.dart'
    show chooseMode, chooseExisting, seedRepeatProduct;

void main() {
  if (Platform.environment['BLUETRACE_CAPTURE_REPEAT_STORE'] != '1') return;
  for (final size in [(390.0, 1.0), (320.0, 1.5)]) {
    testWidgets('capture implemented repeat purchase at ${size.$1}px', (
      t,
    ) async {
      seedRecordPond();
      final oldShadows = debugDisableShadows;
      debugDisableShadows = false;
      addTearDown(() => debugDisableShadows = oldShadows);
      await t.runAsync(() async {
        final fonts = FontLoader('Noto Sans');
        for (final weight in ['Regular', 'Bold']) {
          fonts.addFont(
            Future.value(
              ByteData.sublistView(
                await File('assets/fonts/NotoSans-$weight.ttf').readAsBytes(),
              ),
            ),
          );
        }
        await fonts.load();
        final icons = FontLoader('MaterialIcons');
        icons.addFont(
          Future.value(
            ByteData.sublistView(
              await File(
                '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
              ).readAsBytes(),
            ),
          ),
        );
        await icons.load();
      });
      Future<void> capture(GlobalKey boundary, String name) async {
        FocusManager.instance.primaryFocus?.unfocus();
        await t.pumpAndSettle();
        await t.runAsync(() async {
          final picture =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await picture.toByteData(
            format: ui.ImageByteFormat.png,
          );
          final dir = Directory(
            Platform.environment['BLUETRACE_REPEAT_STORE_CAPTURE_DIR'] ??
                '../../preview/store-repeat-purchase-implemented',
          )..createSync(recursive: true);
          await File(
            '${dir.path}/$name-${size.$1.toInt()}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          picture.dispose();
        });
        expect(t.takeException(), isNull);
      }

      Future<void> top(String category) async {
        await revealStore(
          t,
          find.byKey(ValueKey('store-date-$category')),
          delta: -180,
        );
        final scroll = t.state<ScrollableState>(
          find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .last,
        );
        scroll.position.jumpTo(0);
        await t.pumpAndSettle();
      }

      for (final category in [
        'Feed',
        'Probiotics',
        'Minerals',
        'Chemicals',
        'Supplements',
      ]) {
        await t.pumpWidget(const SizedBox());
        final repo = InventoryRepository(demo: true);
        final boundary = GlobalKey();
        await pumpStoreManage(
          t,
          repo,
          category: category,
          width: size.$1,
          scale: size.$2,
          boundary: boundary,
        );
        await top(category);
        await capture(boundary, '${category.toLowerCase()}-new');
        await chooseMode(t, category, true);
        await top(category);
        await capture(boundary, '${category.toLowerCase()}-empty');
        await chooseMode(t, category, false);
        if (category == 'Feed') {
          await repo.purchase(
            InventoryPurchase(
              farmId: 'farm',
              category: 'Feed',
              name: 'Avanti',
              brand: 'Avanti',
              feedCode: '1',
              quantity: 10,
              unit: 'bags',
              packageWeight: 25,
              packageUnit: 'bags',
              price: 1500,
              recordDate: DateTime(2026, 10, 24),
            ),
            'feed-sample',
          );
        } else {
          await seedRepeatProduct(
            repo,
            category,
            name: '$category Mix',
            request: 'sample-$category',
          );
        }
        final container = ProviderScope.containerOf(
          t.element(find.byKey(ValueKey('store-product-mode-$category-false'))),
        );
        container.invalidate(storeStockHistoryProvider('farm'));
        await chooseMode(t, category, true);
        await top(category);
        await capture(boundary, '${category.toLowerCase()}-choose');
        if (category == 'Feed') {
          await select(t, 'store-existing-feed-brand-', 'Avanthi');
          await select(t, 'Feed number-', '1');
        } else {
          await chooseExisting(t, category);
        }
        await top(category);
        await capture(boundary, '${category.toLowerCase()}-autofilled');
        await enter(t, 'quantity', '20');
        await enter(t, 'price', category == 'Feed' ? '1550' : '110');
        await revealStore(t, field('total-price'));
        await capture(boundary, '${category.toLowerCase()}-totals');
        await t.pumpWidget(const SizedBox());
        final editBoundary = GlobalKey();
        final entry = (await repo.editHistory(
          'farm',
        )).singleWhere((entry) => entry.category == category);
        await pumpStoreManage(
          t,
          repo,
          category: category,
          width: size.$1,
          scale: size.$2,
          boundary: editBoundary,
          editingEntry: entry,
        );
        await top(category);
        await capture(editBoundary, '${category.toLowerCase()}-edit');
        await revealStore(t, field('total-price'));
        await capture(editBoundary, '${category.toLowerCase()}-edit-totals');
      }
      await t.pumpWidget(const SizedBox());
      seedRecordPond();
      final usedRepo = InventoryRepository(demo: true);
      await seedRepeatProduct(usedRepo, 'Probiotics', name: 'Avanthi Bact');
      await t.runAsync(
        () async => usedRepo.treatment(
          request: 'used-for-preview',
          pond: testRecordPond(),
          date: storePlToday(),
          item: (await usedRepo.stock('farm')).single,
          quantity: 1,
        ),
      );
      final usedEntry = (await usedRepo.editHistory('farm')).single;
      expect(usedEntry.canEditProduct, isFalse);
      final usedBoundary = GlobalKey();
      await pumpStoreManage(
        t,
        usedRepo,
        category: 'Probiotics',
        width: size.$1,
        scale: size.$2,
        boundary: usedBoundary,
        editingEntry: usedEntry,
      );
      await top('Probiotics');
      await capture(usedBoundary, 'probiotics-used-edit');
      await revealStore(t, field('total-price'));
      await capture(usedBoundary, 'probiotics-used-edit-totals');

      await t.pumpWidget(const SizedBox());
      seedRecordPond();
      final liquidRepo = InventoryRepository(demo: true);
      await seedRepeatProduct(
        liquidRepo,
        'Chemicals',
        name: 'Pond Care',
        unit: 'L',
      );
      final liquidBoundary = GlobalKey();
      await pumpStoreManage(
        t,
        liquidRepo,
        category: 'Chemicals',
        width: size.$1,
        scale: size.$2,
        boundary: liquidBoundary,
      );
      await chooseMode(t, 'Chemicals', true);
      await chooseExisting(t, 'Chemicals');
      await top('Chemicals');
      await capture(liquidBoundary, 'chemicals-locked-liters');

      await t.pumpWidget(const SizedBox());
      seedRecordPond();
      final plBoundary = GlobalKey();
      await pumpStoreManage(
        t,
        InventoryRepository(demo: true),
        category: 'PL Purchase',
        width: size.$1,
        scale: size.$2,
        boundary: plBoundary,
      );
      await enterPl(t, 'purchased', '100000');
      await enterPl(t, 'bonus', '10000');
      await enterPl(t, 'each-price', '0.30');
      await enterPl(t, 'transport', '1000');
      await revealStore(t, plField('effective-price'));
      await capture(plBoundary, 'pl-calculated-totals');
      await revealStore(t, plField('date'), delta: -180);
      await capture(plBoundary, 'pl-purchase');
      await t.pumpWidget(const SizedBox());
      seedRecordPond();
      final plInventory = InventoryRepository(demo: true);
      final pl = StorePlRepository(demo: true, inventory: plInventory);
      await pl.save(
        StorePlRecord(
          farmId: 'farm',
          date: storePlToday(),
          removing: false,
          purchasedPl: 100000,
          bonusPl: 10000,
          eachPrice: '0.3',
          totalPrice: '30000',
          transportationCharges: '1000',
        ),
        'edit-preview',
      );
      final plEditBoundary = GlobalKey();
      await pumpStoreManage(
        t,
        plInventory,
        category: 'PL Purchase',
        width: size.$1,
        scale: size.$2,
        boundary: plEditBoundary,
        pl: pl,
        editingEntry: (await pl.editHistory('farm')).single,
      );
      await capture(plEditBoundary, 'pl-edit-fixed-details');
      await revealStore(t, plField('transport'));
      await capture(plEditBoundary, 'pl-edit-fixed-transport');
      await t.pumpWidget(const SizedBox());
      seedRecordPond();
      final uniqueRepo = InventoryRepository(demo: true);
      await uniqueRepo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Feed',
          name: 'Avanti',
          brand: 'Avanti',
          feedCode: '1',
          quantity: 10,
          unit: 'bags',
          packageWeight: 25,
          packageUnit: 'bags',
          price: 1500,
          recordDate: storePlToday(),
        ),
        'unique-feed',
      );
      final uniqueBoundary = GlobalKey();
      await pumpStoreManage(
        t,
        uniqueRepo,
        width: size.$1,
        scale: size.$2,
        boundary: uniqueBoundary,
      );
      await select(t, 'store-brand-', 'Avanthi');
      await select(t, 'Feed number-', '1');
      await top('Feed');
      await capture(uniqueBoundary, 'feed-new-match-locked');
      await revealStore(t, field('quantity'));
      await enter(t, 'quantity', '2');
      await enter(t, 'price', '1550');
      await revealStore(t, field('total-price'));
      await capture(uniqueBoundary, 'feed-new-match-totals');

      await t.pumpWidget(const SizedBox());
      seedRecordPond();
      final crossRepo = InventoryRepository(demo: true);
      await seedRepeatProduct(
        crossRepo,
        'Minerals',
        name: 'Aqua Boost',
        weight: 1,
      );
      final crossBoundary = GlobalKey();
      await pumpStoreManage(
        t,
        crossRepo,
        category: 'Probiotics',
        width: size.$1,
        scale: size.$2,
        boundary: crossBoundary,
      );
      await enter(t, 'name', 'aqua');
      expect(find.textContaining('Aqua Boost'), findsNothing);
      await capture(crossBoundary, 'cross-category-suggestion-hidden');
      await chooseStoreCategory(t, 'Minerals');
      await enter(t, 'name', 'aqua');
      await t.pumpAndSettle();
      await t.tap(find.textContaining('Aqua Boost ·'));
      await t.pumpAndSettle();
      await top('Minerals');
      await capture(crossBoundary, 'selected-category-match');
      debugDisableShadows = oldShadows;
    });
  }
}
