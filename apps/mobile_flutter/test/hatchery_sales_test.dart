import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/features/hatchery/hatchery_screens.dart'
    as hatchery;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

SeedPurchase purchase({
  required String id,
  required String date,
  required String status,
  required int purchased,
  int bonus = 0,
  double? price,
  String priceUnit = 'PER_PL',
}) => SeedPurchase({
  'id': id,
  'farm_id': 'farm-$id',
  'farm_name_snapshot': 'Farm $id',
  'farmer_name_snapshot': 'Farmer $id',
  'hatchery_name': 'Test hatchery',
  'species': 'VANNAMEI',
  'status': status,
  'purchased_seed': purchased,
  'bonus_seed': bonus,
  'price_per_seed': price,
  'pricing_unit': priceUnit,
  'purchase_date': date,
  'pond_seed_stockings': const [],
  'seed_pond_allocations': const [],
});

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('hatchery sales count confirmed purchased PL and recorded earnings', () {
    final summary = summarizeHatcherySales([
      purchase(
        id: 'week',
        date: '2026-09-20',
        status: 'CONFIRMED',
        purchased: 1000,
        bonus: 100,
        price: 2,
        priceUnit: 'PER_1000_PL',
      ),
      purchase(
        id: 'month',
        date: '2026-09-01',
        status: 'CONFIRMED',
        purchased: 2000,
        price: 1,
      ),
      purchase(
        id: 'year-unpriced',
        date: '2026-01-10',
        status: 'CONFIRMED',
        purchased: 3000,
      ),
      purchase(
        id: 'old',
        date: '2025-12-31',
        status: 'CONFIRMED',
        purchased: 4000,
        price: 1,
      ),
      purchase(
        id: 'pending',
        date: '2026-09-23',
        status: 'PENDING',
        purchased: 5000,
        price: 1,
      ),
    ], now: DateTime(2026, 9, 23));

    expect(summary.lastSevenDaysPl, 1000);
    expect(summary.monthPl, 3000);
    expect(summary.yearPl, 6000);
    expect(summary.yearEarnings, 2002);
    expect(summary.unpricedYearPurchases, 1);
    expect(summary.confirmedPurchases, hasLength(4));
  });

  testWidgets('hatchery home shows sales and recent customer clearly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final today = seedDate(DateTime.now());
    final confirmed = purchase(
      id: 'today',
      date: today,
      status: 'CONFIRMED',
      purchased: 1000,
      bonus: 100,
      price: 2,
      priceUnit: 'PER_1000_PL',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          seedPurchasesProvider.overrideWith((ref) async => [confirmed]),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const hatchery.HatcheryHomeScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No purchase requests waiting'), findsNothing);
    expect(find.text('Sales through BlueTrace'), findsOneWidget);
    expect(find.text('EARNINGS THIS YEAR'), findsOneWidget);
    expect(find.text('Recent customers'), findsOneWidget);
    expect(find.text('Farmer today'), findsOneWidget);
    expect(find.textContaining('Free bonus PL'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
