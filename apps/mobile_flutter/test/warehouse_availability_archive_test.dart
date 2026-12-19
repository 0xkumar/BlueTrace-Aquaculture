import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/session_drafts.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/data/store_purchase_history_provider.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/core/widgets/session_draft.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_stock_view.dart';
import 'package:aqualedger_mobile/features/farmer/store_edit_screen.dart';
import 'package:aqualedger_mobile/features/farmer/store_stock_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _farm = FarmChoice('farm', 'Bluewater Farm');
Finder _key(String key) => find.byKey(ValueKey(key), skipOffstage: false);
Finder get _list => find
    .descendant(
      of: _key('inventory-stock-list'),
      matching: find.byType(Scrollable),
    )
    .first;

Map<String, dynamic> _row(
  String id,
  String name,
  String category,
  double remaining, {
  bool archived = false,
  String unit = 'kg',
  double? weight,
  String? pack,
  String? brand,
  String? code,
  double? value,
}) => {
  'id': id,
  'farm_id': 'farm',
  'name': name,
  'category': category,
  'unit': unit,
  'remaining': remaining,
  'total': remaining == 0 ? 100.0 : remaining * 1.5,
  'purchased_total': remaining == 0 ? 200.0 : remaining * 2,
  'remaining_value': value ?? remaining * 60,
  'package_weight': ?weight,
  'package_unit': ?pack,
  'brand': ?brand,
  'feed_code': ?code,
  if (archived) 'archived_at': '2026-10-29T10:00:00Z',
};

List<Map<String, dynamic>> _stockRows() => [
  _row(
    'feed',
    'Avanti Feed 3',
    'Feed',
    1200,
    weight: 25,
    pack: 'bags',
    brand: 'Avanti',
    code: '3',
  ),
  _row(
    'zero-feed',
    'Avanti Feed 2',
    'Feed',
    0,
    weight: 25,
    pack: 'bags',
    brand: 'Avanti',
    code: '2',
  ),
  _row('fraction', 'trace mineral mix', 'Minerals', .001),
  _row(
    'stale-archive',
    'pond probiotic',
    'Probiotics',
    8,
    archived: true,
    weight: 1,
    pack: 'packets',
  ),
  _row(
    'archived',
    'old calcium mix',
    'Minerals',
    0,
    archived: true,
    weight: 25,
    pack: 'bags',
  ),
];

class _WarehouseRepository extends InventoryRepository {
  _WarehouseRepository([List<Map<String, dynamic>>? stock])
    : rows = stock ?? _stockRows(),
      super(demo: true);
  final List<Map<String, dynamic>> rows;
  int archiveWrites = 0;
  @override
  Future<List<InventoryItem>> stock(String farm) async => [
    for (final row in rows) InventoryItem(Map<String, dynamic>.from(row)),
  ];
  @override
  Future<void> setProductArchived({
    required String farmId,
    required String productId,
    required bool archived,
  }) async {
    archiveWrites++;
    throw StateError('Warehouse visibility must not change archive records.');
  }
}

Future<void> _pump(
  WidgetTester tester,
  _WarehouseRepository repository, {
  StoreAccess access = const StoreAccess(canAdd: true, canRemove: true),
  Future<StoreAccess> Function()? loadAccess,
  double width = 390,
  double height = 844,
  double scale = 1,
  bool reducedMotion = false,
  Widget home = const InventoryWarehouseScreen(farm: _farm),
  SessionDraftStore? drafts,
  GlobalKey? boundary,
  List<StoreStockAddition> historyRows = const [],
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final draftStore = drafts ?? SessionDraftStore();
  await tester.pumpWidget(
    ProviderScope(
      retry: (retryCount, error) => null,
      overrides: [
        inventoryRepositoryProvider.overrideWithValue(repository),
        seedFarmsProvider.overrideWith((ref) async => const [_farm]),
        storeAccessProvider(
          _farm.id,
        ).overrideWith((ref) => loadAccess?.call() ?? Future.value(access)),
        storePlBalanceProvider(
          _farm.id,
        ).overrideWith((ref) async => const StorePlBalance.empty()),
        storeMonthlyConsumptionProvider((
          farmId: _farm.id,
          month: null,
        )).overrideWith(
          (ref) async => StoreMonthlyConsumption({
            'month': '2026-12-01',
            'can_view_financials': true,
            'ponds': [],
            'entries': [],
          }),
        ),
        storeStockHistoryProvider(
          _farm.id,
        ).overrideWith((ref) async => historyRows),
        storePlPurchaseHistoryProvider(
          _farm.id,
        ).overrideWith((ref) async => []),
        storeEditHistoryProvider(_farm.id).overrideWith((ref) async => []),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          theme: AquaTheme.light,
          debugShowCheckedModeBanner: false,
          builder: (context, child) => SessionDraftScope(
            store: draftStore,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
                disableAnimations: reducedMotion,
              ),
              child: child!,
            ),
          ),
          home: home,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openCategory(WidgetTester tester, String category) async {
  final tile = _key('store-warehouse-category-$category');
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

Future<void> _scrollToCategory(WidgetTester tester, String category) async {
  if (category == 'All') {
    tester.state<ScrollableState>(_list).position.jumpTo(0);
  } else {
    final section = category == 'PL Purchase'
        ? _key('warehouse-pl-stock')
        : _key('warehouse-category-section-$category');
    await Scrollable.ensureVisible(tester.element(section), alignment: 0);
  }
  await tester.pumpAndSettle();
}

Future<void> _showRow(WidgetTester tester, String id) async {
  await Scrollable.ensureVisible(
    tester.element(_key('warehouse-product-$id')),
    alignment: .5,
  );
  await tester.pumpAndSettle();
}

void _expectCategories({String category = 'All'}) {
  for (final value in inventoryCategories) {
    expect(
      _key('warehouse-category-section-$value'),
      category == 'All' || value == category ? findsOneWidget : findsNothing,
    );
  }
  expect(
    _key('warehouse-pl-stock'),
    category == 'All' || category == 'PL Purchase'
        ? findsOneWidget
        : findsNothing,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final (width, scale) in [
    (320.0, 1.0),
    (390.0, 1.0),
    (390.0, 2.0),
    (768.0, 1.5),
  ]) {
    testWidgets(
      'Store pages share common text and action sizing at $width / $scale',
      (tester) async {
        Object style(Finder finder) {
          final text = tester.renderObject<RenderParagraph>(finder).text.style!;
          return (
            text.fontFamily,
            text.fontSize,
            text.fontWeight,
            text.height,
            text.letterSpacing,
            text.color,
          );
        }

        Finder within(Finder parent, String text) =>
            find.descendant(of: parent, matching: find.text(text));
        final repository = _WarehouseRepository();
        await _pump(tester, repository, width: width, scale: scale);
        final title = style(within(find.byType(AppBar), 'Warehouse stock'));
        final subtitle = style(within(find.byType(AppBar), _farm.name));
        final header = _key('warehouse-table-header-Feed');
        final groupTitle = style(within(header, 'Feed'));
        final groupCount = style(within(header, '1 product'));
        final product = style(_key('warehouse-product-name-feed'));
        final row = _key('warehouse-product-feed');
        final detail = style(within(row, '25 kg per bag'));
        final total = style(_key('warehouse-category-total-Feed'));
        final search = tester.widget<TextField>(_key('inventory-search')).style;
        final action = _key('warehouse-add-record');
        final actionSize = tester.getSize(action);
        final actionText = style(within(action, 'Add a Store Record'));
        final actionIcon = tester
            .widget<Icon>(
              find.descendant(of: action, matching: find.byIcon(Icons.add)),
            )
            .size;

        await _pump(
          tester,
          repository,
          width: width,
          scale: scale,
          home: const StoreStockHistoryScreen(farm: _farm),
          historyRows: [
            StoreStockAddition({
              'id': 'text-match',
              'name': 'Feed comparison',
              'category': 'Feed',
              'quantity': 10,
              'unit': 'kg',
              'total_cost': 600,
              'record_date': '2026-10-28',
              'received_at': '2026-10-28T08:00:00Z',
            }),
          ],
        );
        expect(style(within(find.byType(AppBar), 'Purchase history')), title);
        expect(style(within(find.byType(AppBar), _farm.name)), subtitle);
        expect(style(_key('purchase-heading-2026-10-28')), groupTitle);
        expect(style(find.text('1 purchase')), groupCount);
        final receipt = _key('purchase-row-text-match');
        expect(style(within(receipt, 'Feed Comparison')), product);
        expect(style(within(receipt, 'Feed')), detail);
        expect(style(_key('purchase-day-total-2026-10-28')), total);
        expect(
          tester.widget<TextField>(_key('stock-history-search')).style,
          search,
        );
        expect(tester.takeException(), isNull);

        await _pump(
          tester,
          repository,
          width: width,
          scale: scale,
          home: const InventoryScreen(),
        );
        final homeAction = _key('store-add-record');
        expect(tester.getSize(homeAction), actionSize);
        expect(style(within(homeAction, 'Add a Store Record')), actionText);
        expect(
          tester
              .widget<Icon>(
                find.descendant(
                  of: homeAction,
                  matching: find.byIcon(Icons.add),
                ),
              )
              .size,
          actionIcon,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.5), (768.0, 1.0)]) {
    testWidgets(
      'visibility toggles preserve scroll position at $width with $scale text',
      (tester) async {
        final rows = [
          for (final category in inventoryCategories)
            for (var index = 0; index < 8; index++)
              _row(
                '$category-$index',
                '$category product $index',
                category,
                index.isEven ? 0 : 10,
                weight: 1,
                pack: 'packets',
              ),
        ];
        await _pump(
          tester,
          _WarehouseRepository(rows),
          width: width,
          scale: scale,
        );
        final position = tester.state<ScrollableState>(_list).position;
        final offsets = [
          0.0,
          80.0,
          300.0,
          800.0,
          position.maxScrollExtent - 100,
        ];
        for (final offset in offsets) {
          position.jumpTo(offset);
          await tester.pumpAndSettle();
          for (var toggle = 0; toggle < 4; toggle++) {
            await tester.tap(_key('warehouse-show-out-of-stock'));
            await tester.pumpAndSettle();
            expect(
              position.pixels,
              closeTo(offset, .01),
              reason:
                  'Toggling visibility must not navigate away from $offset.',
            );
            expect(
              tester
                  .widget<InventoryStockView>(find.byType(InventoryStockView))
                  .showOutOfStock,
              toggle.isEven,
            );
          }
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('category headers keep stock permanently expanded', (
    tester,
  ) async {
    await _pump(tester, _WarehouseRepository());
    expect(find.byType(ExpansionTile), findsNothing);
    expect(find.byType(ExpansionPanelList), findsNothing);
    final product = _key('warehouse-product-feed');
    expect(product, findsOneWidget);
    await tester.tap(_key('warehouse-table-header-Feed'));
    await tester.pumpAndSettle();
    expect(product, findsOneWidget);
    expect(tester.getSize(product).height, greaterThan(48));
    _expectCategories();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'default stock hides zero balances and removes archive controls',
    (tester) async {
      final repository = _WarehouseRepository();
      await _pump(tester, repository);
      expect(
        tester
            .widget<InventoryStockView>(find.byType(InventoryStockView))
            .showOutOfStock,
        isFalse,
      );
      expect(_key('warehouse-product-feed'), findsOneWidget);
      expect(_key('warehouse-product-fraction'), findsOneWidget);
      expect(_key('warehouse-product-stale-archive'), findsOneWidget);
      expect(_key('warehouse-product-zero-feed'), findsNothing);
      expect(_key('warehouse-product-archived'), findsNothing);
      expect(_key('warehouse-more-actions'), findsNothing);
      expect(find.text('Archive product'), findsNothing);
      expect(find.text('Restore product'), findsNothing);
      expect(repository.archiveWrites, 0);
      _expectCategories();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the switch includes previously archived products without changing records',
    (tester) async {
      final repository = _WarehouseRepository();
      await _pump(tester, repository);
      final archivedAt = repository.rows.last['archived_at'];
      await tester.tap(_key('warehouse-show-out-of-stock'));
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-zero-feed'), findsOneWidget);
      expect(_key('warehouse-product-archived'), findsOneWidget);
      expect(_key('warehouse-product-feed'), findsOneWidget);
      expect(find.text('Archived'), findsNothing);
      expect(find.text('Out of stock', skipOffstage: false), findsNWidgets(2));
      expect(repository.rows.last['archived_at'], archivedAt);
      expect(repository.archiveWrites, 0);
      await tester.tap(_key('warehouse-show-out-of-stock'));
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-zero-feed'), findsNothing);
      expect(_key('warehouse-product-archived'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'every Store tile opens only its category and Back returns to Store',
    (tester) async {
      final drafts = SessionDraftStore();
      drafts.write(
        'store/warehouse/farm',
        SessionDraftSnapshot(
          text: {'search': 'old calcium'},
          values: {'category': 'Minerals', 'showArchived': true},
        ),
      );
      await _pump(
        tester,
        _WarehouseRepository(),
        home: const InventoryScreen(),
        drafts: drafts,
      );
      for (final category in [
        'Minerals',
        'Feed',
        'Probiotics',
        'Chemicals',
        'Supplements',
        'PL Purchase',
        'Minerals',
      ]) {
        await _openCategory(tester, category);
        _expectCategories(category: category);
        expect(find.byType(InventoryWarehouseScreen), findsOneWidget);
        expect(
          tester
              .widget<InventoryStockView>(find.byType(InventoryStockView))
              .category,
          category,
        );
        final section = category == 'PL Purchase'
            ? _key('warehouse-pl-stock')
            : _key('warehouse-category-section-$category');
        final controls = _key('warehouse-show-out-of-stock');
        expect(
          tester.getTopLeft(section).dy,
          greaterThan(tester.getBottomRight(controls).dy),
        );
        expect(
          tester.getTopLeft(section).dy,
          lessThan(tester.getTopLeft(_key('warehouse-add-record')).dy - 48),
          reason:
              'The selected $category section must be visible above the bottom action.',
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(InventoryScreen), findsOneWidget);
        expect(find.byType(InventoryWarehouseScreen), findsNothing);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'iOS edge swipe returns directly from category stock to Store',
    (tester) async {
      await _pump(
        tester,
        _WarehouseRepository(),
        home: const InventoryScreen(),
      );
      await _openCategory(tester, 'Minerals');
      _expectCategories(category: 'Minerals');
      await tester.dragFrom(const Offset(1, 350), const Offset(350, 0));
      await tester.pumpAndSettle();
      expect(find.byType(InventoryScreen), findsOneWidget);
      expect(find.byType(InventoryWarehouseScreen), findsNothing);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'warehouse removes category chips and searches across the shared list',
    (tester) async {
      await _pump(tester, _WarehouseRepository());
      expect(_key('warehouse-category-navigation'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      await tester.enterText(_key('inventory-search'), 'pond');
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-stale-archive'), findsOneWidget);
      expect(_key('warehouse-product-feed'), findsNothing);
      await tester.tap(_key('inventory-search-clear'));
      await tester.pumpAndSettle();
      _expectCategories();
      expect(_key('warehouse-product-feed'), findsOneWidget);
      await _scrollToCategory(tester, 'Minerals');
      expect(_key('warehouse-show-out-of-stock').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'search and the visibility switch work together without an archive page',
    (tester) async {
      await _pump(tester, _WarehouseRepository());
      await tester.enterText(_key('inventory-search'), 'calcium');
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-archived'), findsNothing);
      expect(find.textContaining('out of stock. Turn on'), findsOneWidget);
      await tester.tap(_key('warehouse-show-out-of-stock'));
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-archived'), findsOneWidget);
      expect(_key('warehouse-product-feed'), findsNothing);
      expect(_key('warehouse-back-to-stock'), findsNothing);
      await tester.enterText(_key('inventory-search'), 'missing product');
      await tester.pumpAndSettle();
      expect(find.text('No products match your search.'), findsOneWidget);
      await tester.tap(_key('warehouse-clear-filters'));
      await tester.pumpAndSettle();
      _expectCategories();
      expect(_key('warehouse-product-feed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'empty categories remain reachable and empty PL follows the switch',
    (tester) async {
      await _pump(tester, _WarehouseRepository([]));
      _expectCategories();
      expect(
        find.text(
          'No products recorded in this category.',
          skipOffstage: false,
        ),
        findsNWidgets(6),
      );
      expect(_key('warehouse-pl-purchases-open'), findsNothing);
      await _scrollToCategory(tester, 'PL Purchase');
      expect(find.text('No PL in stock.'), findsOneWidget);
      await tester.tap(_key('warehouse-show-out-of-stock'));
      await tester.pumpAndSettle();
      expect(_key('warehouse-pl-purchases-open'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('read-only users can show zero stock without revealing prices', (
    tester,
  ) async {
    final repository = _WarehouseRepository();
    await _pump(
      tester,
      repository,
      access: const StoreAccess(canAdd: false, canRemove: false),
    );
    expect(tester.widget<Text>(_key('warehouse-store-value')).data, '—');
    await tester.tap(_key('warehouse-show-out-of-stock'));
    await tester.pumpAndSettle();
    expect(_key('warehouse-product-zero-feed'), findsOneWidget);
    expect(_key('warehouse-product-archived'), findsOneWidget);
    for (final category in inventoryCategories) {
      expect(
        tester.widget<Text>(_key('warehouse-category-total-$category')).data,
        '—',
      );
    }
    expect(repository.archiveWrites, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('zero stock purchase details have no archive or restore action', (
    tester,
  ) async {
    final repository = _WarehouseRepository();
    await _pump(tester, repository);
    await tester.tap(_key('warehouse-show-out-of-stock'));
    await tester.pumpAndSettle();
    for (final id in ['zero-feed', 'archived']) {
      await _showRow(tester, id);
      await tester.tap(_key('warehouse-product-$id'));
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-purchases-sheet'), findsOneWidget);
      expect(find.text('Archive product'), findsNothing);
      expect(find.text('Restore product'), findsNothing);
      await tester.tap(_key('warehouse-product-purchases-close'));
      await tester.pumpAndSettle();
      _expectCategories();
    }
    expect(repository.archiveWrites, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('permissions can retry without affecting stock visibility', (
    tester,
  ) async {
    var attempts = 0;
    await _pump(
      tester,
      _WarehouseRepository(),
      loadAccess: () async {
        attempts++;
        if (attempts == 1) {
          throw const FormatException('Permissions unavailable.');
        }
        return const StoreAccess(canAdd: true, canRemove: true);
      },
    );
    expect(tester.widget<Text>(_key('warehouse-store-value')).data, '—');
    expect(_key('warehouse-product-feed'), findsOneWidget);
    await tester.tap(_key('warehouse-retry-access'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(_key('warehouse-retry-access'), findsNothing);
    expect(tester.widget<Text>(_key('warehouse-store-value')).data, '₹72,480');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pending permission lookup leaves stock available', (
    tester,
  ) async {
    final access = Completer<StoreAccess>();
    await _pump(
      tester,
      _WarehouseRepository(),
      loadAccess: () => access.future,
    );
    expect(find.text('Loading Store permissions…'), findsOneWidget);
    expect(_key('warehouse-product-feed'), findsOneWidget);
    access.complete(const StoreAccess(canAdd: true, canRemove: true));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(_key('warehouse-store-value')).data, '₹72,480');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'category shortcuts clear stale searches and retain the visibility choice',
    (tester) async {
      await _pump(
        tester,
        _WarehouseRepository(),
        home: const InventoryScreen(),
      );
      await _openCategory(tester, 'Minerals');
      await _scrollToCategory(tester, 'All');
      await tester.enterText(_key('inventory-search'), 'calcium');
      await tester.pumpAndSettle();
      await tester.tap(_key('warehouse-show-out-of-stock'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _openCategory(tester, 'Feed');
      expect(
        tester.widget<TextField>(_key('inventory-search')).controller!.text,
        isEmpty,
      );
      expect(
        tester
            .widget<InventoryStockView>(find.byType(InventoryStockView))
            .showOutOfStock,
        isTrue,
      );
      expect(_key('warehouse-product-feed'), findsOneWidget);
      expect(_key('warehouse-product-archived'), findsNothing);
      expect(_key('warehouse-product-zero-feed'), findsOneWidget);
      _expectCategories(category: 'Feed');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('compact visibility control toggles once by touch and keyboard', (
    tester,
  ) async {
    await _pump(tester, _WarehouseRepository());
    expect(
      tester
          .widget<InventoryStockView>(find.byType(InventoryStockView))
          .showOutOfStock,
      isFalse,
    );
    await tester.tap(_key('warehouse-stock-visibility-control'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<InventoryStockView>(find.byType(InventoryStockView))
          .showOutOfStock,
      isTrue,
    );
    expect(_key('warehouse-product-zero-feed'), findsOneWidget);
    await tester.tap(_key('warehouse-show-out-of-stock'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<InventoryStockView>(find.byType(InventoryStockView))
          .showOutOfStock,
      isFalse,
    );
    expect(_key('warehouse-product-zero-feed'), findsNothing);
    Focus.of(tester.element(find.text('Show out of stock'))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_key('warehouse-product-zero-feed'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_key('warehouse-product-zero-feed'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('visibility switch exposes its label and toggled state', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await _pump(tester, _WarehouseRepository());
      expect(find.bySemanticsLabel('Show out of stock'), findsOneWidget);
      final node = tester.getSemantics(
        find.bySemanticsLabel('Show out of stock'),
      );
      expect(node.flagsCollection.isToggled, ui.Tristate.isFalse);
      await tester.tap(_key('warehouse-show-out-of-stock'));
      await tester.pumpAndSettle();
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Show out of stock'))
            .flagsCollection
            .isToggled,
        ui.Tristate.isTrue,
      );
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  for (final (width, height, scale) in [
    (320.0, 844.0, 1.5),
    (390.0, 844.0, 2.0),
    (844.0, 390.0, 1.0),
    (768.0, 1024.0, 1.0),
    (1024.0, 768.0, 1.3),
  ]) {
    testWidgets('unified stock works at $width by $height with $scale text', (
      tester,
    ) async {
      await _pump(
        tester,
        _WarehouseRepository(),
        width: width,
        height: height,
        scale: scale,
        reducedMotion: true,
      );
      await _scrollToCategory(tester, 'Minerals');
      expect(_key('warehouse-show-out-of-stock').hitTestable(), findsOneWidget);
      await tester.tap(_key('warehouse-show-out-of-stock'));
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-archived'), findsOneWidget);
      _expectCategories();
      expect(
        find.widgetWithText(FilledButton, 'Add a Store Record').hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  if (Platform.environment['BLUETRACE_CAPTURE_UNIFIED_WAREHOUSE'] == '1') {
    testWidgets('capture the unified warehouse implementation', (tester) async {
      await tester.runAsync(() async {
        final font = FontLoader('Noto Sans');
        for (final path in [
          '/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf',
          '/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf',
        ]) {
          font.addFont(
            Future.value(ByteData.sublistView(await File(path).readAsBytes())),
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
      final rows = [
        _row(
          'feed',
          'Avanti Feed 3',
          'Feed',
          1200,
          weight: 25,
          pack: 'bags',
          brand: 'Avanti',
          code: '3',
          value: 72000,
        ),
        _row(
          'cp',
          'CP Feed 7703-S',
          'Feed',
          400,
          weight: 25,
          pack: 'bags',
          brand: 'CP',
          code: '7703-S',
          value: 24000,
        ),
        _row(
          'zero-feed',
          'Avanti Feed 2',
          'Feed',
          0,
          weight: 25,
          pack: 'bags',
          brand: 'Avanti',
          code: '2',
        ),
        _row(
          'bact',
          'avanti bact',
          'Probiotics',
          15,
          weight: 1,
          pack: 'packets',
          value: 2250,
        ),
        _row(
          'probiotic',
          'pond probiotic',
          'Probiotics',
          8,
          weight: 1,
          pack: 'packets',
          value: 1600,
        ),
        _row(
          'mineral',
          'mineral mix',
          'Minerals',
          80,
          weight: 25,
          pack: 'bags',
          value: 4000,
        ),
        _row(
          'calcium',
          'calcium blend',
          'Minerals',
          50,
          weight: 25,
          pack: 'bags',
          value: 2750,
        ),
        _row(
          'archived',
          'old calcium mix',
          'Minerals',
          0,
          weight: 25,
          pack: 'bags',
          archived: true,
        ),
        _row(
          'chemical',
          'pond disinfectant',
          'Chemicals',
          20,
          unit: 'L',
          weight: 5,
          pack: 'bottles',
          value: 3000,
        ),
        _row(
          'vitamin',
          'vitamin mix',
          'Supplements',
          5,
          weight: 1,
          pack: 'packets',
          value: 1250,
        ),
      ];
      final boundary = GlobalKey();
      await _pump(tester, _WarehouseRepository(rows), boundary: boundary);
      Future<void> capture(String name) async => tester.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await render.toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        final directory = Directory(
          Platform.environment['BLUETRACE_WAREHOUSE_CAPTURE_DIR'] ??
              '../../preview/warehouse-approved-design-implemented',
        )..createSync(recursive: true);
        await File(
          '${directory.path}/$name.png',
        ).writeAsBytes(png!.buffer.asUint8List());
        image.dispose();
      });
      await capture('warehouse-stock');
      await _scrollToCategory(tester, 'Chemicals');
      await capture('chemical-packages');
      await _scrollToCategory(tester, 'Minerals');
      await capture('minerals-section');
      final scrollPosition = tester.state<ScrollableState>(_list).position;
      final beforeVisibilityChange = scrollPosition.pixels;
      await tester.tap(_key('warehouse-show-out-of-stock'));
      await tester.pumpAndSettle();
      expect(scrollPosition.pixels, closeTo(beforeVisibilityChange, .01));
      await capture('minerals-with-out-of-stock');
      await _scrollToCategory(tester, 'All');
      await capture('show-out-of-stock');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await _pump(
        tester,
        _WarehouseRepository(rows),
        boundary: boundary,
        home: const InventoryScreen(),
      );
      await capture('store-home');
      for (final (name, width, height, scale) in [
        ('phone-compact-large-text', 320.0, 844.0, 1.5),
        ('phone-largest-text', 390.0, 844.0, 2.0),
        ('tablet', 768.0, 1024.0, 1.0),
        ('phone-landscape', 844.0, 390.0, 1.0),
      ]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await _pump(
          tester,
          _WarehouseRepository(rows),
          boundary: boundary,
          width: width,
          height: height,
          scale: scale,
          reducedMotion: true,
        );
        await capture(name);
        expect(tester.takeException(), isNull);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
