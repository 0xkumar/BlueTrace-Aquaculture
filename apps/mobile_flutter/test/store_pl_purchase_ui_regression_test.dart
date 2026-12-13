import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/store_edit_screen.dart';
import 'package:aqualedger_mobile/features/farmer/store_pl_purchase_form.dart';
import 'package:aqualedger_mobile/features/farmer/store_stock_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _farm = FarmChoice('farm', 'Blue Farm');
Finder _key(String value) => find.byKey(ValueKey(value));

Future<String> _savePl(StorePlRepository repository) => repository.save(
  StorePlRecord(
    farmId: _farm.id,
    date: storePlToday(),
    removing: false,
    purchasedPl: 1000,
    bonusPl: 100,
    eachPrice: '0.3',
    totalPrice: '300',
    transportationCharges: '50',
  ),
  'pl-purchase',
);

Future<void> _saveFeed(InventoryRepository repository) => repository.purchase(
  InventoryPurchase(
    farmId: _farm.id,
    category: 'Feed',
    name: 'Avanti',
    brand: 'Avanti',
    feedCode: '2',
    recordDate: storePlToday(),
    quantity: 1,
    unit: 'bags',
    packageWeight: 25,
    packageUnit: 'bags',
    price: 1000,
  ),
  'feed-purchase',
);

Future<void> _pump(
  WidgetTester tester, {
  required InventoryRepository inventory,
  required StorePlRepository pl,
  bool warehouse = false,
  double width = 390,
  double scale = 1,
  GlobalKey? boundary,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        inventoryRepositoryProvider.overrideWithValue(inventory),
        storePlRepositoryProvider.overrideWithValue(pl),
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: warehouse
              ? const InventoryWarehouseScreen(farm: _farm)
              : const StoreStockHistoryScreen(farm: _farm),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _reveal(
  WidgetTester tester,
  Finder target, {
  Finder? scrollable,
}) async {
  if (target.evaluate().isNotEmpty) {
    await tester.ensureVisible(target);
  } else {
    await tester.scrollUntilVisible(
      target,
      150,
      scrollable:
          scrollable ??
          find
              .byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              )
              .last,
    );
  }
  await tester.pumpAndSettle();
}

Future<void> _openHistoryDetail(WidgetTester tester, String id) async {
  final row = _key('purchase-row-$id');
  await _reveal(tester, row);
  await tester.tap(row);
  await tester.pumpAndSettle();
  expect(_key('purchase-detail-sheet'), findsOneWidget);
}

Future<void> _openWarehousePl(WidgetTester tester) async {
  final card = _key('warehouse-pl-purchases-open');
  await _reveal(tester, card);
  await tester.tap(card);
  await tester.pumpAndSettle();
  expect(_key('warehouse-pl-purchases-sheet'), findsOneWidget);
  expect(find.byType(StorePlPurchaseForm), findsNothing);
}

Future<void> _expectDetail(
  WidgetTester tester,
  String label,
  String value,
) async {
  final scrollable = find.descendant(
    of: _key('purchase-detail-scroll'),
    matching: find.byType(Scrollable),
  );
  await _reveal(tester, find.text(label), scrollable: scrollable);
  expect(find.text(label), findsOneWidget);
  expect(
    find.descendant(
      of: _key('purchase-detail-sheet'),
      matching: find.text(value),
    ),
    findsOneWidget,
  );
}

/// Use the actual live repository/parser so a missing JSON value cannot be
/// concealed by constructing StorePlBalance with its default known-zero cost.
Future<StorePlRepository> _livePl(
  WidgetTester tester,
  Map<String, dynamic> response,
  List<String> calls, {
  List<Map<String, dynamic>> history = const [],
  List<Map<String, dynamic>> remaining = const [],
}) async {
  final client = (await tester.runAsync(
    () async => SupabaseClient(
      'https://example.supabase.co',
      'test',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        calls.add(request.url.path);
        expect(jsonDecode(request.body)['p_farm'], _farm.id);
        final body = switch (request.url.path) {
          '/rest/v1/rpc/get_store_pl_balance' => response,
          '/rest/v1/rpc/get_store_edit_history' => history,
          '/rest/v1/rpc/get_store_pl_available_purchases' => remaining,
          _ => <Map<String, dynamic>>[],
        };
        return http.Response(
          jsonEncode(body),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    ),
  ))!;
  addTearDown(() => tester.runAsync(client.dispose));
  return StorePlRepository(demo: false, client: client);
}

void main() {
  late InventoryRepository inventory;
  late StorePlRepository pl;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'aqualedger.demo.account-phone.v1': '919999999999',
      'aqualedger.demo.role.919999999999.v1': 'OWNER',
      'aqualedger.demo.farmer-name.v1': 'Ravi',
    });
    inventory = InventoryRepository(demo: true);
    pl = StorePlRepository(demo: true, inventory: inventory);
  });

  testWidgets(
    'saved PL appear in combined history and the PL category filter',
    (tester) async {
      final id = await _savePl(pl);
      await _saveFeed(inventory);
      await _pump(tester, inventory: inventory, pl: pl);
      expect(_key('purchase-row-$id'), findsOneWidget);
      expect(_key('purchase-row-feed-purchase'), findsOneWidget);
      expect(find.text('1,100 PL'), findsOneWidget);

      await tester.tap(_key('purchase-category-picker'));
      await tester.pumpAndSettle();
      await tester.tap(_key('purchase-category-PL Purchase'));
      await tester.pumpAndSettle();
      expect(_key('purchase-row-$id'), findsOneWidget);
      expect(_key('purchase-row-feed-purchase'), findsNothing);
      await _openHistoryDetail(tester, id);
      await _expectDetail(tester, 'Purchased PL', '1,000 PL');
      await _expectDetail(tester, 'Bonus PL', '100 PL');
      await _expectDetail(tester, 'Total PL', '1,100 PL');
      await _expectDetail(tester, 'Total PL price', '₹300.00');
      await _expectDetail(tester, 'Transportation charges', '₹50.00');
      await _expectDetail(tester, 'Total purchase cost', '₹350.00');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PL purchase detail edits its saved receipt and refreshes history',
    (tester) async {
      final id = await _savePl(pl);
      await _pump(tester, inventory: inventory, pl: pl);
      await _openHistoryDetail(tester, id);
      await tester.tap(_key('purchase-detail-edit'));
      await tester.pumpAndSettle();
      expect(find.byType(StoreEntryEditScreen), findsOneWidget);
      expect(find.byType(StorePlPurchaseForm), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(_key('store-pl-purchased'))
            .controller!
            .text,
        '1000',
      );
      await _reveal(tester, _key('store-pl-bonus'));
      expect(
        tester.widget<TextFormField>(_key('store-pl-bonus')).enabled,
        isFalse,
      );
      await _reveal(tester, _key('store-pl-purchased'));
      await tester.enterText(_key('store-pl-purchased'), '1100');
      FocusManager.instance.primaryFocus?.unfocus();
      await _reveal(tester, _key('store-pl-save'));
      await tester.tap(_key('store-pl-save'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      expect(find.byType(StoreEntryEditScreen), findsNothing);
      expect(find.byType(StoreStockHistoryScreen), findsOneWidget);
      final history = await pl.purchaseHistory(_farm.id);
      expect(history, hasLength(1));
      expect(history.single.id, id);
      expect(history.single.quantity, 1200);
      expect(find.text('1,200 PL'), findsOneWidget);
      await _openHistoryDetail(tester, id);
      await _expectDetail(tester, 'Bonus PL', '100 PL');
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [(390.0, 1.0), (320.0, 1.5)]) {
    testWidgets(
      'warehouse PL row opens available purchases and details at ${size.$1}px / ${size.$2} text',
      (tester) async {
        final id = await _savePl(pl);
        await _pump(
          tester,
          inventory: inventory,
          pl: pl,
          warehouse: true,
          width: size.$1,
          scale: size.$2,
        );
        expect(tester.widget<Text>(_key('warehouse-store-value')).data, '₹350');
        await _openWarehousePl(tester);
        expect(find.text('Available Purchases'), findsOneWidget);
        final card = _key('warehouse-pl-purchase-$id');
        expect(card, findsOneWidget);
        expect(
          tester.widget<Text>(_key('warehouse-pl-current-value')).data,
          'Stock value: ₹350',
        );
        await _reveal(tester, card);
        for (final text in [
          '1,100 remaining',
          'Original : 1,000',
          'Bonus : 100',
          'PL & Transport Cost : ₹300.00 + ₹50.00',
        ]) {
          expect(
            find.descendant(of: card, matching: find.text(text)),
            findsOneWidget,
          );
        }
        expect(
          find.descendant(of: card, matching: find.text('1,100 PL remaining')),
          findsNothing,
        );
        final view = _key('warehouse-pl-view-purchase-$id');
        await _reveal(tester, view);
        await tester.tap(view);
        await tester.pumpAndSettle();
        expect(_key('warehouse-pl-purchases-sheet'), findsNothing);
        expect(_key('purchase-detail-sheet'), findsOneWidget);
        await _expectDetail(tester, 'Purchased PL', '1,000 PL');
        await _expectDetail(tester, 'Transportation charges', '₹50.00');
        await _expectDetail(tester, 'Total purchase cost', '₹350.00');
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('live PL carrying value contributes to owner total stock value', (
    tester,
  ) async {
    await _saveFeed(inventory);
    final calls = <String>[];
    final live = await _livePl(tester, {
      'purchased_pl': 500,
      'bonus_pl': 50,
      'total_pl': 550,
      'remaining_cost': '175.49',
    }, calls);
    await _pump(tester, inventory: inventory, pl: live, warehouse: true);
    expect(tester.widget<Text>(_key('warehouse-store-value')).data, '₹1,175');
    await _reveal(tester, _key('warehouse-pl-purchases-open'));
    expect(find.text('Stock value: ₹175'), findsNothing);
    await _openWarehousePl(tester);
    expect(
      tester.widget<Text>(_key('warehouse-pl-current-value')).data,
      'Stock value: ₹175',
    );
    expect(calls, contains('/rest/v1/rpc/get_store_pl_balance'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'live numeric PL invoice and transport remain separate on a partial receipt',
    (tester) async {
      final calls = <String>[];
      final live = await _livePl(
        tester,
        {
          'purchased_pl': 500,
          'bonus_pl': 50,
          'total_pl': 550,
          'remaining_cost': '175.00',
        },
        calls,
        history: [
          {
            'id': 'live-purchase',
            'kind': 'pl_purchase',
            'quantity': 1100,
            'purchased_pl': 1000,
            'bonus_pl': 100,
            'record_date': '2026-11-01',
            'created_at': '2026-11-01T10:00:00Z',
            'total_cost': 350.0,
            'total_price': 300.25,
            'transportation_charges': 49.75,
          },
        ],
        remaining: [
          {
            'id': 'live-purchase',
            'remaining_purchased_pl': 500,
            'remaining_bonus_pl': 50,
            'remaining_quantity': 550,
          },
        ],
      );
      await _pump(tester, inventory: inventory, pl: live, warehouse: true);
      await _openWarehousePl(tester);
      final card = _key('warehouse-pl-purchase-live-purchase');
      await _reveal(tester, card);
      for (final text in [
        '1 Nov 2026',
        '550 remaining',
        'Original : 1,000',
        'Bonus : 100',
        'PL & Transport Cost : ₹300.25 + ₹49.75',
      ]) {
        expect(
          find.descendant(of: card, matching: find.text(text)),
          findsOneWidget,
        );
      }
      expect(calls, contains('/rest/v1/rpc/get_store_pl_available_purchases'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'missing live PL value stays unavailable instead of showing zero',
    (tester) async {
      final calls = <String>[];
      final live = await _livePl(tester, {
        'purchased_pl': 1000,
        'bonus_pl': 100,
        'total_pl': 1100,
      }, calls);
      await _pump(tester, inventory: inventory, pl: live, warehouse: true);
      expect(tester.widget<Text>(_key('warehouse-store-value')).data, '—');
      await _reveal(tester, _key('warehouse-pl-purchases-open'));
      expect(find.text('Stock value unavailable'), findsNothing);
      expect(find.text('Stock value: ₹0'), findsNothing);
      await _openWarehousePl(tester);
      expect(
        tester.widget<Text>(_key('warehouse-pl-current-value')).data,
        'Stock value unavailable',
      );
      expect(calls, contains('/rest/v1/rpc/get_store_pl_balance'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('nonowner warehouse and saved PL detail do not expose prices', (
    tester,
  ) async {
    final id = await _savePl(pl);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('aqualedger.demo.account-phone.v1', '918888888888');
    await prefs.setString('aqualedger.demo.role.918888888888.v1', 'MANAGER');
    await _pump(tester, inventory: inventory, pl: pl, warehouse: true);
    expect(tester.widget<Text>(_key('warehouse-store-value')).data, '—');
    await _openWarehousePl(tester);
    expect(_key('warehouse-pl-current-value'), findsNothing);
    expect(find.textContaining('₹'), findsNothing);
    expect(find.textContaining('PL & Transport Cost'), findsNothing);
    await _reveal(tester, _key('warehouse-pl-view-purchase-$id'));
    await tester.tap(_key('warehouse-pl-view-purchase-$id'));
    await tester.pumpAndSettle();
    expect(_key('purchase-detail-sheet'), findsOneWidget);
    expect(
      find.descendant(
        of: _key('purchase-detail-sheet'),
        matching: find.text('1,000 PL'),
      ),
      findsOneWidget,
    );
    await _reveal(tester, find.text('Total purchase cost'));
    expect(find.textContaining('₹'), findsNothing);
    expect(_key('purchase-detail-edit'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  if (Platform.environment['BLUETRACE_CAPTURE_PL_FIX'] == '1') {
    testWidgets('capture saved PL warehouse popup and receipt details', (
      tester,
    ) async {
      await tester.runAsync(() async {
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
      final id = await _savePl(pl);
      final boundary = GlobalKey();
      await _pump(
        tester,
        inventory: inventory,
        pl: pl,
        warehouse: true,
        width: 320,
        scale: 1.5,
        boundary: boundary,
      );

      Future<void> capture(String name) async {
        final render =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        void repaint(RenderObject child) {
          child.markNeedsPaint();
          child.visitChildren(repaint);
        }

        repaint(render);
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final image = await render.toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory('/tmp/aqualedger-pl-review')
            ..createSync(recursive: true);
          await File(
            '${directory.path}/$name.png',
          ).writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
      }

      await _reveal(tester, _key('warehouse-pl-purchases-open'));
      await capture('warehouse-pl-table-320-large-text');
      await _openWarehousePl(tester);
      await capture('pl-available-purchases-320-large-text');
      await _reveal(tester, _key('warehouse-pl-view-purchase-$id'));
      await capture('pl-purchases-view-receipt-320-large-text');
      await tester.tap(_key('warehouse-pl-view-purchase-$id'));
      await tester.pumpAndSettle();
      await capture('pl-receipt-320-large-text');
      await _expectDetail(tester, 'Total purchase cost', '₹350.00');
      await capture('pl-receipt-cost-320-large-text');
      expect(tester.takeException(), isNull);
    });
  }
}
