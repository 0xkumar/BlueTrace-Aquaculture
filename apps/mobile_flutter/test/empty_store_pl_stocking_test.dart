import 'dart:async';
import 'dart:convert';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_cycle_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Stock extends StorePlRepository {
  _Stock() : super(demo: true);
  Future<StorePlBalance>? response;
  @override
  Future<StorePlBalance> balance(String farm) =>
      response ?? super.balance(farm);
}

Future<void> _pump(
  WidgetTester t,
  _Stock stock, {
  double width = 390,
  double scale = 1,
}) async {
  SharedPreferences.setMockInitialValues({
    QuickInputRepository.pondsKey: [
      jsonEncode({
        'id': 'pond',
        'name': 'Pond One',
        'farm_id': 'farm',
        'farm_name': 'Pond farm',
        'species': 'VANNAMEI',
        'status': 'ACTIVE',
        'purchased_pl': 0,
        'bonus_pl': 0,
        'check_tray_count': 0,
      }),
    ],
  });
  t.view.physicalSize = Size(width, 1000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        quickInputRepositoryProvider.overrideWithValue(
          QuickInputRepository(demo: true),
        ),
        inventoryRepositoryProvider.overrideWithValue(
          InventoryRepository(demo: true),
        ),
        storePlRepositoryProvider.overrideWithValue(stock),
        seedFarmsProvider.overrideWith(
          (ref) async => const [
            FarmChoice('other', 'Other farm'),
            FarmChoice('farm', 'Pond farm'),
          ],
        ),
        hatcheriesProvider.overrideWith((ref) async => []),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const QuickCycleScreen(pondId: 'pond'),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  for (final size in [(390.0, 1.0), (320.0, 1.5)]) {
    testWidgets(
      'PL notice appears immediately and restocks on return at $size',
      (t) async {
        final stock = _Stock();
        await _pump(t, stock, width: size.$1, scale: size.$2);
        expect(find.text('From Store'), findsNothing);
        expect(
          find.textContaining('No Product is Available in Store.'),
          findsOneWidget,
        );
        final link = find.byKey(const ValueKey('empty-add-store-PL'));
        final quantity = find.byKey(const ValueKey('cycle-total-seed'));
        await t.ensureVisible(quantity);
        await t.enterText(quantity, '250');
        await t.ensureVisible(link);
        expect(t.getRect(link).right, lessThanOrEqualTo(size.$1));
        await t.tap(link);
        await t.pumpAndSettle();
        expect(
          t.widget<InventoryScreen>(find.byType(InventoryScreen)).initialFarmId,
          'farm',
        );
        expect(find.byType(InventoryManageItemScreen), findsNothing);
        await stock.save(
          StorePlRecord(
            removing: false,
            farmId: 'farm',
            date: DateTime.now(),
            purchasedPl: 100,
            bonusPl: 10,
            eachPrice: '1',
            totalPrice: '100',
            transportationCharges: '0',
          ),
          'restock',
        );
        Navigator.of(t.element(find.byType(InventoryScreen))).pop();
        await t.pumpAndSettle();
        expect(
          find.textContaining('No Product is Available in Store.'),
          findsNothing,
        );
        expect(find.text('Available in Store: 110 PL'), findsOneWidget);
        expect(t.widget<TextField>(quantity).controller!.text, '250');
        expect(
          (await QuickInputRepository(demo: true).ponds()).single.stocked,
          isFalse,
        );
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('PL loading and errors do not claim the Store is empty', (
    t,
  ) async {
    final stock = _Stock();
    final pending = Completer<StorePlBalance>();
    stock.response = pending.future;
    await _pump(t, stock);
    expect(find.text('Checking PL balance…'), findsOneWidget);
    expect(
      find.textContaining('No Product is Available in Store.'),
      findsNothing,
    );
    pending.completeError(StateError('offline'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('No Product is Available in Store.'),
      findsNothing,
    );
    expect(find.text('Could not load PL balance. Retry'), findsOneWidget);
    stock.response = Future.value(const StorePlBalance.empty());
    await t.tap(find.text('Could not load PL balance. Retry'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('No Product is Available in Store.'),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });
}
