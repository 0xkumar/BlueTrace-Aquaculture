import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _newPond = PondSummary(
  id: 'new-pond',
  name: 'New Pond',
  species: Species.tiger,
  doc: 1,
  todayFeedKg: 0,
  latestCount: null,
  countAgeDays: null,
  estimatedBiomassKg: null,
  status: DataStatus.countNotDue,
);

const _unstockedPond = PondSummary(
  id: 'unstocked-pond',
  name: 'Pond C',
  species: Species.vannamei,
  doc: 0,
  todayFeedKg: 0,
  latestCount: null,
  countAgeDays: null,
  estimatedBiomassKg: null,
  status: DataStatus.unstocked,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Your Ponds shows estimated biomass in whole kilograms', (
    tester,
  ) async {
    const pond = PondSummary(
      id: 'biomass-pond',
      name: 'Biomass Pond',
      species: Species.vannamei,
      doc: 30,
      todayFeedKg: 10,
      latestCount: 100,
      countAgeDays: 1,
      estimatedBiomassKg: 1230.4,
      status: DataStatus.good,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith((ref) async => [pond]),
          farmerIdentityProvider.overrideWith(
            (ref) async => const FarmerIdentity(
              name: 'Test Farmer',
              farmName: 'Test Farm',
            ),
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const FarmerPondsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('1230 kg Est'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('1230 kg Est'), findsOneWidget);
    expect(find.text('1.2 t est.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'new stocked pond shows five management actions and harvest support',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondsProvider.overrideWith((ref) async => [_newPond]),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const PondDetailScreen(pondId: 'new-pond'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Count not due'), findsNothing);
      expect(find.text('Estimated biomass'), findsNothing);
      expect(find.text('Daily Records'), findsOneWidget);
      expect(find.text('Pond Insights'), findsOneWidget);
      expect(find.text('Pond Cycles'), findsNothing);
      expect(find.text('Pond History'), findsOneWidget);
      expect(find.text('Nursery Shifting'), findsOneWidget);
      expect(find.text('Harvest'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pond-overview-total-feed')),
          matching: find.text('0 kg'),
        ),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('pond-action-Harvest Support')),
        200,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('pond-overview-scroll')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Harvest Support').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unstocked pond list card offers Start Cycle', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith((ref) async => [_unstockedPond]),
          farmerIdentityProvider.overrideWith(
            (ref) async => const FarmerIdentity(
              name: 'Test Farmer',
              farmName: 'Test Farm',
            ),
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const FarmerPondsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pond-primary-tab-0')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Start Cycle'),
      250,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.text('Start Cycle'), findsOneWidget);
    expect(find.text('Open pond'), findsNothing);
    expect(find.text('+ Add feed'), findsNothing);
    expect(find.text('Update records'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'farmer home keeps the compact harvest banner and removes the lower seed link',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        final font = FontLoader('Manrope')
          ..addFont(rootBundle.load('assets/fonts/Manrope-Variable.ttf'));
        await font.load();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pondsProvider.overrideWith((ref) async => const []),
            farmerIdentityProvider.overrideWith(
              (ref) async => const FarmerIdentity(
                name: 'Test Farmer',
                farmName: 'Test Farm',
              ),
            ),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const FarmerHomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PageView), findsNothing);
      final harvest = find.byKey(const ValueKey('home-harvest-banner'));
      expect(harvest.hitTestable(), findsOneWidget);
      expect(find.text('Explore support').hitTestable(), findsOneWidget);
      expect(
        tester.getBottomRight(harvest).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(NavigationBar)).dy),
      );
      expect(find.byKey(const ValueKey('home-hatcheries-link')), findsNothing);
      expect(find.text('Hatcheries & seed'), findsNothing);
      expect(
        find.byKey(const ValueKey('home-tool-Hatcheries')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unstocked Quick Input pond cannot enter feed', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          quickPondsProvider.overrideWith(
            (ref) async => [
              const QuickPond({
                'id': 'unstocked-pond',
                'name': 'Pond C',
                'farm_id': 'demo-farm',
                'status': 'ACTIVE',
                'stocking_date': null,
                'purchased_pl': 0,
                'bonus_pl': 0,
              }),
            ],
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const QuickInputScreen(
            kind: QuickInputKind.feed,
            initialPondId: 'unstocked-pond',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Feed is available after stocking'), findsOneWidget);
    expect(find.text('Start Cycle'), findsOneWidget);
    expect(find.text('Feeding Date *'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
