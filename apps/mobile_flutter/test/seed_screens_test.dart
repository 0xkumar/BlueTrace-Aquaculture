import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/features/farmer/seed_screens.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/core/models/models.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('pond creation does not require manually entering seed details', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: AquaTheme.light, home: const AddPondScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pond-name')), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Purchased PL'), findsNothing);
    expect(find.widgetWithText(TextField, 'Bonus PL'), findsNothing);
    expect(find.text('Mark Pond on Map'), findsNothing);
    expect(find.byKey(const ValueKey('pond-area')), findsOneWidget);
    expect(find.byKey(const ValueKey('pond-depth')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'small phone: choose and search hatchery without typing its details',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const NewSeedPurchaseScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('My demo farm'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('choose-hatchery')));
      await tester.pumpAndSettle();
      expect(find.text('Andhra Aqua Hatcheries'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Search hatchery or location'),
        'Nellore',
      );
      await tester.pumpAndSettle();
      expect(find.text('Andhra Aqua Hatcheries'), findsOneWidget);
      await tester.tap(find.text('Andhra Aqua Hatcheries'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Nellore ·'), findsOneWidget);
      expect(find.text('Andhra Aqua Hatcheries'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'stock form reuses selected purchase and calculates bonus split',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final purchase = SeedPurchase({
        'id': 'buy1',
        'farm_id': 'f1',
        'farm_name_snapshot': 'My farm',
        'hatchery_name': 'Selected hatchery',
        'species': 'VANNAMEI',
        'status': 'CONFIRMED',
        'purchased_seed': 700000,
        'bonus_seed': 100000,
        'purchase_date': '2026-09-01',
      });
      const pond = PondSummary(
        id: 'p1',
        farmId: 'f1',
        name: 'Pond 1',
        species: Species.vannamei,
        doc: 0,
        todayFeedKg: 0,
        latestCount: null,
        countAgeDays: null,
        estimatedBiomassKg: null,
        status: DataStatus.unstocked,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondsProvider.overrideWith((ref) async => [pond]),
            farmSeedPurchasesProvider.overrideWith((ref) async => [purchase]),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const StockPondScreen(purchaseId: 'buy1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('8,00,000 PL available'), findsOneWidget);
      final input = find.widgetWithText(
        TextField,
        'Total PL released into this pond',
      );
      await tester.ensureVisible(input);
      await tester.enterText(input, '200000');
      await tester.pumpAndSettle();
      expect(find.text('1,75,000 purchased + 25,000 bonus'), findsOneWidget);
      await tester.enterText(input, '');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'stock form defaults to external supplier and accepts purchased and bonus PL',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const pond = PondSummary(
        id: 'p1',
        farmId: 'f1',
        name: 'Pond 1',
        species: Species.vannamei,
        doc: 0,
        todayFeedKg: 0,
        latestCount: null,
        countAgeDays: null,
        estimatedBiomassKg: null,
        status: DataStatus.unstocked,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondsProvider.overrideWith((ref) async => [pond]),
            seedPurchasesProvider.overrideWith((ref) async => []),
            seedStocksProvider.overrideWith((ref, pondId) async => []),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const StockPondScreen(pondId: 'p1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final sourceSelector = tester.widget<SegmentedButton<bool>>(
        find.byType(SegmentedButton<bool>),
      );
      expect(sourceSelector.selected, {true});
      expect(find.text('External supplier'), findsOneWidget);
      expect(find.text('Verified hatchery'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Purchased PL'),
        '12',
      );
      await tester.enterText(find.widgetWithText(TextField, 'Bonus PL'), '1');
      expect(
        tester
            .widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>))
            .selected,
        {true},
      );
      final review = find.widgetWithText(FilledButton, 'Review stocking');
      expect(tester.widget<FilledButton>(review).onPressed, isNotNull);
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('12 purchased + 1 bonus PL'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'stocking summary shows total, source, date and verification clearly',
    (tester) async {
      const pond = PondSummary(
        id: 'pond-c',
        farmId: 'farm-c',
        name: 'Pond C',
        species: Species.vannamei,
        doc: 1,
        todayFeedKg: 0,
        latestCount: null,
        countAgeDays: null,
        estimatedBiomassKg: null,
        status: DataStatus.countNotDue,
        purchasedPl: 90910,
        bonusPl: 9090,
      );
      final stock = SeedStock({
        'id': 'stock-c',
        'pond_id': 'pond-c',
        'pond_name_snapshot': 'Pond C',
        'seed_agreement_id': 'purchase-c',
        'supplier_name': 'Coastal Seed Center',
        'source_kind': 'PARTNER',
        'purchased_pl': 90910,
        'bonus_pl': 9090,
        'stocking_date': '2026-09-20',
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondsProvider.overrideWith((ref) async => [pond]),
            seedStocksProvider.overrideWith((ref, pondId) async => [stock]),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const PondSeedScreen(pondId: 'pond-c'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pond Name: Pond C'), findsOneWidget);
      expect(find.text('Total Stocking'), findsOneWidget);
      expect(find.text('1,00,000 PL'), findsAtLeastNWidgets(1));
      expect(find.text('Hatchery'), findsOneWidget);
      expect(find.text('Coastal Seed Center'), findsOneWidget);
      expect(find.text('Date of Stocking'), findsOneWidget);
      expect(find.text('2026-09-20'), findsOneWidget);
      expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
      expect(find.textContaining('Replacement coverage'), findsNothing);
      expect(find.textContaining('90,910 purchased'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
