import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/widgets/page_navigation.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'record_form_test_support.dart';

Finder _shortcut(String prefix) => find.byWidgetPredicate(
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
          await File(
            '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
          ).readAsBytes(),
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
  for (final feed in [true, false]) {
    for (final narrow in [false, true]) {
      final title = feed ? 'feed' : 'treatment';
      final scenario = '$title-shortage';
      final size = narrow ? 'narrow-large-text' : 'standard';
      testWidgets(
        'capture Store shortcut $scenario $size',
        (tester) async {
          final previousShadows = debugDisableShadows;
          debugDisableShadows = false;
          addTearDown(() => debugDisableShadows = previousShadows);
          tester.view.physicalSize = Size(narrow ? 320 : 390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await _loadFonts(tester);

          final pond = testRecordPond().data
            ..['name'] = 'Pond A1'
            ..['farms'] = {'name': 'Blue Farm'};
          SharedPreferences.setMockInitialValues({
            QuickInputRepository.pondsKey: [jsonEncode(pond)],
            'aqualedger.demo.farm.v1': 'Blue Farm',
          });
          final repo = InventoryRepository(demo: true);
          await repo.purchase(
            feed ? recordFeedPurchase() : recordTreatmentPurchase(),
            'initial-stock',
          );
          final item = (await repo.stock('farm')).single;
          final boundary = GlobalKey();
          final kind = feed ? QuickInputKind.feed : QuickInputKind.treatment;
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
                  theme: AquaTheme.light,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(narrow ? 1.5 : 1)),
                    child: child!,
                  ),
                  home: PageNavigation(
                    path: '/farmer/quick-input/${feed ? 'feed' : 'treatment'}',
                    child: QuickInputScreen(kind: kind),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          Future<void> screenshot(String name) async {
            await tester.runAsync(() async {
              final image =
                  await (boundary.currentContext!.findRenderObject()
                          as RenderRepaintBoundary)
                      .toImage(pixelRatio: 2);
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              final directory = Directory(
                Platform.environment['BLUETRACE_CAPTURE_DIRECTORY'] ??
                    '../../preview/store-record-shortcut-implemented',
              )..createSync(recursive: true);
              await File(
                '${directory.path}/$name.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }

          await chooseRecordProduct(tester, item.name);
          await tester.ensureVisible(recordQuantity());
          await tester.enterText(recordQuantity(), '25');
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          expect(_shortcut('store-record-shortcut-'), findsNothing);
          await screenshot('$title-ready-$size');
          await tester.enterText(recordQuantity(), '125');
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();

          await saveRecordForm(tester, feed: feed);
          const shortage =
              'Not enough stock. Reduce the quantity or add stock first.';
          expect(find.text(shortage), findsOneWidget);
          final message = _shortcut('store-record-shortcut-');
          final link = _shortcut('add-store-record-');
          await tester.ensureVisible(message);
          await tester.pumpAndSettle();
          expect(message, findsOneWidget);
          expect(link.hitTestable(), findsOneWidget);
          expect(find.text('Save').hitTestable(), findsOneWidget);
          final card = find
              .ancestor(
                of: message,
                matching: find.byWidgetPredicate(
                  (widget) => widget is Container && widget.key is GlobalKey,
                ),
              )
              .first;
          final cardBounds = tester.getRect(card);
          final messageBounds = tester.getRect(message);
          expect(messageBounds.left, greaterThan(cardBounds.left));
          expect(messageBounds.right, lessThan(cardBounds.right));
          expect(messageBounds.bottom, lessThan(cardBounds.bottom));
          expect(
            messageBounds.top,
            greaterThanOrEqualTo(tester.getRect(recordQuantity()).bottom),
          );
          expect(tester.takeException(), isNull);
          await screenshot('$scenario-$size');

          await tester.tap(link);
          await tester.pumpAndSettle();
          final store = tester.widget<InventoryManageItemScreen>(
            find.byType(InventoryManageItemScreen),
          );
          expect(store.farm.id, 'farm');
          expect(store.initialCategory, feed ? 'Feed' : 'Probiotics');
          await repo.purchase(
            feed ? recordFeedPurchase() : recordTreatmentPurchase(),
            'refill-stock',
          );
          Navigator.of(
            tester.element(find.byType(InventoryManageItemScreen)),
          ).pop();
          await tester.pumpAndSettle();
          await tester.ensureVisible(recordQuantity());
          await tester.pumpAndSettle();
          expect(
            tester.widget<TextField>(recordQuantity()).controller!.text,
            '125',
          );
          expect(find.text(item.name), findsOneWidget);
          expect(find.text('200 kg available in Store'), findsOneWidget);
          expect(find.text(shortage), findsNothing);
          expect(message, findsNothing);
          expect(link, findsNothing);
          expect(
            await repo.recordEntries(QuickPond(pond), feed: feed),
            isEmpty,
          );
          expect(tester.takeException(), isNull);

          await screenshot('$title-restocked-$size');
          await tester.pumpWidget(const SizedBox());
          debugDisableShadows = previousShadows;
        },
        skip: Platform.environment['BLUETRACE_CAPTURE_STORE_SHORTCUT'] != '1',
      );
    }
  }
}
