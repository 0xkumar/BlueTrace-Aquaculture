import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/data/store_purchase_history_provider.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/store_edit_screen.dart';
import 'package:aqualedger_mobile/features/farmer/store_stock_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _farm = FarmChoice('farm', 'Bluewater Farm');
Finder _key(String value) => find.byKey(ValueKey(value));

StoreStockAddition _purchase(
  String id, {
  required int purchased,
  required int bonus,
  required int remainingPurchased,
  required int remainingBonus,
  required int day,
}) => StoreStockAddition({
  'id': id,
  'farm_id': _farm.id,
  'name': 'Vannamei PL',
  'category': 'PL Purchase',
  'kind': 'pl_purchase',
  'unit': 'PL',
  'quantity': purchased + bonus,
  'purchased_pl': purchased,
  'bonus_pl': bonus,
  'remaining_quantity': remainingPurchased + remainingBonus,
  'remaining_purchased_pl': remainingPurchased,
  'remaining_bonus_pl': remainingBonus,
  'record_date': '2026-10-${day.toString().padLeft(2, '0')}',
  'received_at': '2026-10-${day.toString().padLeft(2, '0')}T10:00:00Z',
  'total_cost': 350.0,
  // The live RPC returns JSON numbers, while demo receipt prices are strings.
  'total_price': 300.0,
  'transportation_charges': 50.0,
  'actor_name': 'Ravi',
  'actor_role': 'OWNER',
});

final _purchases = [
  _purchase(
    'exhausted',
    purchased: 50000,
    bonus: 5000,
    remainingPurchased: 0,
    remainingBonus: 0,
    day: 1,
  ),
  _purchase(
    'partial',
    purchased: 100000,
    bonus: 20000,
    remainingPurchased: 10000,
    remainingBonus: 2000,
    day: 2,
  ),
  _purchase(
    'full',
    purchased: 100000,
    bonus: 8000,
    remainingPurchased: 100000,
    remainingBonus: 8000,
    day: 3,
  ),
];

final _inventory = [
  for (final category in ['Feed', 'Minerals'])
    InventoryItem({
      'id': category,
      'farm_id': _farm.id,
      'name': '$category product',
      'category': category,
      'unit': 'kg',
      'remaining': 10.0,
      'total': 10.0,
      'remaining_value': 100.0,
    }),
];

Future<void> _pump(
  WidgetTester tester, {
  double width = 390,
  double scale = 1,
  bool history = false,
  bool owner = true,
  StorePlBalance balance = const StorePlBalance(
    purchasedPl: 110000,
    bonusPl: 10000,
    remainingCost: '36000',
  ),
  Future<List<StoreStockAddition>> Function()? available,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        inventoryRepositoryProvider.overrideWithValue(
          InventoryRepository(demo: true),
        ),
        inventoryStockProvider(
          _farm.id,
        ).overrideWith((ref) async => _inventory),
        storePlBalanceProvider(_farm.id).overrideWith((ref) async => balance),
        storePlAvailablePurchasesProvider(
          _farm.id,
        ).overrideWith((ref) => available?.call() ?? Future.value(_purchases)),
        storePlPurchaseHistoryProvider(
          _farm.id,
        ).overrideWith((ref) async => _purchases),
        storeStockHistoryProvider(
          _farm.id,
        ).overrideWith((ref) async => <StoreStockAddition>[]),
        storeEditHistoryProvider(_farm.id).overrideWith((ref) async => []),
        storeAccessProvider(_farm.id).overrideWith(
          (ref) async => StoreAccess(canAdd: true, canRemove: owner),
        ),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: history
            ? const StoreStockHistoryScreen(farm: _farm)
            : const InventoryWarehouseScreen(farm: _farm),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _reveal(
  WidgetTester tester,
  Finder target, {
  bool popup = false,
}) async {
  final scrollable = find
      .descendant(
        of: _key(
          popup ? 'warehouse-pl-purchases-scroll' : 'inventory-stock-list',
        ),
        matching: find.byType(Scrollable),
      )
      .first;
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 120, scrollable: scrollable);
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Future<void> _openPl(WidgetTester tester) async {
  await _reveal(tester, _key('warehouse-pl-purchases-open'));
  // The product name itself must open the same details as other stock rows.
  await tester.tap(find.text('Vannamei Pl'));
  await tester.pumpAndSettle();
  expect(_key('warehouse-pl-purchases-sheet'), findsOneWidget);
}

void main() {
  for (final size in [(390.0, 1.0), (320.0, 1.5)]) {
    testWidgets(
      'PL matches warehouse tables and includes bonus at ${size.$1}px / ${size.$2} text',
      (tester) async {
        await _pump(tester, width: size.$1, scale: size.$2);
        final feedHeader = _key('warehouse-table-header-Feed');
        final feedProductStyle = tester
            .widget<Text>(
              find.descendant(of: feedHeader, matching: find.text('Feed')),
            )
            .style;
        await _reveal(tester, _key('warehouse-pl-stock'));
        final section = _key('warehouse-pl-stock');
        expect(
          find.descendant(of: section, matching: find.text('PL')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: section, matching: find.text('Product')),
          findsNothing,
        );
        final plProductStyle = tester
            .widget<Text>(
              find.descendant(of: section, matching: find.text('PL')),
            )
            .style;
        expect(plProductStyle?.fontSize, feedProductStyle?.fontSize);
        expect(plProductStyle?.fontWeight, feedProductStyle?.fontWeight);
        expect(
          find.descendant(of: section, matching: find.text('Vannamei Pl')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: section, matching: find.text('1,20,000')),
          findsOneWidget,
        );
        for (final text in [
          'PL Purchases',
          'View purchases',
          'Purchased PL available',
          'Bonus PL available',
          'Total PL available',
        ]) {
          expect(
            find.descendant(of: section, matching: find.text(text)),
            findsNothing,
          );
        }
        expect(
          find.descendant(
            of: section,
            matching: find.textContaining('Stock value'),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);

        await _openPl(tester);
        final sheet = _key('warehouse-pl-purchases-sheet');
        expect(find.text('Available Purchases'), findsOneWidget);
        expect(find.text('Purchase history'), findsNothing);
        final height = tester.widget<FractionallySizedBox>(
          find
              .ancestor(of: sheet, matching: find.byType(FractionallySizedBox))
              .first,
        );
        expect(height.heightFactor, .62);
        expect(_key('warehouse-pl-purchase-exhausted'), findsNothing);
        final partial = _key('warehouse-pl-purchase-partial');
        await _reveal(tester, partial, popup: true);
        expect(
          find.descendant(of: partial, matching: find.text('12,000 remaining')),
          findsOneWidget,
        );
        for (final text in [
          '2 Oct 2026',
          'Original : 1,00,000',
          'Bonus : 20,000',
          'PL & Transport Cost : ₹300.00 + ₹50.00',
        ]) {
          expect(
            find.descendant(of: partial, matching: find.text(text)),
            findsOneWidget,
          );
        }
        // Original figures stay separate from the smaller available balance.
        for (final text in [
          '12,000 PL remaining',
          'Original : 12,000',
          'Original : 1,20,000',
          'Bonus : 2,000',
          '1,20,000 PL',
          'Purchase cost: ₹350.00',
        ]) {
          expect(
            find.descendant(of: partial, matching: find.text(text)),
            findsNothing,
          );
        }
        expect(
          find.descendant(
            of: partial,
            matching: find.textContaining('purchased ·'),
          ),
          findsNothing,
        );
        if (size.$1 == 390) {
          final date = find.descendant(
            of: partial,
            matching: find.text('2 Oct 2026'),
          );
          final remaining = find.descendant(
            of: partial,
            matching: find.text('12,000 remaining'),
          );
          expect(
            tester.getCenter(date).dx,
            lessThan(tester.getCenter(remaining).dx),
          );
          expect(
            tester.getTopLeft(date).dy,
            closeTo(tester.getTopLeft(remaining).dy, 1),
          );
        }
        await _reveal(tester, _key('warehouse-pl-purchase-full'), popup: true);
        expect(_key('warehouse-pl-purchase-full'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('PL popup refreshes remaining receipts when reopened', (
    tester,
  ) async {
    var purchases = _purchases;
    await _pump(tester, available: () async => purchases);
    await _openPl(tester);
    expect(_key('warehouse-pl-purchase-partial'), findsOneWidget);
    await tester.tap(_key('warehouse-pl-purchases-close'));
    await tester.pumpAndSettle();
    purchases = [_purchases.last];
    await _openPl(tester);
    expect(_key('warehouse-pl-purchase-partial'), findsNothing);
    expect(_key('warehouse-pl-purchase-full'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('depleted PL shows zero and no old receipts in its popup', (
    tester,
  ) async {
    await _pump(
      tester,
      balance: const StorePlBalance.empty(),
      available: () async => [],
    );
    await tester.tap(_key('warehouse-show-out-of-stock'));
    await tester.pumpAndSettle();
    await _reveal(tester, _key('warehouse-pl-stock'));
    expect(
      find.descendant(of: _key('warehouse-pl-stock'), matching: find.text('0')),
      findsOneWidget,
    );
    await _openPl(tester);
    expect(find.text('No purchases with stock remaining.'), findsOneWidget);
    expect(_key('warehouse-pl-purchase-exhausted'), findsNothing);
    expect(_key('warehouse-pl-purchase-partial'), findsNothing);
    expect(_key('warehouse-pl-purchase-full'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'failed remaining lookup does not display full purchase history',
    (tester) async {
      await _pump(tester, available: () async => throw StateError('Offline'));
      await _openPl(tester);
      expect(find.text('Retry'), findsOneWidget);
      expect(_key('warehouse-pl-purchase-exhausted'), findsNothing);
      expect(_key('warehouse-pl-purchase-partial'), findsNothing);
      expect(_key('warehouse-pl-purchase-full'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Purchase History preserves exhausted receipts and original PL totals',
    (tester) async {
      await _pump(tester, history: true);
      for (final purchase in _purchases) {
        final row = _key('purchase-row-${purchase.id}');
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        expect(row, findsOneWidget);
      }
      expect(find.text('55,000 PL'), findsOneWidget);
      expect(find.text('1,20,000 PL'), findsOneWidget);
      expect(find.text('1,08,000 PL'), findsOneWidget);
      expect(find.text('12,000 PL'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('manager sees remaining PL without purchase prices', (
    tester,
  ) async {
    await _pump(tester, owner: false);
    await _openPl(tester);
    expect(_key('warehouse-pl-purchase-partial'), findsOneWidget);
    expect(find.textContaining('₹'), findsNothing);
    expect(find.textContaining('PL & Transport Cost'), findsNothing);
    expect(find.text('Original : 1,00,000'), findsWidgets);
    expect(find.text('Bonus : 20,000'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
