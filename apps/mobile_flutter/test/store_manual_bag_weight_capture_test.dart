import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'record_form_test_support.dart';
import 'store_manual_bag_weight_test.dart' show manualBag;
import 'store_purchase_package_form_test.dart' show enter, field, select;
import 'store_record_tabs_test.dart';

void main() {
  if (Platform.environment['BLUETRACE_CAPTURE_MANUAL_BAG'] != '1') return;
  for (final width in [390.0, 320.0]) {
    testWidgets('manual Feed bag weight fits $width px', (t) async {
      seedRecordPond();
      final shadows = debugDisableShadows;
      await t.runAsync(() async {
        final fonts = FontLoader('Noto Sans');
        for (final name in ['Regular', 'Bold']) {
          fonts.addFont(
            Future.value(
              ByteData.sublistView(
                await File('assets/fonts/NotoSans-$name.ttf').readAsBytes(),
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
      debugDisableShadows = false;
      final boundary = GlobalKey();
      await pumpStoreManage(
        t,
        InventoryRepository(demo: true),
        width: width,
        scale: width == 320 ? 1.5 : 1,
        boundary: boundary,
      );
      Future<void> capture(String filename) async {
        await t.runAsync(() async {
          final picture =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await picture.toByteData(
            format: ui.ImageByteFormat.png,
          );
          final dir = Directory(
            '../../preview/store-manual-feed-weight-implemented',
          )..createSync(recursive: true);
          await File(
            '${dir.path}/$filename-${width.toInt()}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          picture.dispose();
        });
        expect(t.takeException(), isNull);
      }

      await select(t, 'store-brand-', 'Avanthi');
      await select(t, 'Feed number-', '1');
      final dropdown = find.byType(AquaDropdownFormField<double>);
      await revealStore(t, dropdown);
      await t.tap(dropdown);
      await t.pumpAndSettle();
      await capture('bag-weight-dropdown');
      await t.tap(find.text('Enter Manually').last);
      await t.pumpAndSettle();
      await t.enterText(manualBag(), '12.5');
      await enter(t, 'quantity', '20');
      await enter(t, 'price', '1000');
      FocusManager.instance.primaryFocus?.unfocus();
      await revealStore(t, manualBag(), delta: -180);
      await t.pumpAndSettle();
      await capture('manual-bag-weight');
      await revealStore(t, field('total-price'));
      expect(storeInputText(t, field('total-price')), '20000.00');
      await capture('manual-bag-weight-totals');
      debugDisableShadows = shadows;
    });
  }
}
