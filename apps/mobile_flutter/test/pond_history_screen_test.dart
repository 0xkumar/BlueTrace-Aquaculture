import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/domain/growth_benchmark.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('farmer home greets the signed-in farmer and names the farm', (
    tester,
  ) async {
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 17
        ? 'Good afternoon'
        : 'Good evening';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith((ref) async => const []),
          farmerIdentityProvider.overrideWith(
            (ref) async =>
                const FarmerIdentity(name: 'Kumar', farmName: 'Blue Pond Farm'),
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const FarmerHomeScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('$greeting Kumar'), findsOneWidget);
    expect(find.text('BLUE POND FARM'), findsOneWidget);
    expect(find.text('Your farm'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile shows the signed-in person name and logout option', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          farmerIdentityProvider.overrideWith(
            (ref) async => const FarmerIdentity(
              name: 'Lakshmi Rao',
              farmName: 'Blue Pond Farm',
            ),
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const FarmerProfileScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Lakshmi Rao'), findsOneWidget);
    expect(find.text('Blue Pond Farm · Farm workspace'), findsOneWidget);
    expect(find.text('Farm owner'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Log out'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Log out'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pond history separates day logs, feed table and growth', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final today = DateUtils.dateOnly(DateTime.now());
    const pond = PondSummary(
      id: 'pond-a',
      name: 'Pond A',
      species: Species.vannamei,
      doc: 60,
      todayFeedKg: 0,
      latestCount: 90,
      countAgeDays: 0,
      estimatedBiomassKg: null,
      status: DataStatus.good,
    );
    final history = PondHistory(
      feedEntries: [
        PondFeedHistoryEntry(
          date: today.subtract(const Duration(days: 1)),
          session: 1,
          quantityKg: 2,
        ),
        PondFeedHistoryEntry(
          date: today.subtract(const Duration(days: 1)),
          session: 2,
          quantityKg: 5,
        ),
      ],
      applications: [
        PondApplicationHistoryEntry(
          date: today.subtract(const Duration(days: 1)),
          name: 'Probiotic',
          quantity: 1,
          unit: 'kg',
          amount: 200,
        ),
      ],
      counts: [
        PondCountHistoryEntry(
          date: today.subtract(const Duration(days: 7)),
          count: 100,
        ),
        PondCountHistoryEntry(date: today, count: 90),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith((ref) async => [pond]),
          pondHistoryProvider.overrideWith((ref, pondId) async => history),
          growthBenchmarkProvider.overrideWith(
            (ref, species) async => GrowthBenchmark.fromAnchors(
              id: 'test-vannamei-v1',
              version: 'AP_VANNAMEI_V1',
              species: Species.vannamei,
              anchors: const {1: .05, 55: 10, 60: 11.5, 150: 34.5},
            ),
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const PondHistoryScreen(pondId: 'pond-a'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pond log'), findsOneWidget);
    expect(find.text('Feed 1'), findsOneWidget);
    expect(find.text('Total feed'), findsOneWidget);
    expect(find.text('Probiotic'), findsOneWidget);

    await tester.tap(find.text('Feed history'));
    await tester.pumpAndSettle();
    expect(find.text('Date · DOC'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);

    await tester.tap(find.text('Growth'));
    await tester.pumpAndSettle();
    expect(find.text('EXPECTED ABW'), findsOneWidget);
    expect(find.text('Your Pond vs Growth Benchmark'), findsOneWidget);
    expect(find.text('Pond ABW'), findsOneWidget);
    expect(find.text('GOOD'), findsOneWidget);
    expect(find.text('AVERAGE DAILY GAIN'), findsOneWidget);
    expect(find.text('Recent growth checks'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
