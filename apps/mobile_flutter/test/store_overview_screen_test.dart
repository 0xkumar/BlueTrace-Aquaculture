import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/data/store_activity_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_activity.dart';
import 'package:aqualedger_mobile/core/data/store_purchase_history_provider.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/data/local_store_brands_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/core/domain/store_usage.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_stock_view.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_product_stock_view.dart';
import 'package:aqualedger_mobile/features/farmer/store_batch_usage_view.dart';
import 'package:aqualedger_mobile/features/farmer/store_edit_screen.dart';
import 'package:aqualedger_mobile/features/farmer/store_stock_history_screen.dart';
import 'package:aqualedger_mobile/features/farmer/store_activity_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'store_record_tabs_test.dart' show chooseStoreCategory;

class _OverviewActivity extends StoreActivityRepository {
  _OverviewActivity()
    : super(
        demo: true,
        inventory: InventoryRepository(demo: true),
        pl: StorePlRepository(demo: true),
      );
  @override
  Future<StoreActivityPage> load(
    String farm, {
    StoreActivity? before,
    int pageSize = 60,
  }) async => const StoreActivityPage([], hasMore: false);
}

InventoryItem item(String id, String brand, int number, double quantity) =>
    InventoryItem({
      'id': id,
      'farm_id': 'farm',
      'name': '$brand · Feed $number',
      'category': 'Feed',
      'brand': brand,
      'feed_number': number,
      'unit': 'kg',
      'package_weight': 25,
      'package_unit': 'bags',
      'total': quantity * 2,
      'remaining': quantity,
      'remaining_value': quantity * 70,
      'purchased_total': quantity * 2,
    });
StoreMonthlyConsumption monthlyFixture() => StoreMonthlyConsumption({
  'month': '2026-09-01',
  'months': ['2026-09-01'],
  'can_view_financials': true,
  'partial_access': false,
  'ponds': [
    for (var i = 0; i < 4; i++)
      {
        'pond_id': 'pond-$i',
        'pond_name': 'Pond ${i + 1}',
        'total_cost': 121550,
        'entry_count': 5,
        'has_unpriced': false,
      },
  ],
  'entries': [],
});
final stock = [
  item('a', 'Avanti', 3, 1200),
  item('b', 'Avanti', 4, 800),
  item('c', 'CP', 4, 400),
  for (final (category, unit, quantity) in [
    ('Probiotics', 'kg', 125),
    ('Minerals', 'kg', 80),
    ('Chemicals', 'L', 20),
    ('Chemicals', 'kg', 10),
    ('Supplements', 'L', 12),
    ('Other', 'units', 4),
  ])
    InventoryItem({
      'id': '$category-$unit',
      'farm_id': 'farm',
      'name': '$category product',
      'category': category,
      'unit': unit,
      'total': quantity.toDouble(),
      'remaining': quantity.toDouble(),
      'remaining_value': quantity * 100,
    }),
];
final batches = StoreUsageBatch.group([
  for (final (name, feed, cost, revenue) in [
    ('Pond 01', 1200, 98400, 0),
    ('Pond 02', 1870, 155700, 0),
    ('Pond 03', 1650, 124600, 310000),
    ('Pond 04', 1450, 107500, 314800),
  ])
    {
      'id': name,
      'pond_id': name,
      'pond_name': name,
      'stocking_date': '2026-09-01',
      'batch_month': '2026-09-01',
      'closed_at': revenue == 0 ? null : '2026-10-06',
      'final_harvest_date': revenue == 0 ? null : '2026-10-04',
      'feed_kg': feed,
      'total_cost': cost,
      'revenue': revenue,
    },
]);
final history = [
  StoreStockAddition({
    'id': 'one',
    'name': 'Avanti · No. 5',
    'category': 'Feed',
    'unit': 'kg',
    'quantity': 2000,
    'total_cost': 140000,
    'previous_quantity': 200,
    'quantity_after': 2200,
    'received_at': '2026-09-20T05:00:00Z',
    'actor_name': 'Ravi',
    'actor_role': 'MANAGER',
    'package_weight': 25,
    'package_unit': 'bags',
  }),
];

class _DelayedStoreAccessRepository extends InventoryRepository {
  _DelayedStoreAccessRepository() : super(demo: true);
  final accessRequests = <String>[];
  final permissions = <String, Completer<StoreAccess>>{};
  int writes = 0;

  @override
  Future<StoreAccess> storeAccess(String farm) {
    accessRequests.add(farm);
    return permissions.putIfAbsent(farm, Completer<StoreAccess>.new).future;
  }

  @override
  Future<void> purchase(InventoryPurchase p, String request) async {
    writes++;
    throw StateError('Opening Add a Store Record must not purchase stock.');
  }

  @override
  Future<void> removeStock({
    required String farmId,
    required String productId,
    required double quantity,
    required String unit,
    required String request,
    DateTime? recordDate,
  }) async {
    writes++;
    throw StateError('Opening Add a Store Record must not remove stock.');
  }
}

Future<void> _pumpAccessOverview(
  WidgetTester tester,
  _DelayedStoreAccessRepository repository,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        seedFarmsProvider.overrideWith(
          (ref) async => const [
            FarmChoice('farm', 'Bluewater Farm'),
            FarmChoice('second-farm', 'Second Farm'),
          ],
        ),
        inventoryRepositoryProvider.overrideWithValue(repository),
        localStoreBrandsProvider.overrideWith((ref) async => <String>[]),
        for (final farm in ['farm', 'second-farm'])
          storePlBalanceProvider(
            farm,
          ).overrideWith((ref) async => const StorePlBalance.empty()),
        for (final farm in ['farm', 'second-farm']) ...[
          storePlPurchaseHistoryProvider(farm).overrideWith((ref) async => []),
          inventoryStockProvider(farm).overrideWith((ref) async => stock),
          storeMonthlyConsumptionProvider((
            farmId: farm,
            month: null,
          )).overrideWith((ref) async => monthlyFixture()),
          storeStockHistoryProvider(farm).overrideWith((ref) async => history),
          storeEditHistoryProvider(farm).overrideWith((ref) async => []),
        ],
      ],
      child: MaterialApp(theme: AquaTheme.light, home: const InventoryScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    double scale = 1,
    GlobalKey? boundary,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storeActivityRepositoryProvider.overrideWithValue(
            _OverviewActivity(),
          ),
          storePlPurchaseHistoryProvider(
            'farm',
          ).overrideWith((ref) async => []),
          seedFarmsProvider.overrideWith(
            (ref) async => const [FarmChoice('farm', 'Bluewater Farm')],
          ),
          inventoryStockProvider('farm').overrideWith((ref) async => stock),
          storePlBalanceProvider('farm').overrideWith(
            (ref) async =>
                const StorePlBalance(purchasedPl: 100000, bonusPl: 10000),
          ),
          storeMonthlyConsumptionProvider((
            farmId: 'farm',
            month: null,
          )).overrideWith((ref) async => monthlyFixture()),
          storeStockHistoryProvider(
            'farm',
          ).overrideWith((ref) async => history),
          storeEditHistoryProvider('farm').overrideWith((ref) async => []),
          storeAccessProvider('farm').overrideWith(
            (ref) async => const StoreAccess(canAdd: true, canRemove: true),
          ),
        ],
        child: RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            theme: AquaTheme.light,
            debugShowCheckedModeBanner: false,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: child,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Store three-dot menu opens read-only Activity for the selected farm',
    (tester) async {
      await pump(tester, const InventoryScreen());
      expect(find.byKey(const ValueKey('store-menu')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('store-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      expect(find.byType(StoreActivityScreen), findsOneWidget);
      expect(
        tester
            .widget<StoreActivityScreen>(find.byType(StoreActivityScreen))
            .farmId,
        'farm',
      );
      expect(find.text('User name'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(InventoryScreen), findsOneWidget);
    },
  );

  testWidgets(
    'Add a Store Record opens while permission lookup is pending and reuses it',
    (tester) async {
      final repository = _DelayedStoreAccessRepository();
      await _pumpAccessOverview(tester, repository);
      expect(repository.accessRequests, ['farm']);
      expect(repository.writes, 0);

      await tester.tap(find.text('Add a Store Record'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(InventoryManageItemScreen), findsOneWidget);
      expect(
        find.byKey(const ValueKey('store-date-Probiotics')),
        findsOneWidget,
      );
      expect(find.text('Product Name'), findsOneWidget);
      expect(find.byKey(const ValueKey('store-mode-false')), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Add To Store'),
            )
            .onPressed,
        isNull,
      );
      expect(repository.accessRequests, ['farm']);

      repository.permissions['farm']!.complete(
        const StoreAccess(canAdd: true, canRemove: true),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('store-mode-false')), findsNothing);
      expect(find.byKey(const ValueKey('store-mode-true')), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add a Store Record'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('store-mode-true')), findsNothing);
      expect(repository.accessRequests, ['farm']);
      expect(repository.writes, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Store access prefetch uses the currently selected farm', (
    tester,
  ) async {
    final repository = _DelayedStoreAccessRepository();
    await _pumpAccessOverview(tester, repository);
    repository.permissions['farm']!.complete(
      const StoreAccess(canAdd: true, canRemove: true),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AquaDropdownFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second Farm').last);
    await tester.pumpAndSettle();
    expect(repository.accessRequests, ['farm', 'second-farm']);
    repository.permissions['second-farm']!.complete(
      const StoreAccess(canAdd: false, canRemove: false),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add a Store Record'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<InventoryManageItemScreen>(
            find.byType(InventoryManageItemScreen),
          )
          .farm
          .id,
      'second-farm',
    );
    expect(find.byKey(const ValueKey('store-mode-true')), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Add To Store'),
          )
          .onPressed,
      isNull,
    );
    expect(repository.accessRequests, ['farm', 'second-farm']);
    expect(repository.writes, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'PL balance tile opens warehouse stock before the purchase form',
    (tester) async {
      await pump(tester, const InventoryScreen());
      final tile = find.byKey(
        const ValueKey('store-warehouse-category-PL Purchase'),
      );
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: tile, matching: find.text('1,10,000 PL')),
        findsOneWidget,
      );
      expect(find.text('Coming later'), findsNothing);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byType(InventoryWarehouseScreen), findsOneWidget);
      expect(find.byType(InventoryManageItemScreen), findsNothing);
      expect(find.byKey(const ValueKey('warehouse-pl-stock')), findsOneWidget);
      expect(find.text('PL'), findsWidgets);
      expect(find.text('Vannamei Pl'), findsOneWidget);
      expect(find.text('1,10,000'), findsOneWidget);
      expect(find.text('Purchased PL available'), findsNothing);
      expect(find.text('Bonus PL available'), findsNothing);
      expect(find.text('No products in this category.'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Add a Store Record'));
      await tester.pumpAndSettle();
      expect(find.byType(InventoryManageItemScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('store-pl-purchased')), findsNothing);
      await chooseStoreCategory(tester, 'PL Purchase');
      expect(find.byKey(const ValueKey('store-pl-purchased')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a failed Store access prefetch can be retried in Add a Store Record',
    (tester) async {
      final repository = _DelayedStoreAccessRepository();
      await _pumpAccessOverview(tester, repository);
      repository.permissions['farm']!.completeError(
        StateError('A temporary network failure'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add a Store Record'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('store-mode-true')), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Add To Store'),
            )
            .onPressed,
        isNull,
      );
      final retry = find.text('Retry Store access');
      await tester.scrollUntilVisible(
        retry,
        150,
        scrollable: find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.ensureVisible(retry);
      await tester.pumpAndSettle();
      expect(retry.hitTestable(), findsOneWidget);
      repository.permissions['farm'] = Completer<StoreAccess>();
      await tester.tap(retry);
      await tester.pump();
      expect(repository.accessRequests, ['farm', 'farm']);
      repository.permissions['farm']!.complete(
        const StoreAccess(canAdd: true, canRemove: true),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('store-mode-true')), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Add To Store'),
            )
            .onPressed,
        isNotNull,
      );
      expect(repository.writes, 0);
      expect(tester.takeException(), isNull);
    },
  );

  for (final unavailable in ['loading', 'error']) {
    testWidgets(
      'Purchase history stays available while overview is $unavailable',
      (tester) async {
        final stockPending = Completer<List<InventoryItem>>();
        final batchesPending = Completer<StoreMonthlyConsumption>();
        final historyRequests = <String>[];
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              seedFarmsProvider.overrideWith(
                (ref) async => const [
                  FarmChoice('farm', 'Bluewater Farm'),
                  FarmChoice('second-farm', 'Second Farm'),
                ],
              ),
              for (final farm in ['farm', 'second-farm']) ...[
                storePlPurchaseHistoryProvider(
                  farm,
                ).overrideWith((ref) async => []),
                inventoryStockProvider(farm).overrideWith(
                  (ref) => unavailable == 'loading'
                      ? stockPending.future
                      : Future.error(StateError('Stock unavailable')),
                ),
                storeMonthlyConsumptionProvider((
                  farmId: farm,
                  month: null,
                )).overrideWith(
                  (ref) => unavailable == 'loading'
                      ? batchesPending.future
                      : Future.error(StateError('Batches unavailable')),
                ),
                storePlBalanceProvider(
                  farm,
                ).overrideWith((ref) async => const StorePlBalance.empty()),
                storeAccessProvider(farm).overrideWith(
                  (ref) async =>
                      const StoreAccess(canAdd: false, canRemove: false),
                ),
                storeStockHistoryProvider(farm).overrideWith((ref) async {
                  historyRequests.add(farm);
                  return history;
                }),
              ],
            ],
            child: MaterialApp(
              theme: AquaTheme.light,
              home: const InventoryScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final card = find.byKey(const ValueKey('store-purchase-history'));
        expect(card.hitTestable(), findsOneWidget);
        expect(historyRequests, isEmpty);
        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<StoreStockHistoryScreen>(
                find.byType(StoreStockHistoryScreen),
              )
              .farm
              .id,
          'farm',
        );
        expect(historyRequests, ['farm']);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.byType(AquaDropdownFormField<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Second Farm').last);
        await tester.pumpAndSettle();
        expect(card.hitTestable(), findsOneWidget);
        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<StoreStockHistoryScreen>(
                find.byType(StoreStockHistoryScreen),
              )
              .farm
              .id,
          'second-farm',
        );
        expect(historyRequests, ['farm', 'second-farm']);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 1.5]) {
      testWidgets(
        'overview and Warehouse preserve clear navigation at $width / $scale',
        (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await pump(tester, const InventoryScreen(), scale: scale);
          expect(find.text('My stock'), findsNothing);
          expect(find.text('Pond usage'), findsNothing);
          expect(find.text('Stock history'), findsNothing);
          expect(find.text('Latest stock addition'), findsNothing);
          final purchaseCard = find.byKey(
            const ValueKey('store-purchase-history'),
          );
          expect(find.text('In your Store'), findsOneWidget);
          expect(find.text('In your Store'), findsOneWidget);
          expect(find.text('In your warehouse'), findsNothing);
          expect(find.text('View Store'), findsOneWidget);
          expect(find.text('View stock'), findsNothing);
          for (final (category, quantity) in [
            ('Feed', '2,400 kg'),
            ('Probiotics', '125 kg'),
            ('Minerals', '80 kg'),
            ('Chemicals', '20 L\n10 kg'),
            ('Supplements', '12 L'),
          ]) {
            expect(
              find.descendant(
                of: find.byKey(ValueKey('store-warehouse-category-$category')),
                matching: find.text(quantity),
              ),
              findsOneWidget,
            );
          }
          expect(
            find.byKey(const ValueKey('store-warehouse-category-Other')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('store-warehouse-category-PL Purchase')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(
                const ValueKey('store-warehouse-category-PL Purchase'),
              ),
              matching: find.text('1,10,000 PL'),
            ),
            findsOneWidget,
          );
          final overviewScrollable = find
              .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable),
              )
              .first;
          final lastTilePosition =
              tester
                  .getTopLeft(
                    find.byKey(
                      const ValueKey('store-warehouse-category-PL Purchase'),
                    ),
                  )
                  .dy +
              tester.state<ScrollableState>(overviewScrollable).position.pixels;
          await tester.scrollUntilVisible(
            purchaseCard,
            150,
            scrollable: overviewScrollable,
          );
          await tester.ensureVisible(purchaseCard);
          await tester.pumpAndSettle();
          expect(purchaseCard.hitTestable(), findsOneWidget);
          expect(find.text('View purchases by date'), findsOneWidget);
          expect(tester.getSize(purchaseCard).width, width - 32);
          expect(
            tester.getTopLeft(purchaseCard).dy +
                tester
                    .state<ScrollableState>(overviewScrollable)
                    .position
                    .pixels,
            greaterThan(lastTilePosition),
          );
          expect(
            tester.getTopLeft(purchaseCard).dy,
            lessThan(tester.getTopLeft(find.text('Pond consumption')).dy),
          );
          await tester.drag(overviewScrollable, const Offset(0, 1500));
          await tester.pumpAndSettle();
          for (final category in [
            'Feed',
            'Probiotics',
            'Minerals',
            'Chemicals',
            'Supplements',
          ]) {
            final tile = find.byKey(
              ValueKey('store-warehouse-category-$category'),
            );
            await Scrollable.ensureVisible(tester.element(tile), alignment: .5);
            await tester.pumpAndSettle();
            await tester.tap(tile);
            await tester.pumpAndSettle();
            expect(find.text('Warehouse stock'), findsOneWidget);
            expect(
              tester
                  .widget<InventoryStockView>(find.byType(InventoryStockView))
                  .category,
              category,
            );
            final productName = category == 'Feed'
                ? 'Avanthi · No. 3'
                : '$category Product';
            final product = stock.firstWhere(
              (item) => item.category == category,
            );
            final productRow = find.byKey(
              ValueKey('warehouse-product-${product.id}'),
            );
            await tester.scrollUntilVisible(
              find.text(productName).first,
              120,
              scrollable: find
                  .descendant(
                    of: find.byKey(const ValueKey('inventory-stock-list')),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            );
            expect(find.text(productName), findsWidgets);
            expect(productRow, findsOneWidget);
            expect(
              find.descendant(of: productRow, matching: find.text(productName)),
              findsOneWidget,
            );
            await Scrollable.ensureVisible(
              tester.element(find.text(productName).first),
              alignment: .4,
            );
            await tester.pumpAndSettle();
            await tester.tap(find.text(productName).first);
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('warehouse-product-purchases-sheet')),
              findsOneWidget,
            );
            expect(find.byType(InventoryStockProductDetails), findsNothing);
            await tester.tap(
              find.byKey(const ValueKey('warehouse-product-purchases-close')),
            );
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('warehouse-product-purchases-sheet')),
              findsNothing,
            );
            expect(find.byType(InventoryStockView), findsOneWidget);
            expect(find.text('Warehouse stock'), findsOneWidget);
            expect(productRow, findsOneWidget);
            expect(find.text('Purchased total'), findsNothing);
            expect(find.text('Last restock balance'), findsNothing);
            expect(
              find.text(
                category == 'Feed' ? 'Probiotics Product' : 'Avanthi · No. 3',
                skipOffstage: false,
              ),
              findsWidgets,
            );
            expect(tester.takeException(), isNull);
            await tester.pageBack();
            await tester.pumpAndSettle();
          }
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('store-month-total')),
            150,
            scrollable: overviewScrollable,
          );
          expect(find.text('Monthly expenses'), findsOneWidget);
          expect(find.text('₹4,86,200.00'), findsOneWidget);
          expect(find.text('Recorded batch expenses'), findsNothing);
          expect(tester.takeException(), isNull);
          await tester.scrollUntilVisible(
            find.text('View Store'),
            -150,
            scrollable: overviewScrollable,
          );
          await Scrollable.ensureVisible(
            tester.element(find.text('View Store')),
            alignment: .3,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('View Store'));
          await tester.pumpAndSettle();
          expect(find.text('Warehouse stock'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('warehouse-stock-history')),
            findsNothing,
          );
          expect(find.text('Purchase history'), findsNothing);
          await tester.pageBack();
          await tester.pumpAndSettle();
          final homePurchaseCard = find.byKey(
            const ValueKey('store-purchase-history'),
          );
          await tester.scrollUntilVisible(
            homePurchaseCard,
            150,
            scrollable: overviewScrollable,
          );
          await tester.ensureVisible(homePurchaseCard);
          await tester.pumpAndSettle();
          await tester.tap(homePurchaseCard);
          await tester.pumpAndSettle();
          expect(find.text('Purchase history'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('purchase-date-picker')),
            findsOneWidget,
          );
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('purchase-row-one')),
            120,
            scrollable: find
                .descendant(
                  of: find.byKey(const ValueKey('purchase-journal-list')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('purchase-row-one')),
              matching: find.text('2,000 kg'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('purchase-row-one')),
              matching: find.text('₹1,40,000.00'),
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('purchase-journal-summary')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('purchase-journal-total')),
            findsNothing,
          );
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('purchase-day-total-2026-09-20')),
            120,
            scrollable: find
                .descendant(
                  of: find.byKey(const ValueKey('purchase-journal-list')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(
            tester
                .widget<Text>(
                  find.byKey(const ValueKey('purchase-day-total-2026-09-20')),
                )
                .data,
            '₹1,40,000.00',
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  if (Platform.environment['BLUETRACE_CAPTURE_STORE'] == '1') {
    testWidgets('export implemented Store screens for visual review', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        final loader = FontLoader('Noto Sans');
        for (final path in [
          '/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf',
          '/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf',
        ]) {
          loader.addFont(
            Future.value(ByteData.sublistView(await File(path).readAsBytes())),
          );
        }
        await loader.load();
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
      Future<void> capture(String name, GlobalKey key) async {
        await tester.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory(
            Platform.environment['BLUETRACE_STORE_CAPTURE_DIRECTORY'] ??
                '../../preview/store-value-implemented/store',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/$name.png',
          ).writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
      }

      for (final (name, screen) in <(String, Widget)>[
        ('overview', const InventoryScreen()),
        (
          'feed-stock',
          const InventoryWarehouseScreen(
            farm: FarmChoice('farm', 'Bluewater Farm'),
            initialCategory: 'Feed',
          ),
        ),
        (
          'probiotics-stock',
          const InventoryWarehouseScreen(
            farm: FarmChoice('farm', 'Bluewater Farm'),
            initialCategory: 'Probiotics',
          ),
        ),
        (
          'batch-cycles',
          StoreBatchUsageView(
            batch: batches.first,
            onCycleSelected: (_) {},
            onRefresh: () async {},
          ),
        ),
        (
          'warehouse',
          const InventoryWarehouseScreen(
            farm: FarmChoice('farm', 'Bluewater Farm'),
          ),
        ),
        (
          'history',
          const StoreStockHistoryScreen(
            farm: FarmChoice('farm', 'Bluewater Farm'),
          ),
        ),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        final key = GlobalKey();
        await pump(tester, screen, boundary: key);
        await capture(name, key);
        if (name == 'overview') {
          final overviewScroll = find
              .descendant(
                of: find.byKey(const ValueKey('inventory-stock-list')),
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('store-purchase-history')),
            120,
            scrollable: overviewScroll,
          );
          await tester.pumpAndSettle();
          await capture('overview-purchase-placement', key);
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('store-month-total')),
            150,
            scrollable: find
                .descendant(
                  of: find.byKey(const ValueKey('inventory-stock-list')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await Scrollable.ensureVisible(
            tester.element(find.byKey(const ValueKey('store-month-total'))),
            alignment: 1,
          );
          await tester.pumpAndSettle();
          await capture('overview-expenses', key);
        }
        expect(tester.takeException(), isNull);
      }
    });
  }
}
