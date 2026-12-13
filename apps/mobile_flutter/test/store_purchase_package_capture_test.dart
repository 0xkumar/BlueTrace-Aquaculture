import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'record_form_test_support.dart';
import 'store_record_tabs_test.dart';
import 'store_purchase_package_form_test.dart' show enter, select;

void main() {
  if (Platform.environment['BLUETRACE_CAPTURE_STORE_PACKAGES'] != '1') return;
  testWidgets('capture native Store forms at existing control sizes', (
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
    Future<void> capture(GlobalKey boundary, String filename) async {
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      await t.runAsync(() async {
        final picture =
            await (boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
        final directory = Directory(
          Platform.environment['BLUETRACE_STORE_PACKAGE_CAPTURE_DIR'] ??
              '../../preview/store-package-counts-implemented',
        )..createSync(recursive: true);
        await File(
          '${directory.path}/$filename.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        picture.dispose();
      });
    }

    for (final size in [(390.0, 1.0), (320.0, 1.5)]) {
      for (final category in [
        'Feed',
        'Probiotics',
        'Minerals',
        'Chemicals',
        'Supplements',
      ]) {
        await t.pumpWidget(const SizedBox());
        final boundary = GlobalKey();
        await pumpStoreManage(
          t,
          InventoryRepository(demo: true),
          category: category,
          width: size.$1,
          scale: size.$2,
          boundary: boundary,
        );
        if (category == 'Feed') {
          await capture(boundary, 'feed-select-first-${size.$1.toInt()}');
          await select(t, 'store-brand-', 'Avanthi');
          await select(t, 'Feed number-', '2');
          final bag = find.byWidgetPredicate(
            (w) => w is AquaDropdownFormField<double>,
          );
          await revealStore(t, bag);
          await t.tap(bag);
          await t.pumpAndSettle();
          await t.tap(find.text('25').last);
          await t.pumpAndSettle();
          await enter(t, 'quantity', '40');
          await enter(t, 'price', '1550');
        } else {
          await enter(t, 'name', 'Pond care');
          await select(t, 'Product Package Type-', 'Bottle');
          await select(t, 'Enter in-', 'Kgs');
          await enter(t, 'weight', '0.5');
          await enter(t, 'quantity', '20');
          await enter(t, 'price', '100');
        }
        final date = find.byKey(ValueKey('store-date-$category'));
        await revealStore(t, date, delta: -180);
        final scroll = t.state<ScrollableState>(
          find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .last,
        );
        scroll.position.jumpTo(0);
        await t.pumpAndSettle();
        await capture(boundary, '${category.toLowerCase()}-${size.$1.toInt()}');
        await revealStore(
          t,
          find.byKey(const ValueKey('inventory-total-price')),
        );
        await capture(
          boundary,
          '${category.toLowerCase()}-totals-${size.$1.toInt()}',
        );
        if (category == 'Feed' && size.$1 == 390) {
          await select(t, 'Feed number-', 'Enter Manually');
          await t.enterText(
            find.byKey(const ValueKey('store-manual-feed-number')),
            '9-Special',
          );
          await t.pumpAndSettle();
          await capture(boundary, 'feed-manual-number');
        }
        expect(t.takeException(), isNull);
      }
    }
    debugDisableShadows = oldShadows;
  });
}
