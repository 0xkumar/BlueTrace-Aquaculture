import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'dart:async';
import 'dart:convert';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/local_store_brands_repository.dart';
import 'package:aqualedger_mobile/core/data/local_treatment_products_repository.dart';
import 'package:aqualedger_mobile/core/data/session_provider.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_feed_catalog.dart';
import 'package:aqualedger_mobile/core/domain/store_edit_entry.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show applicationCatalogProvider;
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/store_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'record_form_test_support.dart';

Finder storeDrop(String prefix) => find.byWidgetPredicate(
  (w) =>
      w is AquaDropdownFormField<String> &&
      (w.key as ValueKey?)?.value.toString().startsWith(prefix) == true,
);
Future<void> revealStore(WidgetTester t, Finder f, {double delta = 180}) async {
  if (f.evaluate().isNotEmpty) {
    await t.ensureVisible(f);
  } else {
    await t.scrollUntilVisible(
      f,
      delta,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last,
    );
  }
  await t.pumpAndSettle();
}

Future<void> chooseStore(WidgetTester t, String prefix, String value) async {
  final f = storeDrop(prefix);
  await revealStore(t, f, delta: prefix == 'store-brand-' ? -180 : 180);
  await t.tap(f);
  await t.pumpAndSettle();
  await t.tap(find.text(value).last);
  await t.pumpAndSettle();
}

Future<void> chooseStoreCategory(WidgetTester t, String category) async {
  final dropdown = storeDrop('store-category-');
  await revealStore(t, dropdown, delta: -180);
  await t.tap(dropdown);
  await t.pumpAndSettle();
  final option = find.text(category).last;
  await t.ensureVisible(option);
  await t.pumpAndSettle();
  await t.tap(option);
  await t.pumpAndSettle();
  await revealStore(
    t,
    find.byKey(
      ValueKey(
        category == 'PL Purchase' ? 'store-pl-date' : 'store-date-$category',
      ),
    ),
    delta: -180,
  );
  final date = find.byKey(
    ValueKey(
      category == 'PL Purchase' ? 'store-pl-date' : 'store-date-$category',
    ),
  );
  Scrollable.of(t.element(date)).position.jumpTo(0);
  await t.pumpAndSettle();
}

Future<void> pumpStoreManage(
  WidgetTester t,
  InventoryRepository repo, {
  String? category = 'Feed',
  double width = 390,
  double scale = 1,
  GlobalKey? boundary,
  Future<List<ApplicationCatalogInfo>> Function()? catalog,
  Future<List<String>> Function()? savedTreatmentProducts,
  bool settle = true,
  StoreEditEntry? editingEntry,
  StorePlRepository? pl,
}) async {
  t.view.physicalSize = Size(width, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        inventoryRepositoryProvider.overrideWithValue(repo),
        if (pl != null) storePlRepositoryProvider.overrideWithValue(pl),
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        applicationCatalogProvider.overrideWith(
          (ref) => catalog?.call() ?? Future.value(<ApplicationCatalogInfo>[]),
        ),
        localTreatmentProductsProvider.overrideWith(
          (ref) => savedTreatmentProducts?.call() ?? Future.value(<String>[]),
        ),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                child: const Text('Open Store record'),
                onPressed: () => Navigator.push(
                  c,
                  MaterialPageRoute(
                    builder: (_) => editingEntry != null
                        ? StoreEntryEditScreen(
                            farm: const FarmChoice('farm', 'Blue Farm'),
                            entry: editingEntry,
                          )
                        : const InventoryManageItemScreen(
                            farm: FarmChoice('farm', 'Blue Farm'),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('Open Store record'));
  if (settle) {
    await t.pumpAndSettle();
  } else {
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.pump();
  }
  if (editingEntry == null && category != null) {
    // This helper opens direct entry, then simulates the user's selection.
    // Category-prefilled navigation is covered by store_category_navigation_test.
    await chooseStoreCategory(t, category);
  }
}

Finder customStoreFeedNumber() => find.byWidgetPredicate(
  (widget) =>
      widget is TextFormField &&
      (widget.key as ValueKey?)?.value.toString().startsWith(
            'store-custom-feed-number-',
          ) ==
          true,
);

String storeInputText(WidgetTester t, Finder field) => t
    .widget<TextField>(
      find.descendant(of: field, matching: find.byType(TextField)),
    )
    .controller!
    .text;

Future<void> typeStoreField(WidgetTester t, Finder field, String value) async {
  await t.ensureVisible(field);
  await t.pump();
  await t.enterText(field, value);
  await t.pump();
}

Future<void> seedNamedStoreProduct(
  InventoryRepository repo,
  String category,
  String name, {
  String farm = 'farm',
}) => repo.purchase(
  InventoryPurchase(
    farmId: farm,
    category: category,
    name: name,
    quantity: 2,
    unit: 'kg',
    packageWeight: ['Probiotics', 'Minerals'].contains(category) ? .5 : null,
    packageUnit: category == 'Minerals'
        ? 'bags'
        : category == 'Probiotics'
        ? 'packets'
        : null,
    price: 10,
  ),
  '$farm-$category-$name',
);

class PendingStoreStockRepository extends InventoryRepository {
  PendingStoreStockRepository() : super(demo: true);
  var pending = Completer<List<InventoryItem>>();
  int stockCalls = 0;
  @override
  Future<List<InventoryItem>> stock(String farm) {
    stockCalls++;
    return pending.future;
  }
}

void main() {
  setUp(seedRecordPond);
  for (final chosen in ['Probiotics', 'Feed', 'Minerals']) {
    testWidgets(
      'new record requires explicit $chosen selection before saving',
      (t) async {
        final repo = InventoryRepository(demo: true);
        await pumpStoreManage(t, repo, category: null);
        expect(
          t.state<FormFieldState<String>>(storeDrop('store-category-')).value,
          isNull,
        );
        expect(storeDrop('store-brand-'), findsNothing);
        final product = find.byKey(const ValueKey('inventory-name'));
        await typeStoreField(t, product, 'Preview Draft');
        await chooseStore(t, 'Product Package Type-', 'Packet');
        await chooseStore(t, 'Enter in-', 'Kgs');
        await typeStoreField(
          t,
          find.byKey(const ValueKey('inventory-weight')),
          '1',
        );
        await typeStoreField(
          t,
          find.byKey(const ValueKey('inventory-quantity')),
          '2',
        );
        await typeStoreField(
          t,
          find.byKey(const ValueKey('inventory-price')),
          '10',
        );
        // The selector is above the scrolled-away fields. Saving must still
        // reject an unselected category and bring the validation into view.
        await t.tap(find.widgetWithText(FilledButton, 'Add To Store'));
        await t.pumpAndSettle();
        expect(await repo.stockHistory('farm'), isEmpty);
        expect(find.text('Select a category'), findsOneWidget);
        expect(storeDrop('store-category-').hitTestable(), findsOneWidget);
        await chooseStoreCategory(t, chosen);
        expect(
          t.state<FormFieldState<String>>(storeDrop('store-category-')).value,
          chosen,
        );
        expect(find.text('Select a category'), findsNothing);
        if (chosen == 'Probiotics') {
          await revealStore(t, product);
          expect(storeInputText(t, product), 'Preview Draft');
          await t.tap(find.widgetWithText(FilledButton, 'Add To Store'));
          await t.pumpAndSettle();
          expect((await repo.stockHistory('farm')).single.category, chosen);
        } else {
          expect(
            storeDrop('store-brand-'),
            chosen == 'Feed' ? findsOneWidget : findsNothing,
          );
        }
        expect(t.takeException(), isNull);
      },
    );
  }
  for (final initial in ['Probiotics', 'Feed', 'PL Purchase']) {
    testWidgets('$initial category selector matches fields after returning', (
      t,
    ) async {
      await pumpStoreManage(
        t,
        InventoryRepository(demo: true),
        category: initial,
      );
      for (final category in [
        initial,
        'Feed',
        'Probiotics',
        'Feed',
        'Probiotics',
        'Other',
        'PL Purchase',
        ...storeRecordCategories,
        initial,
      ]) {
        await chooseStoreCategory(t, category);
        final selector = storeDrop('store-category-');
        expect(t.state<FormFieldState<String>>(selector).value, category);
        final button = find.descendant(
          of: selector,
          matching: find.byType(AquaDropdownButton<String>),
        );
        expect(t.widget<AquaDropdownButton<String>>(button).value, category);
        expect(
          storeDrop('store-brand-'),
          category == 'Feed' ? findsOneWidget : findsNothing,
        );
        if (category != 'Feed' && category != 'PL Purchase') {
          await revealStore(t, storeDrop('Product Package Type-'));
          expect(storeDrop('Product Package Type-'), findsOneWidget);
        }
        expect(t.takeException(), isNull);
      }
    });
  }
  testWidgets(
    'category round trips keep drafts and save to the shown category',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await pumpStoreManage(t, repo, category: 'Probiotics');
      final product = find.byKey(const ValueKey('inventory-name'));
      await typeStoreField(t, product, 'Draft Probiotic');
      await chooseStore(t, 'Product Package Type-', 'Packet');
      await chooseStore(t, 'Enter in-', 'Kgs');
      await typeStoreField(
        t,
        find.byKey(const ValueKey('inventory-weight')),
        '0.5',
      );
      await typeStoreField(
        t,
        find.byKey(const ValueKey('inventory-quantity')),
        '2',
      );
      await typeStoreField(
        t,
        find.byKey(const ValueKey('inventory-price')),
        '10',
      );
      await chooseStoreCategory(t, 'Feed');
      await chooseStore(t, 'store-brand-', 'CP');
      await chooseStoreCategory(t, 'Probiotics');
      await revealStore(t, product);
      expect(storeInputText(t, product), 'Draft Probiotic');
      await chooseStoreCategory(t, 'Feed');
      expect(
        t
            .widget<AquaDropdownFormField<String>>(storeDrop('store-brand-'))
            .initialValue,
        'CP',
      );
      await chooseStoreCategory(t, 'Probiotics');
      expect(
        t.state<FormFieldState<String>>(storeDrop('store-category-')).value,
        'Probiotics',
      );
      await t.tap(find.widgetWithText(FilledButton, 'Add To Store'));
      await t.pumpAndSettle();
      final saved = (await repo.stockHistory('farm')).single;
      expect(saved.category, 'Probiotics');
      expect(saved.name, 'Draft Probiotic');
      expect(saved.quantity, 1);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Store and pond records use the same compact controls', (
    t,
  ) async {
    await pumpRecordForm(t);
    final feedDateHeight = t
        .getSize(find.byKey(const ValueKey('feed-date')))
        .height;
    final feedQuantityHeight = t.getSize(recordQuantity()).height;
    final feedQuantityStyle = t.widget<TextField>(recordQuantity()).style;
    final feedProduct = find.byType(AquaDropdownFormField<String>);
    final feedProductHeight = t.getSize(feedProduct).height;
    final feedProductStyle = t
        .widget<AquaDropdownButton<String>>(
          find.descendant(
            of: feedProduct,
            matching: find.byType(AquaDropdownButton<String>),
          ),
        )
        .style;
    final feedSaveHeight = t
        .getSize(find.byKey(const ValueKey('save-feed')))
        .height;
    final feedLabelStyle = t
        .widget<Text>(find.text('Feed Product'))
        .textSpan!
        .style;
    await t.pumpWidget(const SizedBox());
    await pumpStoreManage(t, InventoryRepository(demo: true));
    final brand = storeDrop('store-brand-');
    expect(
      t.widget<Text>(find.text('Feed Company/Brand')).style,
      feedLabelStyle,
    );
    expect(
      t
          .widget<AquaDropdownButton<String>>(
            find.descendant(
              of: brand,
              matching: find.byType(AquaDropdownButton<String>),
            ),
          )
          .style,
      feedProductStyle,
    );
    expect(t.getSize(brand).height, feedProductHeight);
    expect(
      t.getSize(find.byKey(const ValueKey('store-date-Feed'))).height,
      feedDateHeight,
    );
    expect(find.text('Add a Store Record'), findsOneWidget);
    expect(find.text('Manage Item'), findsNothing);
    expect(find.byKey(const ValueKey('store-mode-true')), findsNothing);
    expect(find.byKey(const ValueKey('edit-store-entries')), findsNothing);
    final quantity = find.byKey(const ValueKey('inventory-quantity'));
    await revealStore(t, quantity);
    final textField = find.descendant(
      of: quantity,
      matching: find.byType(TextField),
    );
    expect(t.widget<TextField>(textField).style, feedQuantityStyle);
    expect(t.getSize(textField).height, feedQuantityHeight);
    expect(
      t.getSize(find.widgetWithText(FilledButton, 'Add To Store')).height,
      feedSaveHeight,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('stock loading never delays additions', (t) async {
    final repo = PendingStoreStockRepository();
    await pumpStoreManage(t, repo);
    expect(repo.stockCalls, 0);
    expect(storeDrop('store-brand-'), findsOneWidget);
    final quantity = find.byKey(const ValueKey('inventory-quantity'));
    await revealStore(t, quantity);
    await t.enterText(quantity, '2');
    expect(repo.stockCalls, 0);
    expect(find.byKey(const ValueKey('store-mode-true')), findsNothing);
    expect(t.takeException(), isNull);
  });
  test('all four company mappings preserve their exact product codes', () {
    expect(feedNumbersFor('Avanthi'), [
      '1',
      '2',
      '3',
      '3SP',
      '3P',
      '3S',
      '3M',
      '3L',
    ]);
    expect(feedNumbersFor('CP'), [
      '7701',
      '7702',
      '7703',
      '7703-S',
      '7703-P',
      '7704-S',
      '7704',
    ]);
    expect(feedNumbersFor('Sandhya'), [
      'Starter 1',
      'Starter 2',
      'Starter 3',
      'Grower 1',
      'Grower 2',
      'Grower 3',
      'Finisher',
    ]);
    expect(feedNumbersFor('Devi'), [
      '1C',
      '2C',
      '2P',
      '3SP',
      '3MP',
      '3P',
      '4S',
      '4',
    ]);
    expect(canonicalStoreBrand(' avanthi '), 'Avanti');
  });
  test(
    'local brands persist per account without changing the feed-product list',
    () async {
      final a = ProviderContainer(
        overrides: [authUserIdProvider.overrideWithValue('A')],
      );
      addTearDown(a.dispose);
      final b = ProviderContainer(
        overrides: [authUserIdProvider.overrideWithValue('B')],
      );
      addTearDown(b.dispose);
      final repo = a.read(localStoreBrandsRepositoryProvider);
      await repo.add('  Farm  Feed ');
      await repo.add('farm feed');
      expect(await repo.products(), ['Farm Feed']);
      expect(
        await b.read(localStoreBrandsRepositoryProvider).products(),
        isEmpty,
      );
    },
  );
  test(
    'text feed codes, selected dates and FIFO usage survive stock changes',
    () async {
      final repo = InventoryRepository(demo: true), pond = testRecordPond();
      final date = DateUtils.dateOnly(DateTime.now()),
          previous = date.subtract(const Duration(days: 1));
      final purchase = InventoryPurchase(
        farmId: 'farm',
        category: 'Feed',
        name: 'CP',
        brand: 'CP',
        feedCode: '7703-S',
        recordDate: previous,
        quantity: 2,
        unit: 'bags',
        packageWeight: 25,
        packageUnit: 'bags',
        price: 1000,
      );
      await repo.purchase(purchase, 'coded');
      await repo.purchase(purchase, 'coded');
      var stock = (await repo.stock('farm')).single;
      expect(stock.feedCode, '7703-S');
      expect(stock.total, 50);
      expect((await repo.stockHistory('farm')).single.recordDate, previous);
      await repo.saveFeed(
        pond: pond,
        date: date,
        productId: stock.feedProductId,
        inventoryProductId: stock.id,
        sessions: [10, null, null, null],
        total: 10,
        feedingTime: '08:00',
        notes: '',
      );
      expect((await repo.stock('farm')).single.remaining, 40);
      await repo.removeStock(
        farmId: 'farm',
        productId: stock.id,
        quantity: 1,
        unit: 'bags',
        request: 'remove',
        recordDate: date,
      );
      await repo.removeStock(
        farmId: 'farm',
        productId: stock.id,
        quantity: 1,
        unit: 'bags',
        request: 'remove',
        recordDate: date,
      );
      expect((await repo.stock('farm')).single.remaining, 15);
      await expectLater(
        repo.removeStock(
          farmId: 'farm',
          productId: stock.id,
          quantity: 1,
          unit: 'bags',
          request: 'remove',
          recordDate: previous,
        ),
        throwsFormatException,
      );
      final state = jsonDecode(
        (await SharedPreferences.getInstance()).getString(
          InventoryRepository.demoKey,
        )!,
      );
      expect(state['removals'].single['record_date'], seedDate(date));
    },
  );
  test(
    'legacy numeric stock is reused and manual company codes create distinct stock',
    () async {
      final repo = InventoryRepository(demo: true);
      InventoryPurchase purchase({String? code, DateTime? date}) =>
          InventoryPurchase(
            farmId: 'farm',
            category: 'Feed',
            name: 'Avanti',
            brand: 'Avanti',
            feedNumber: code == null || code == '2' ? 2 : null,
            feedCode: code,
            recordDate: date,
            quantity: 2,
            unit: 'bags',
            packageWeight: 25,
            packageUnit: 'bags',
            price: 1000,
          );
      await repo.purchase(purchase(), 'old');
      await repo.purchase(purchase(code: '2', date: DateTime.now()), 'new');
      expect((await repo.stock('farm')).single.remaining, 100);
      await repo.purchase(
        purchase(code: '7701', date: DateTime.now()),
        'manual',
      );
      expect(
        (await repo.stock('farm')).map((p) => p.feedCode),
        contains('7701'),
      );
    },
  );
  testWidgets('category dropdown follows Date and opens matching forms', (
    t,
  ) async {
    await pumpStoreManage(t, InventoryRepository(demo: true));
    expect(
      t
          .widget<AquaDropdownFormField<String>>(storeDrop('store-category-'))
          .items
          .map((item) => item.value),
      storeRecordCategories,
    );
    expect(find.byType(TabBar), findsNothing);
    expect(find.byType(TabBarView), findsNothing);
    expect(find.text('Category'), findsNothing);
    expect(find.text('Manage Item'), findsNothing);
    expect(find.byKey(const ValueKey('store-mode-false')), findsNothing);
    expect(find.byKey(const ValueKey('store-mode-true')), findsNothing);
    expect(
      t.getTopLeft(find.text('Date')).dy,
      lessThan(t.getTopLeft(find.text('Select Category')).dy),
    );
    expect(
      t.getTopLeft(find.text('Select Category')).dy,
      lessThan(t.getTopLeft(find.text('Add New Product')).dy),
    );
    for (final (brand, first) in [
      ('CP', '7701'),
      ('Sandhya', 'Starter 1'),
      ('Devi', '1C'),
      ('Avanthi', '1'),
    ]) {
      await chooseStore(t, 'store-brand-', brand);
      await chooseStore(t, 'Feed number-', first);
    }
    await chooseStoreCategory(t, 'PL Purchase');
    expect(find.byKey(const ValueKey('store-pl-date')), findsOneWidget);
    expect(find.byKey(const ValueKey('store-pl-purchased')), findsOneWidget);
    expect(find.byKey(const ValueKey('store-pl-save')), findsOneWidget);
    expect(
      find.text('PL Purchase details will be available here.'),
      findsNothing,
    );
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'manual brand entry is inline, focused and starts blank for each manual selection',
    (t) async {
      await pumpStoreManage(t, InventoryRepository(demo: true));
      await chooseStore(t, 'store-brand-', 'Enter Manually');
      final manual = find.byKey(const ValueKey('store-manual-brand'));
      expect(manual, findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Add brand'), findsNothing);
      expect(storeInputText(t, manual), isEmpty);
      expect(
        t
            .widget<EditableText>(
              find.descendant(of: manual, matching: find.byType(EditableText)),
            )
            .focusNode
            .hasFocus,
        isTrue,
      );
      await t.enterText(manual, 'My Feed');
      expect(customStoreFeedNumber(), findsOneWidget);
      expect(storeInputText(t, customStoreFeedNumber()), isEmpty);
      await t.tap(find.byTooltip('Choose from list'));
      await t.pumpAndSettle();
      expect(
        t
            .widget<AquaDropdownFormField<String>>(storeDrop('store-brand-'))
            .initialValue,
        isNull,
      );
      await chooseStore(t, 'store-brand-', 'Enter Manually');
      expect(storeInputText(t, manual), isEmpty);
      await t.tap(find.byTooltip('Choose from list'));
      await t.pumpAndSettle();
      await chooseStore(t, 'store-brand-', 'CP');
      await chooseStore(t, 'Feed number-', '7703-S');
      await chooseStore(t, 'store-brand-', 'Enter Manually');
      expect(storeInputText(t, manual), isEmpty);
      await t.enterText(manual, ' avanthi ');
      await t.pumpAndSettle();
      expect(customStoreFeedNumber(), findsNothing);
      await chooseStore(t, 'Feed number-', '3SP');
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'a purchased inline brand is remembered and preserves its custom feed code',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await pumpStoreManage(t, repo);
      await chooseStore(t, 'store-brand-', 'Enter Manually');
      await t.enterText(
        find.byKey(const ValueKey('store-manual-brand')),
        '  My   Feed  ',
      );
      await t.pump();
      await typeStoreField(t, customStoreFeedNumber(), 'C7');
      await typeStoreField(
        t,
        find.byKey(const ValueKey('inventory-quantity')),
        '2',
      );
      final bag = find.byType(AquaDropdownFormField<double>);
      await revealStore(t, bag);
      await t.tap(bag);
      await t.pumpAndSettle();
      await t.tap(find.text('25').last);
      await t.pumpAndSettle();
      await typeStoreField(
        t,
        find.byKey(const ValueKey('inventory-price')),
        '1000',
      );
      await t.tap(find.widgetWithText(FilledButton, 'Add To Store'));
      await t.pumpAndSettle();
      final item = (await repo.stock('farm')).single;
      expect(item.data['brand'], 'My Feed');
      expect(item.feedCode, 'C7');
      expect(item.total, 50);
      await t.tap(find.text('Open Store record'));
      await t.pumpAndSettle();
      await chooseStoreCategory(t, 'Feed');
      await t.tap(storeDrop('store-brand-'));
      await t.pumpAndSettle();
      expect(find.text('My Feed'), findsOneWidget);
      expect(find.text('Local brand'), findsNothing);
      expect(find.text('Enter Manually'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('blank inline brands cannot submit a purchase', (t) async {
    final repo = InventoryRepository(demo: true);
    await pumpStoreManage(t, repo);
    await chooseStore(t, 'store-brand-', 'Avanthi');
    await chooseStore(t, 'Feed number-', '2');
    final bag = find.byType(AquaDropdownFormField<double>);
    await revealStore(t, bag);
    await t.tap(bag);
    await t.pumpAndSettle();
    await t.tap(find.text('25').last);
    await t.pumpAndSettle();
    await typeStoreField(
      t,
      find.byKey(const ValueKey('inventory-quantity')),
      '2',
    );
    await typeStoreField(
      t,
      find.byKey(const ValueKey('inventory-price')),
      '1000',
    );
    await chooseStore(t, 'store-brand-', 'Enter Manually');
    await t.tap(find.widgetWithText(FilledButton, 'Add To Store'));
    await t.pumpAndSettle();
    final manual = find.byKey(const ValueKey('store-manual-brand'));
    expect(t.state<FormFieldState<String>>(manual).hasError, isTrue);
    expect(await repo.stock('farm'), isEmpty);
    expect(t.takeException(), isNull);
  });

  for (final category in inventoryCategories.where(
    (value) => value != 'Feed',
  )) {
    testWidgets(
      '$category product suggestions fill saved packaging and allow correction',
      (t) async {
        final repo = InventoryRepository(demo: true);
        await seedNamedStoreProduct(repo, category, 'Needle Product');
        await seedNamedStoreProduct(
          repo,
          category == 'Chemicals' ? 'Other' : 'Chemicals',
          'Needle Wrong Category',
        );
        await seedNamedStoreProduct(
          repo,
          category,
          'Needle Other Farm',
          farm: 'other-farm',
        );
        await pumpStoreManage(
          t,
          repo,
          category: category,
          catalog: () async => const [
            ApplicationCatalogInfo(
              id: 'catalog',
              name: 'Needle Catalog',
              defaultUnit: 'L',
            ),
            ApplicationCatalogInfo(
              id: 'unrelated',
              name: 'Unrelated Product',
              defaultUnit: 'kg',
            ),
          ],
          savedTreatmentProducts: () async => ['Needle Saved'],
        );
        final quantity = find.byKey(const ValueKey('inventory-quantity'));
        final weight = find.byKey(const ValueKey('inventory-weight'));
        await typeStoreField(t, quantity, '3.5');
        const packaged = true;
        if (packaged) {
          await chooseStore(
            t,
            'Product Package Type-',
            category == 'Minerals' ? 'Bag' : 'Packet',
          );
          await chooseStore(t, 'Enter in-', 'Kgs');
        }
        if (packaged) await typeStoreField(t, weight, '0.25');
        final product = find.byKey(const ValueKey('inventory-name'));
        await typeStoreField(t, product, 'needle');
        await t.pumpAndSettle();
        expect(find.textContaining('Needle Product ·'), findsOneWidget);
        expect(find.text('Needle Catalog'), findsNothing);
        expect(find.text('Needle Saved'), findsNothing);
        expect(find.textContaining('Needle Wrong Category'), findsNothing);
        expect(find.text('Needle Other Farm'), findsNothing);
        expect(find.text('Unrelated Product'), findsNothing);
        expect(storeInputText(t, quantity), '3.5');
        if (packaged) expect(storeInputText(t, weight), '0.25');
        final unit = storeDrop('Enter in-');
        expect(
          t.widget<AquaDropdownFormField<String>>(unit).initialValue,
          'kg',
        );
        await typeStoreField(t, product, ' nEeDlE   pRoD ');
        await t.pumpAndSettle();
        expect(find.textContaining('Needle Product ·'), findsOneWidget);
        expect(find.text('Needle Catalog'), findsNothing);
        expect(find.text('Needle Saved'), findsNothing);
        await t.tap(find.textContaining('Needle Product ·'));
        await t.pumpAndSettle();
        expect(storeDrop('store-existing-product-$category-'), findsOneWidget);
        expect(storeInputText(t, quantity), isEmpty);
        final savedPackage = ['Probiotics', 'Minerals'].contains(category);
        if (savedPackage) {
          expect(storeInputText(t, weight), '0.5');
          expect(t.widget<TextFormField>(weight).enabled, isTrue);
          expect(
            t
                .widget<AquaDropdownFormField<String>>(
                  storeDrop('Product Package Type-'),
                )
                .onChanged,
            isNotNull,
          );
        }
        expect(
          t
              .widget<AquaDropdownFormField<String>>(storeDrop('Enter in-'))
              .onChanged,
          isNotNull,
        );
        await typeStoreField(t, quantity, '3.5');
        await typeStoreField(
          t,
          find.byKey(const ValueKey('inventory-price')),
          '75',
        );
        await t.tap(find.widgetWithText(FilledButton, 'Add To Store'));
        await t.pumpAndSettle();
        final stock = await repo.stock('farm');
        final added = stock.singleWhere(
          (item) =>
              item.category == category &&
              item.name == 'Needle Product' &&
              item.packageWeight == (savedPackage ? .5 : null),
        );
        expect(added.unit, 'kg');
        expect(added.total, savedPackage ? 3.75 : 5.5);
        expect(t.takeException(), isNull);
      },
    );
  }

  for (final failed in [false, true]) {
    testWidgets(
      'exact variants save even when suggestions are ${failed ? 'unavailable' : 'loading'}',
      (t) async {
        final repo = PendingStoreStockRepository();
        final catalog = Completer<List<ApplicationCatalogInfo>>();
        final saved = Completer<List<String>>();
        await pumpStoreManage(
          t,
          repo,
          category: 'Chemicals',
          catalog: () => catalog.future,
          savedTreatmentProducts: () => saved.future,
          settle: false,
        );
        expect(repo.stockCalls, 0);
        final product = find.byKey(const ValueKey('inventory-name'));
        await typeStoreField(t, product, 'Entirely New Product');
        await t.pump(const Duration(milliseconds: 50));
        expect(repo.stockCalls, 1);
        if (failed) {
          catalog.complete([]);
          saved.complete([]);
          repo.pending.completeError(StateError('Stock unavailable'));
          await t.pump();
          await t.pump();
        }
        await chooseStore(t, 'Product Package Type-', 'Bottle');
        await chooseStore(t, 'Enter in-', 'Kgs');
        await typeStoreField(
          t,
          find.byKey(const ValueKey('inventory-weight')),
          '1',
        );
        await typeStoreField(
          t,
          find.byKey(const ValueKey('inventory-quantity')),
          '3',
        );
        await typeStoreField(
          t,
          find.byKey(const ValueKey('inventory-price')),
          '50',
        );
        final submit = find.widgetWithText(FilledButton, 'Add To Store');
        expect(t.widget<FilledButton>(submit).onPressed, isNotNull);
        await t.tap(submit);
        for (var tick = 0; tick < 8; tick++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(InventoryManageItemScreen), findsNothing);
        if (!failed) {
          catalog.complete([]);
          saved.complete([]);
          repo.pending.complete([]);
        }
        await t.pumpAndSettle();
        expect(find.byType(InventoryManageItemScreen), findsNothing);
        final stock = await InventoryRepository(demo: true).stock('farm');
        expect(stock.single.name, 'Entirely New Product');
        expect(stock.single.category, 'Chemicals');
        expect(stock.single.total, 3);
        expect(t.takeException(), isNull);
      },
    );
  }
  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.4)]) {
    testWidgets(
      'compact fields fit every category at $width and text scale $scale',
      (t) async {
        await pumpStoreManage(
          t,
          InventoryRepository(demo: true),
          width: width,
          scale: scale,
        );
        for (final category in storeRecordCategories.where(
          (c) => c != 'PL Purchase',
        )) {
          await chooseStoreCategory(t, category);
          final date = find.byKey(ValueKey('store-date-$category'));
          expect(date, findsOneWidget);
          final quantity = find.descendant(
            of: find.byKey(ValueKey(category)),
            matching: find.byKey(const ValueKey('inventory-quantity')),
          );
          await revealStore(t, quantity);
          await t.enterText(quantity, '2');
          final price = find.descendant(
            of: find.byKey(ValueKey(category)),
            matching: find.byKey(const ValueKey('inventory-price')),
          );
          await revealStore(t, price);
          await t.enterText(price, '100');
          expect(t.takeException(), isNull, reason: category);
        }
      },
    );
  }
  testWidgets('narrow phone keeps the category dropdown usable', (t) async {
    await pumpStoreManage(
      t,
      InventoryRepository(demo: true),
      width: 320,
      scale: 1.4,
    );
    expect(find.byKey(const ValueKey('store-mode-true')), findsNothing);
    await chooseStoreCategory(t, 'Other');
    expect(find.byKey(const ValueKey('store-date-Other')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
