import 'dart:async';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/data/store_purchase_history_provider.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/features/farmer/store_pl_purchases_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _farm = FarmChoice('farm', 'Blue Farm');

StoreStockAddition _receipt(String id, int remaining) => StoreStockAddition({
  'id': id,
  'name': 'PL',
  'category': 'PL Purchase',
  'unit': 'PL',
  'quantity': 120,
  'purchased_pl': 100,
  'bonus_pl': 20,
  'remaining_quantity': remaining,
  'remaining_purchased_pl': remaining - 10,
  'remaining_bonus_pl': 10,
  'record_date': '2026-11-01',
  'total_cost': 35.0,
  'total_price': 30.0,
  'transportation_charges': 5.0,
});

void main() {
  testWidgets(
    'PL popup retains confirmed receipts while refreshing and replaces them on completion',
    (tester) async {
      final pending = Completer<List<StoreStockAddition>>();
      var loads = 0;
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            storePlBalanceProvider(_farm.id).overrideWith(
              (ref) async => const StorePlBalance(
                purchasedPl: 90,
                bonusPl: 10,
                remainingCost: '25.00',
              ),
            ),
            storePlAvailablePurchasesProvider(_farm.id).overrideWith((ref) {
              loads++;
              return loads == 1
                  ? Future.value([_receipt('before-refresh', 100)])
                  : pending.future;
            }),
            storeAccessProvider(_farm.id).overrideWith(
              (ref) async => const StoreAccess(canAdd: true, canRemove: true),
            ),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showStorePlPurchases(context, farm: _farm),
                  child: const Text('Open PL'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open PL'));
      await tester.pumpAndSettle();
      final oldCard = find.byKey(
        const ValueKey('warehouse-pl-purchase-before-refresh'),
      );
      expect(oldCard, findsOneWidget);
      expect(find.text('100 remaining'), findsOneWidget);

      final refresh = tester
          .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
          .show();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(loads, 2);
      expect(pending.isCompleted, isFalse);
      expect(tester.takeException(), isNull);
      expect(oldCard, findsOneWidget);
      expect(find.text('100 remaining'), findsOneWidget);

      pending.complete([_receipt('after-refresh', 40)]);
      await tester.pumpAndSettle();
      await refresh;
      expect(oldCard, findsNothing);
      expect(
        find.byKey(const ValueKey('warehouse-pl-purchase-after-refresh')),
        findsOneWidget,
      );
      expect(find.text('40 remaining'), findsOneWidget);
      expect(find.text('Original : 100'), findsOneWidget);
      expect(find.text('Bonus : 20'), findsOneWidget);
      expect(find.text('PL & Transport Cost : ₹30.00 + ₹5.00'), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('warehouse-pl-current-stock')),
            )
            .data,
        '40 PL',
      );
      expect(tester.takeException(), isNull);
    },
  );
}
