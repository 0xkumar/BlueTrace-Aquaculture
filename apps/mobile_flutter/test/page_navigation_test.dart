import 'package:aqualedger_mobile/app/app.dart';
import 'package:aqualedger_mobile/app/router.dart';
import 'package:aqualedger_mobile/core/config/app_config.dart';
import 'package:aqualedger_mobile/core/widgets/page_navigation.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> open(WidgetTester tester, String path) async {
  appRouter.go(path);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pondsProvider.overrideWith(
          (ref) async => [
            const PondSummary(
              id: 'test-id',
              name: 'Test pond',
              species: Species.vannamei,
              doc: 0,
              todayFeedKg: 0,
              latestCount: null,
              countAgeDays: null,
              estimatedBiomassKg: null,
              status: DataStatus.unstocked,
            ),
          ],
        ),
      ],
      child: const AquaLedgerApp(),
    ),
  );
  await tester.pumpAndSettle();
}

String get currentPath => appRouter.state.uri.path;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // Exercise the actual route table, including directly opened detail pages
  // without a previous screen in the Navigator stack.
  final routes = appRouter.configuration.routes.cast<GoRoute>();
  for (final route in routes) {
    final path = route.path
        .replaceAll(':id', 'test-id')
        .replaceAll(':buyerId', 'test-buyer');
    final parent = parentDestination(path);
    if (parent == null) continue;
    testWidgets('system Back from $path returns to $parent', (tester) async {
      await open(tester, path);
      expect(find.byType(BackButton), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(currentPath, parent);
      expect(find.text('Close BlueTrace?'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('hatchery PL purchases arrow returns to workspace', (
    tester,
  ) async {
    await open(tester, '/hatchery/home');
    appRouter.push('/hatchery/agreements');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(currentPath, '/hatchery/home');
    expect(find.text('Close BlueTrace?'), findsNothing);
  });

  testWidgets('hatchery purchase list and detail keep bottom navigation', (
    tester,
  ) async {
    await open(tester, '/hatchery/agreements');
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('PL purchases'), findsWidgets);

    await open(tester, '/hatchery/agreement/test-id');
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Availability'), findsOneWidget);
    expect(find.text('Reviews'), findsOneWidget);
  });

  testWidgets('hatchery profile offers logout', (tester) async {
    await open(tester, '/hatchery/profile');
    expect(find.widgetWithText(OutlinedButton, 'Log out'), findsOneWidget);
  });

  testWidgets('onboarding arrow returns to role selection', (tester) async {
    await open(tester, '/role');
    await tester.tap(find.text('Hatchery'));
    await tester.pumpAndSettle();
    expect(currentPath, '/hatchery/onboarding');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(currentPath, '/role');
  });

  testWidgets('a pushed page returns to its caller rather than fallback', (
    tester,
  ) async {
    await open(tester, '/farmer/market');
    appRouter.push('/farmer/seed-purchase/new');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(currentPath, '/farmer/market');
  });

  testWidgets('Supabase auth callback never becomes a missing app route', (
    tester,
  ) async {
    await open(tester, '/login');
    appRouter.go('${AppConfig.authRedirectUrl}?code=test-code');
    await tester.pumpAndSettle();
    expect(currentPath, '/login');
    expect(tester.takeException(), isNull);
  });

  for (final path in [
    '/login',
    '/farmer/home',
    '/hatchery/home',
    '/buyer/home',
  ]) {
    testWidgets('$path exits only after confirmation', (tester) async {
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          calls.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await open(tester, path);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Close BlueTrace?'), findsOneWidget);
      await tester.tap(find.text('Stay in app'));
      await tester.pumpAndSettle();
      expect(currentPath, path);
      expect(calls.where((c) => c.method == 'SystemNavigator.pop'), isEmpty);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close app'));
      await tester.pumpAndSettle();
      expect(
        calls.where((c) => c.method == 'SystemNavigator.pop'),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox());
    });
  }
}
