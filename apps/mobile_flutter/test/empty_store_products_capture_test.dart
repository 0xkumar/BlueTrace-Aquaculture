import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/inline_pond_record_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'record_form_test_support.dart';

void main() {
  if (Platform.environment['BLUETRACE_CAPTURE_SORT_EMPTY'] != '1') return;
  testWidgets('capture native Treatment empty and stocked states', (t) async {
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
      await (FontLoader('MaterialIcons')..addFont(
            Future.value(
              ByteData.sublistView(
                await File(
                  '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
                ).readAsBytes(),
              ),
            ),
          ))
          .load();
    });
    for (final size in [(390.0, 1.0), (320.0, 1.5)]) {
      for (final feed in [true, false]) {
        seedRecordPond();
        t.view.physicalSize = Size(size.$1, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final key = GlobalKey(), repo = InventoryRepository(demo: true);
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              appRepositoryProvider.overrideWithValue(DemoAppRepository()),
              inventoryRepositoryProvider.overrideWithValue(repo),
              quickInputRepositoryProvider.overrideWithValue(
                QuickInputRepository(demo: true),
              ),
            ],
            child: RepaintBoundary(
              key: key,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AquaTheme.light,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(size.$2)),
                  child: child!,
                ),
                home: Scaffold(
                  appBar: AppBar(title: Text(feed ? 'Feed' : 'Treatment')),
                  body: InlinePondRecordForm(
                    pond: testRecordPond(),
                    feed: feed,
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        Future<void> capture(String name) async {
          await t.runAsync(() async {
            final image =
                await (key.currentContext!.findRenderObject()
                        as RenderRepaintBoundary)
                    .toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final directory = Directory(
              Platform.environment['BLUETRACE_EMPTY_STORE_CAPTURE_DIR'] ??
                  '../../preview/store-choice-empty-tap-implemented',
            )..createSync(recursive: true);
            await File(
              '${directory.path}/$name.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        await capture(
          'empty-${feed ? 'feed' : 'treatment'}-initial-${size.$1.toInt()}',
        );
        await t.tap(find.byType(AquaDropdownFormField<String>).last);
        await t.pumpAndSettle();
        await capture(
          'empty-${feed ? 'feed' : 'treatment'}-after-tap-${size.$1.toInt()}',
        );
        if (!feed) {
          expect(
            t
                .widget<AquaDropdownFormField<String>>(
                  find.byType(AquaDropdownFormField<String>).last,
                )
                .items,
            isEmpty,
          );
          await repo.purchase(
            recordTreatmentPurchase(category: 'Probiotics', name: 'Pond care'),
            'probiotic',
          );
          await repo.purchase(
            recordTreatmentPurchase(category: 'Chemicals', name: 'Water care'),
            'chemical',
          );
          ProviderScope.containerOf(
            t.element(find.byType(InlinePondRecordForm)),
            listen: false,
          ).invalidate(inventoryStockProvider('farm'));
          await t.pumpAndSettle();
          await capture('stocked-treatment-${size.$1.toInt()}');
        }
        if (!feed) {
          await t.tap(find.byType(AquaDropdownFormField<String>).last);
          await t.pumpAndSettle();
          await capture('stocked-treatment-picker-${size.$1.toInt()}');
          Navigator.of(t.element(find.byType(InlinePondRecordForm))).pop();
          await t.pumpAndSettle();
        }
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pumpAndSettle();
      }
    }
    debugDisableShadows = oldShadows;
  });
}
