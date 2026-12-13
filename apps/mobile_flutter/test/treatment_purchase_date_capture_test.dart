import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/features/farmer/inline_pond_record_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'record_form_test_support.dart';

Finder _keyPrefix(String prefix) => find.byWidgetPredicate(
  (widget) =>
      widget.key is ValueKey &&
      (widget.key as ValueKey).value.toString().startsWith(prefix),
);

Future<void> _loadFonts(WidgetTester tester) => tester.runAsync(() async {
  final text = FontLoader('Noto Sans');
  for (final weight in ['Regular', 'Bold']) {
    text.addFont(
      Future.value(
        ByteData.sublistView(
          await File('assets/fonts/NotoSans-$weight.ttf').readAsBytes(),
        ),
      ),
    );
  }
  await text.load();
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

void main() {
  for (final scenario in [
    (name: 'phone', width: 390.0, scale: 1.0),
    (name: 'narrow', width: 320.0, scale: 1.0),
    (name: 'large-text', width: 390.0, scale: 1.5),
  ]) {
    testWidgets(
      'capture Treatment purchase date feedback ${scenario.name}',
      (tester) async {
        final oldShadows = debugDisableShadows;
        debugDisableShadows = false;
        addTearDown(() => debugDisableShadows = oldShadows);
        tester.view.physicalSize = Size(scenario.width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await _loadFonts(tester);

        seedRecordPond();
        final repo = InventoryRepository(demo: true);
        final purchaseDay = DateTime(2026, 12, 1);
        final consumptionDay = DateTime(2026, 11, 30);
        await repo.purchase(
          recordTreatmentPurchase(
            category: 'Minerals',
            name: 'Pond Mineral Mix',
            quantity: 25,
            recordDate: purchaseDay,
          ),
          'date-feedback-stock',
        );
        final boundary = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appRepositoryProvider.overrideWithValue(DemoAppRepository()),
              quickInputRepositoryProvider.overrideWithValue(
                QuickInputRepository(demo: true),
              ),
              inventoryRepositoryProvider.overrideWithValue(repo),
            ],
            child: RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AquaTheme.light.copyWith(
                  splashFactory: NoSplash.splashFactory,
                ),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scenario.scale)),
                  child: child!,
                ),
                home: Scaffold(
                  appBar: AppBar(title: const Text('Add Treatment Data')),
                  body: InlinePondRecordForm(
                    pond: testRecordPond(),
                    feed: false,
                    initialDate: consumptionDay,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await chooseRecordProduct(tester, 'Pond Mineral Mix');
        await tester.ensureVisible(recordQuantity());
        await tester.enterText(recordQuantity(), '1');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        expect(find.text('0 kg available in Store'), findsOneWidget);
        expect(
          find.text(
            'Pond Mineral Mix was added to Store on 1 Dec 2026, '
            "but You're trying to consume on 30 Nov 2026.",
          ),
          findsOneWidget,
        );
        expect(_keyPrefix('store-date-notice-'), findsOneWidget);
        expect(_keyPrefix('store-available-'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory(
            Platform.environment['BLUETRACE_CAPTURE_DIRECTORY'] ??
                '../../preview/treatment-purchase-date-implemented-20261213',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/${scenario.name}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        debugDisableShadows = oldShadows;
      },
      skip: Platform.environment['BLUETRACE_CAPTURE_STORE_DATES'] != '1',
    );
  }
}
