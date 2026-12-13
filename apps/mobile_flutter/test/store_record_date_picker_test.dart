import 'dart:async';
import 'dart:convert';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/data/store_record_dates_provider.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/core/widgets/store_record_date_picker.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'store_record_tabs_test.dart' show chooseStoreCategory;

const _key = (farmId: 'calendar-farm', category: 'Feed');

Finder _day(String date) => find.byKey(ValueKey('store-record-date-$date'));
Finder _marker(String date) =>
    find.byKey(ValueKey('store-record-date-marker-$date'));

class _CalendarHarness {
  DateTime? chosen;
  late ProviderContainer container;
}

Future<_CalendarHarness> _openCalendar(
  WidgetTester tester,
  Future<List<DateTime>> Function() load, {
  bool settle = true,
}) async {
  tester.view.physicalSize = const Size(320, 568);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = _CalendarHarness();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [storeRecordDatesProvider(_key).overrideWith((ref) => load())],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                harness.container = ProviderScope.containerOf(context);
                harness.chosen = await showStoreRecordDatePicker(
                  context: context,
                  farmId: _key.farmId,
                  category: _key.category,
                  initialDate: DateTime(2026, 10, 27),
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2026, 10, 27),
                  currentDate: DateTime(2026, 10, 27),
                );
              },
              child: const Text('Open calendar'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open calendar'));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 400));
  }
  return harness;
}

Future<void> _openStoreForm(
  WidgetTester tester, {
  required InventoryRepository inventory,
  required StorePlRepository pl,
  required String category,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        inventoryRepositoryProvider.overrideWithValue(inventory),
        storePlRepositoryProvider.overrideWithValue(pl),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        home: InventoryManageItemScreen(
          farm: const FarmChoice('calendar-farm', 'Calendar Farm'),
          initialCategory: category,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await chooseStoreCategory(tester, category);
}

Future<void> _pickSavedDateFromForm(
  WidgetTester tester,
  String dateKey,
  DateTime date,
) async {
  final button = find.byKey(ValueKey(dateKey));
  await _revealFormControl(tester, button, delta: -180);
  await tester.tap(button);
  await tester.pumpAndSettle();
  final today = storePlToday();
  if (date.month != today.month || date.year != today.year) {
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
  }
  final savedDay = DateFormat('yyyy-MM-dd').format(date);
  expect(_marker(savedDay), findsOneWidget);
  await tester.tap(_day(savedDay));
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
  expect(
    find.descendant(
      of: button,
      matching: find.text(DateFormat('dd MMMM yyyy').format(date)),
    ),
    findsOneWidget,
  );
}

Future<void> _revealFormControl(
  WidgetTester tester,
  Finder control, {
  double delta = 180,
}) async {
  if (control.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      control,
      delta,
      scrollable: find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .last,
    );
  } else {
    await tester.ensureVisible(control);
  }
  await tester.pumpAndSettle();
}

void main() {
  test(
    'purchase dates use this farm and category with normalized legacy days',
    () async {
      final requests = <String>[];
      final container = ProviderContainer(
        overrides: [
          storeStockHistoryProvider('calendar-farm').overrideWith((ref) async {
            requests.add('calendar-farm');
            return [
              StoreStockAddition({
                'category': 'Feed',
                'record_date': '2026-10-20',
                'received_at': '2026-10-22T20:00:00Z',
                'remaining': 0,
              }),
              StoreStockAddition({
                'category': 'Feed',
                'purchase_date': '2026-10-19',
              }),
              StoreStockAddition({
                'category': 'Feed',
                'received_at': '2026-10-22T20:00:00Z',
              }),
              StoreStockAddition({
                'category': 'Feed',
                'record_date': '2026-10-20',
              }),
              StoreStockAddition({
                'category': 'Minerals',
                'record_date': '2026-10-18',
              }),
              StoreStockAddition({'category': 'Feed'}),
            ];
          }),
          storeStockHistoryProvider('another-farm').overrideWith((ref) async {
            requests.add('another-farm');
            return [
              StoreStockAddition({
                'category': 'Feed',
                'record_date': '2026-10-17',
              }),
            ];
          }),
        ],
      );
      addTearDown(container.dispose);
      expect(await container.read(storeRecordDatesProvider(_key).future), [
        DateTime(2026, 10, 19),
        DateTime(2026, 10, 20),
        DateTime(2026, 10, 23),
      ]);
      expect(requests, ['calendar-farm']);
      expect(
        await container.read(
          storeRecordDatesProvider((
            farmId: 'another-farm',
            category: 'Feed',
          )).future,
        ),
        [DateTime(2026, 10, 17)],
      );
    },
  );

  test('every stock category marks its own purchase dates', () async {
    final history = [
      for (var index = 0; index < inventoryCategories.length; index++)
        StoreStockAddition({
          'category': inventoryCategories[index],
          'record_date': '2026-10-${20 + index}',
        }),
    ];
    final container = ProviderContainer(
      overrides: [
        storeStockHistoryProvider(
          'calendar-farm',
        ).overrideWith((ref) async => history),
      ],
    );
    addTearDown(container.dispose);
    for (var index = 0; index < inventoryCategories.length; index++) {
      expect(
        await container.read(
          storeRecordDatesProvider((
            farmId: 'calendar-farm',
            category: inventoryCategories[index],
          )).future,
        ),
        [DateTime(2026, 10, 20 + index)],
      );
    }
  });

  test(
    'PL dates support redacted history and exclude removals and pond returns',
    () async {
      final requests = <Map<String, dynamic>>[];
      final client = SupabaseClient(
        'https://calendar.example.test',
        'test-key',
        httpClient: MockClient((request) async {
          expect(request.url.path, '/rest/v1/rpc/get_store_edit_history');
          requests.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode([
              {
                'id': 'purchase',
                'kind': 'pl_purchase',
                'record_date': '2026-10-20',
                'total_cost': null,
                'each_price': null,
              },
              {
                'id': 'removal',
                'kind': 'pl_removal',
                'record_date': '2026-10-21',
              },
              {'id': 'feed', 'kind': 'purchase', 'record_date': '2026-10-22'},
              {
                'id': 'return',
                'kind': 'pl_purchase',
                'crop_linked': true,
                'record_date': '2026-10-23',
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final container = ProviderContainer(
        overrides: [
          storePlRepositoryProvider.overrideWithValue(
            StorePlRepository(demo: false, client: client),
          ),
        ],
      );
      addTearDown(container.dispose);
      expect(
        await container.read(
          storeRecordDatesProvider((
            farmId: 'calendar-farm',
            category: 'PL Purchase',
          )).future,
        ),
        [DateTime(2026, 10, 20)],
      );
      expect(requests.single['p_farm'], 'calendar-farm');
    },
  );

  test(
    'PL date changes refresh after saving and correcting purchases',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repo = StorePlRepository(
        demo: true,
        accountId: 'calendar-account',
        today: () => DateTime(2026, 10, 27),
      );
      final container = ProviderContainer(
        overrides: [storePlRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      const key = (farmId: 'calendar-farm', category: 'PL Purchase');
      final subscription = container.listen(
        storeRecordDatesProvider(key),
        (_, _) {},
      );
      addTearDown(subscription.close);
      expect(
        await container.read(storeRecordDatesProvider(key).future),
        isEmpty,
      );
      final id = await repo.save(
        StorePlRecord(
          farmId: key.farmId,
          date: DateTime(2026, 10, 20),
          removing: false,
          purchasedPl: 100,
          bonusPl: 0,
          eachPrice: '1',
          totalPrice: '100',
          transportationCharges: '0',
        ),
        'purchase-request',
      );
      container.invalidate(storeRecordDatesProvider(key));
      expect(await container.read(storeRecordDatesProvider(key).future), [
        DateTime(2026, 10, 20),
      ]);
      await repo.editRecord(
        farmId: key.farmId,
        recordId: id,
        date: DateTime(2026, 10, 21),
        purchasedPl: 100,
        bonusPl: 0,
        expectedRevision: 0,
        request: 'edit-request',
      );
      container.invalidate(storeRecordDatesProvider(key));
      expect(await container.read(storeRecordDatesProvider(key).future), [
        DateTime(2026, 10, 21),
      ]);
    },
  );

  testWidgets(
    'saved purchase markers sit above dates and unmarked days are selectable',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final harness = await _openCalendar(
        tester,
        () async => [DateTime(2026, 10, 23), DateTime(2026, 10, 27)],
      );
      expect(_marker('2026-10-23'), findsOneWidget);
      expect(_marker('2026-10-24'), findsNothing);
      final number = find.descendant(
        of: _day('2026-10-23'),
        matching: find.text('23'),
      );
      expect(
        tester.getBottomLeft(_marker('2026-10-23')).dy,
        lessThan(tester.getTopLeft(number).dy),
      );
      expect(
        tester.getSemantics(_day('2026-10-27')).label,
        contains('today, saved feed purchases'),
      );
      await tester.tap(_day('2026-10-24'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(harness.chosen, DateTime(2026, 10, 24));
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );

  testWidgets('loading and retry preserve the selected date', (tester) async {
    final pending = Completer<List<DateTime>>();
    var calls = 0;
    final harness = await _openCalendar(tester, () {
      calls++;
      return calls == 1
          ? pending.future
          : Future.value([DateTime(2026, 10, 23)]);
    }, settle: false);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(_day('2026-10-24'));
    pending.completeError(StateError('Unavailable'));
    await tester.pumpAndSettle();
    expect(find.text('Saved dates could not load.'), findsOneWidget);
    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(_marker('2026-10-23'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(harness.chosen, DateTime(2026, 10, 24));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Store feed form opens saved purchase dates without saving a draft',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final inventory = InventoryRepository(demo: true);
      final pl = StorePlRepository(demo: true, inventory: inventory);
      final date = storePlToday().subtract(const Duration(days: 2));
      await inventory.purchase(
        InventoryPurchase(
          farmId: 'calendar-farm',
          category: 'Feed',
          name: 'Avanti',
          brand: 'Avanti',
          feedCode: '2',
          recordDate: date,
          quantity: 2,
          unit: 'bags',
          packageWeight: 25,
          packageUnit: 'bags',
          price: 1000,
        ),
        'existing-feed-purchase',
      );
      await _openStoreForm(
        tester,
        inventory: inventory,
        pl: pl,
        category: 'Feed',
      );
      final quantity = find.byKey(const ValueKey('inventory-quantity'));
      await tester.ensureVisible(quantity);
      await tester.enterText(quantity, '7');
      await _pickSavedDateFromForm(tester, 'store-date-Feed', date);
      await _revealFormControl(tester, quantity);
      expect(tester.widget<TextFormField>(quantity).controller!.text, '7');
      expect(await inventory.stockHistory('calendar-farm'), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Store PL form opens saved purchase dates without saving a draft',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final inventory = InventoryRepository(demo: true);
      final pl = StorePlRepository(demo: true, inventory: inventory);
      final date = storePlToday().subtract(const Duration(days: 2));
      await pl.save(
        StorePlRecord(
          farmId: 'calendar-farm',
          date: date,
          removing: false,
          purchasedPl: 100,
          bonusPl: 0,
          eachPrice: '1',
          totalPrice: '100',
          transportationCharges: '0',
        ),
        'existing-pl-purchase',
      );
      await _openStoreForm(
        tester,
        inventory: inventory,
        pl: pl,
        category: 'PL Purchase',
      );
      final quantity = find.byKey(const ValueKey('store-pl-purchased'));
      await tester.enterText(quantity, '1234');
      await _pickSavedDateFromForm(tester, 'store-pl-date', date);
      expect(tester.widget<TextFormField>(quantity).controller!.text, '1234');
      expect(await pl.editHistory('calendar-farm'), hasLength(1));
      expect((await pl.balance('calendar-farm')).totalPl, 100);
      expect(tester.takeException(), isNull);
    },
  );
}
