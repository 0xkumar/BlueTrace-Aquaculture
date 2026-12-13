import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'record_form_test_support.dart';
import 'store_record_tabs_test.dart';

void main() {
  if (Platform.environment['BLUETRACE_CAPTURE_STORE_TABS'] != '1') return;
  testWidgets('capture actual Store category forms', (t) async {
    seedRecordPond();
    await t.runAsync(() async {
      final fonts = FontLoader('Noto Sans');
      for (final weight in ['Regular', 'Bold']) {
        fonts.addFont(
          Future.value(
            ByteData.sublistView(
              await File(
                '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
              ).readAsBytes(),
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
    final repo = InventoryRepository(demo: true);
    await repo.purchase(
      InventoryPurchase(
        farmId: 'farm',
        category: 'Feed',
        name: 'CP',
        brand: 'CP',
        feedCode: '7703-S',
        recordDate: DateTime.now(),
        quantity: 2,
        unit: 'bags',
        packageWeight: 25,
        packageUnit: 'bags',
        price: 1000,
      ),
      'preview',
    );
    await seedNamedStoreProduct(repo, 'Probiotics', 'Soil Probiotic');
    await seedNamedStoreProduct(repo, 'Minerals', 'Probiotic Mineral');
    final key = GlobalKey();
    await pumpStoreManage(
      t,
      repo,
      boundary: key,
      category: null,
      width:
          double.tryParse(
            Platform.environment['BLUETRACE_STORE_CAPTURE_WIDTH'] ?? '',
          ) ??
          390,
      scale:
          double.tryParse(
            Platform.environment['BLUETRACE_STORE_CAPTURE_TEXT_SCALE'] ?? '',
          ) ??
          1,
    );
    Future<void> capture(String name) async {
      await t.runAsync(() async {
        final pic =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final bytes = await pic.toByteData(format: ui.ImageByteFormat.png);
        final dir = Directory(
          Platform.environment['BLUETRACE_STORE_CAPTURE_DIRECTORY'] ??
              '../../preview/store-tabs-implemented',
        )..createSync(recursive: true);
        await File(
          '${dir.path}/$name.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        pic.dispose();
      });
    }

    expect(
      t.state<FormFieldState<String>>(storeDrop('store-category-')).value,
      isNull,
    );
    expect(storeDrop('store-brand-'), findsNothing);
    await capture('initial-no-category');
    await chooseStoreCategory(t, 'Feed');
    await capture('feed-add');
    await chooseStore(t, 'store-brand-', 'CP');
    final codes = storeDrop('Feed number-');
    await revealStore(t, codes);
    await t.tap(codes);
    await t.pumpAndSettle();
    await capture('cp-feed-numbers');
    await t.tap(find.text('7703-S').last);
    await t.pumpAndSettle();
    await revealStore(
      t,
      find.byKey(const ValueKey('store-date-Feed')),
      delta: -180,
    );
    await capture('cp-selected');
    await chooseStore(t, 'store-brand-', 'Enter Manually');
    await t.enterText(
      find.byKey(const ValueKey('store-manual-brand')),
      'Coastal Feeds',
    );
    await t.pumpAndSettle();
    await capture('manual-brand');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await chooseStoreCategory(t, 'Probiotics');
    await capture('probiotics');
    await chooseStoreCategory(t, 'Feed');
    expect(
      t.state<FormFieldState<String>>(storeDrop('store-category-')).value,
      'Feed',
    );
    await capture('feed-after-return');
    await chooseStoreCategory(t, 'Probiotics');
    expect(
      t.state<FormFieldState<String>>(storeDrop('store-category-')).value,
      'Probiotics',
    );
    await capture('probiotics-after-return');
    await typeStoreField(
      t,
      find.byKey(const ValueKey('inventory-name')),
      'pro',
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Soil Probiotic'), findsOneWidget);
    expect(find.textContaining('Probiotic Mineral'), findsNothing);
    await capture('probiotic-suggestions');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await chooseStore(t, 'Enter in-', 'Liters');
    await capture('probiotic-liters');
    await chooseStoreCategory(t, 'PL Purchase');
    await capture('pl-purchase');
    await chooseStoreCategory(t, 'Other');
    await capture('other');
    expect(t.takeException(), isNull);
  });
}
