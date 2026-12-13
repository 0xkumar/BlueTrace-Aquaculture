import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/feeding_tray_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/widgets/page_navigation.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show feedProductsProvider, applicationCatalogProvider;
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'record_form_test_support.dart';
import 'add_water_report_test.dart' show chooseWater, enterWater;

void main() {
  testWidgets(
    'reference Feed route opens the chosen pond and uses only sufficient Store stock',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final capture = Platform.environment['BLUETRACE_CAPTURE_FEED'] == '1';
      final boundary = GlobalKey();
      if (capture) {
        await tester.runAsync(() async {
          final font = FontLoader('Noto Sans');
          for (final weight in ['Regular', 'Bold']) {
            font.addFont(
              Future.value(
                ByteData.sublistView(
                  await File(
                    '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
                  ).readAsBytes(),
                ),
              ),
            );
          }
          await font.load();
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
      }
      final pond = testRecordPond().data;
      pond['name'] = 'Test 1';
      pond['stocking_date'] = DateTime.now()
          .subtract(const Duration(days: 14))
          .toIso8601String()
          .substring(0, 10);
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [jsonEncode(pond)],
        'aqualedger.demo.farm.v1': 'kokkiligadda farma',
      });
      final stock = InventoryRepository(demo: true);
      await stock.purchase(recordFeedPurchase(), 'reference-stock');
      await stock.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Minerals',
          name: 'Pond Mineral Mix',
          quantity: 20,
          unit: 'kg',
          packageWeight: 1,
          packageUnit: 'packets',
          price: 1000,
        ),
        'treatment-stock',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appRepositoryProvider.overrideWithValue(DemoAppRepository()),
            quickInputRepositoryProvider.overrideWithValue(
              QuickInputRepository(demo: true),
            ),
            inventoryRepositoryProvider.overrideWithValue(stock),
            applicationCatalogProvider.overrideWith(
              (ref) async => const [
                ApplicationCatalogInfo(
                  id: 'catalog-mineral',
                  name: 'Pond Mineral Mix',
                  defaultUnit: 'kg',
                ),
                ApplicationCatalogInfo(
                  id: 'catalog-probiotic',
                  name: 'Probiotic',
                  defaultUnit: 'kg',
                ),
              ],
            ),
            feedProductsProvider.overrideWith(
              (ref) async => const [
                FeedProductInfo(id: 'catalog-avanti', label: 'Avanti · Grower'),
                FeedProductInfo(id: 'catalog-cp', label: 'CP Nova · 2P'),
                FeedProductInfo(
                  id: 'catalog-growel',
                  label: 'Growel · Finisher',
                ),
              ],
            ),
          ],
          child: RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AquaTheme.light,
              home: const PageNavigation(
                path: '/farmer/quick-input/feed',
                child: QuickInputScreen(kind: QuickInputKind.feed),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('choose-pond-pond')));
      await tester.pumpAndSettle();

      Future<void> screenshot(String name) async {
        if (!capture) return;
        await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory(
            Platform.environment['BLUETRACE_CAPTURE_DIRECTORY'] ??
                '../../preview/tray-feed-selection-implemented',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      expect(find.byType(TabBar), findsOneWidget);
      expect(find.byKey(const ValueKey('add-feed')), findsNothing);
      expect(find.text('Feeding Date *'), findsOneWidget);
      expect(find.text('Feed 1'), findsOneWidget);
      expect(find.text('Quantity *'), findsOneWidget);
      expect(find.text('Feed 1 *'), findsNothing);
      expect(find.text('From Store'), findsNothing);
      expect(find.text('Yes'), findsNothing);
      expect(find.text('No'), findsNothing);
      expect(find.text('Save').hitTestable(), findsOneWidget);
      expect(find.byType(RadioGroup<bool>), findsNothing);
      await screenshot('initial');

      await saveRecordForm(tester);
      expect(recordOptions(), findsNothing);
      expect(
        (await stock.recordEntries(
          QuickPond(pond),
          feed: true,
          date: DateTime.now(),
        )),
        isEmpty,
      );
      await chooseRecordProduct(tester, 'Avanti · Feed 2');
      await tester.enterText(recordQuantity(), '12.5');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await screenshot('from-store');
      await saveRecordForm(tester);
      expect(
        (await stock.stock(
          'farm',
        )).firstWhere((item) => item.category == 'Feed').remaining,
        87.5,
      );
      expect(recordOptions(), findsWidgets);
      await screenshot('saved');
      if (capture) {
        await openRecordOptions(tester);
        await screenshot('feed-options');
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        await addRecord(tester);
        await tester.ensureVisible(recordQuantity().last);
        await tester.pumpAndSettle();
        await screenshot('feed-add-another');
        await tester.tap(find.text('Cancel').last);
        await tester.pumpAndSettle();
      }

      await saveRecordForm(tester);
      await tester.enterText(recordQuantity(), '101');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await screenshot('insufficient-store-stock');
      await saveRecordForm(tester);
      expect(
        (await stock.stock(
          'farm',
        )).firstWhere((item) => item.category == 'Feed').remaining,
        87.5,
      );
      expect(
        (await stock.recordEntries(
          QuickPond(pond),
          feed: true,
          date: DateTime.now(),
        )).single.fromStore,
        isTrue,
      );
      expect(find.text('Save changes'), findsOneWidget);
      await tester.enterText(recordQuantity(), '15');
      await saveRecordForm(tester);
      expect(
        (await stock.stock(
          'farm',
        )).firstWhere((item) => item.category == 'Feed').remaining,
        85,
      );
      if (capture) {
        await tester.tap(find.widgetWithText(Tab, 'Treatment'));
        await tester.pumpAndSettle();
        expect(find.text('Treatment Date *'), findsOneWidget);
        await screenshot('treatment-initial');
        await chooseRecordProduct(tester, 'Pond Mineral Mix');
        await tester.enterText(recordQuantity(), '2.5');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await screenshot('treatment-from-store');
        await saveRecordForm(tester, feed: false);
        expect(find.text('+ Add Another'), findsOneWidget);
        await screenshot('treatment-saved');
        await openRecordOptions(tester, feed: false);
        await screenshot('treatment-options');
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        await addRecord(tester, feed: false);
        await screenshot('treatment-add-another');
        await tester.ensureVisible(
          find.byType(AquaDropdownFormField<String>).last,
        );
        await tester.tap(find.byType(AquaDropdownFormField<String>).last);
        await tester.pumpAndSettle();
        await screenshot('treatment-store-products');
        await tester.tap(find.text('Pond Mineral Mix · 1 kg · Packet').last);
        await tester.pumpAndSettle();
        await tester.enterText(recordQuantity().last, '3');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await screenshot('treatment-store-only');
        await saveRecordForm(tester, feed: false);
        expect(
          (await stock.stock(
            'farm',
          )).firstWhere((item) => item.category == 'Minerals').remaining,
          14.5,
        );
        await screenshot('treatment-two-saved');
        final prefs = await SharedPreferences.getInstance();
        final feedRows = prefs.getStringList(QuickInputRepository.feedKey)!;
        final firstFeed = Map<String, dynamic>.from(jsonDecode(feedRows.first));
        await prefs.setStringList(QuickInputRepository.feedKey, [
          ...feedRows,
          for (final n in [2, 3])
            jsonEncode({
              ...firstFeed,
              'id': 'preview-feed-$n',
              'session_number': n,
              'session_label': 'Feed $n',
              'quantity_kg': n == 2 ? 8.0 : 6.0,
            }),
        ]);
        ProviderScope.containerOf(
          tester.element(find.byType(QuickInputScreen)),
        ).invalidate(trayFeedChoicesProvider);
        await tester.tap(find.text('Feeding Tray').first);
        await tester.pumpAndSettle();
        await screenshot('tray-initial');
        await selectTrayFeed(tester, 2);
        await screenshot('tray-feed-sections');
        await tester.ensureVisible(trayTimeField(2));
        await tester.pumpAndSettle();
        await tester.tap(trayTimeField(2));
        await tester.pumpAndSettle();
        await screenshot('tray-time-options');
        await tester.tap(find.text('1.15 hr').last);
        await tester.pumpAndSettle();
        for (var i = 1; i <= 4; i++) {
          final choice = find.byKey(
            ValueKey('feed-2-tray-$i-${i == 2 ? 'FEW' : 'EMPTY'}'),
          );
          await tester.ensureVisible(choice);
          await tester.pumpAndSettle();
          await tester.tap(choice);
          await tester.pumpAndSettle();
        }
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('tray-date')),
          -180,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .last,
        );
        await tester.pumpAndSettle();
        await screenshot('tray-observation');
        await tester.tap(find.byKey(const ValueKey('save-tray')));
        await tester.pumpAndSettle();
        await screenshot('tray-saved');
        await selectTrayFeed(tester, 1);
        await screenshot('tray-feed-1-after-2');
        await tester.ensureVisible(trayTimeField(1));
        await tester.pumpAndSettle();
        await tester.tap(trayTimeField(1));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('2.30 hr').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('2.30 hr').last);
        await tester.pumpAndSettle();
        for (var i = 1; i <= 4; i++) {
          final choice = find.byKey(ValueKey('tray-$i-EMPTY'));
          await tester.ensureVisible(choice);
          await tester.pumpAndSettle();
          await tester.tap(choice);
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(const ValueKey('save-tray')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('save-tray')).hitTestable(),
          findsOneWidget,
        );
        await selectTrayFeed(tester, 1);
        expect(
          find.byTooltip('Options for Feed 1 observation'),
          findsOneWidget,
        );
        await screenshot('tray-two-saved');
        await selectTrayFeed(tester, 2);
        final trayMenu = find.byTooltip('Options for Feed 2 observation');
        await tester.ensureVisible(trayMenu);
        await tester.pumpAndSettle();
        await tester.tap(trayMenu);
        await tester.pumpAndSettle();
        expect(find.text('Edit observation'), findsOneWidget);
        await screenshot('tray-options');
        await tester.tap(find.text('Delete observation'));
        await tester.pumpAndSettle();
        await screenshot('tray-delete-confirmation');
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        for (final tab in ['Sampling', 'Harvest']) {
          await tester.ensureVisible(find.text(tab).first);
          await tester.pumpAndSettle();
          await tester.tap(find.text(tab).first);
          await tester.pumpAndSettle();
          if (tab == 'Sampling') {
            await tester.enterText(
              find.byKey(const ValueKey('quick-record-count per kg')),
              '80',
            );
            FocusManager.instance.primaryFocus?.unfocus();
            await tester.pumpAndSettle();
          }
          if (tab == 'Harvest') {
            for (final entry in {
              'harvest weight': '125',
              'count per kg': '40',
              'price per kg': '250',
            }.entries) {
              final field = find.byKey(ValueKey('quick-record-${entry.key}'));
              await tester.ensureVisible(field);
              await tester.pumpAndSettle();
              await tester.enterText(field, entry.value);
            }
          }
          await tester.tap(
            find.byKey(
              ValueKey(
                'save-daily-${tab == 'Sampling' ? 'sampling' : 'harvest'}',
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.pump(const Duration(seconds: 4));
          await tester.pumpAndSettle();
          await tester.drag(
            find
                .byWidgetPredicate(
                  (widget) =>
                      widget is Scrollable &&
                      widget.axisDirection == AxisDirection.down,
                )
                .last,
            const Offset(0, 4000),
          );
          await tester.pumpAndSettle();
          await screenshot('${tab.toLowerCase()}-saved');
        }
        await tester.ensureVisible(find.text('Treatment').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Treatment').first);
        await tester.pumpAndSettle();
        await openRecordOptions(tester, feed: false);
        await tester.tap(find.text('Delete treatment'));
        await tester.pumpAndSettle();
        await screenshot('treatment-delete-confirmation');
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Add Water Report').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add Water Report').first);
        await tester.pumpAndSettle();
        await screenshot('water-report-top');
        await chooseWater(tester, 'ph', 'Enter Manually');
        await enterWater(tester, 'ph', '6.8');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await screenshot('water-report-manual');
        await chooseWater(tester, 'salinity', '15');
        await chooseWater(tester, 'carbonates', '10');
        await enterWater(tester, 'bicarbonates', '120');
        await enterWater(tester, 'calcium', '40');
        await enterWater(tester, 'magnesium', '80');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await screenshot('water-report-calculations');
        for (final entry in {
          'potassium': '20',
          'sodium': '200',
          'total_ammonia': '0.1',
          'un_ionised_ammonia': '0.0123',
          'nitrites': '0.2',
        }.entries) {
          await enterWater(tester, entry.key, entry.value);
        }
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await screenshot('water-report-bottom');
        await tester.tap(find.byKey(const ValueKey('save-water-report')));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        await tester.drag(
          find
              .byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              )
              .last,
          const Offset(0, 4000),
        );
        await tester.pumpAndSettle();
        await screenshot('water-report-saved');
        await tester.tap(find.byKey(const ValueKey('water-date')));
        await tester.pumpAndSettle();
        await screenshot('water-calendar-saved-date');
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Add Microbiology Report').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add Microbiology Report').first);
        await tester.pumpAndSettle();
        await screenshot('microbiology-initial');
        await tester.enterText(
          find.byKey(const ValueKey('quick-record-yellow colonies')),
          '20',
        );
        await tester.enterText(
          find.byKey(const ValueKey('quick-record-green colonies')),
          '5',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await screenshot('microbiology-total-count');
        await tester.tap(find.byKey(const ValueKey('save-daily-vibrio')));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        await screenshot('microbiology-saved');

        expect(
          find.byKey(const ValueKey('generate-smart-water-report')),
          findsNothing,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );
}
