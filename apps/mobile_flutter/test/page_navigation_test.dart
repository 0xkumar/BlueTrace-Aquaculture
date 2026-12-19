import 'package:aqualedger_mobile/app/app.dart';
import 'dart:convert';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/app/router.dart';
import 'package:aqualedger_mobile/core/config/app_config.dart';
import 'package:aqualedger_mobile/features/auth/auth_screens.dart';
import 'package:aqualedger_mobile/core/widgets/page_navigation.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> open(
  WidgetTester tester,
  String path, {
  bool stocked = false,
}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setStringList(SeedRepository.pondsKey, [
    jsonEncode({
      'id': 'test-id',
      'name': 'Test pond',
      'farm_id': 'demo-farm',
      'species': 'VANNAMEI',
      'purchased_pl': stocked ? 100000 : 0,
      'bonus_pl': 0,
      'stocking_date': stocked
          ? DateTime.now()
                .subtract(const Duration(days: 25))
                .toIso8601String()
                .substring(0, 10)
          : null,
    }),
  ]);
  appRouter.go(path);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pondsProvider.overrideWith(
          (ref) async => [
            PondSummary(
              id: 'test-id',
              name: 'Test pond',
              species: Species.vannamei,
              doc: stocked ? 25 : 0,
              todayFeedKg: 0,
              latestCount: null,
              countAgeDays: null,
              estimatedBiomassKg: null,
              status: stocked ? DataStatus.missing : DataStatus.unstocked,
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

  testWidgets('startup route shows teal branding before sign-in', (
    tester,
  ) async {
    await open(tester, '/startup');
    expect(currentPath, '/startup');
    expect(find.text('Blue Trace'), findsOneWidget);
    expect(find.text('Shrimp Pond Management App'), findsNothing);
    expect(
      tester
          .widget<Scaffold>(find.byKey(const ValueKey('bluetrace-startup')))
          .backgroundColor,
      const Color(0xFF075E73),
    );
    expect(find.text('SECURE ACCOUNT ACCESS'), findsNothing);
    expect(find.widgetWithText(TextField, 'Mobile number'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pumpAndSettle();
    expect(find.text('Blue Trace'), findsNothing);
    expect(find.widgetWithText(TextField, 'Mobile number'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test('demo login allowlist includes every approved test account', () {
    for (final mobile in [
      '9912744675',
      '9949323142',
      '8465914511',
      '9912345678',
    ]) {
      expect(isDemoLoginPhone(mobile), isTrue, reason: mobile);
    }
    expect(isDemoLoginPhone('9876543210'), isFalse);
  });

  testWidgets('a second demo phone can leave an existing farmer workspace', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'aqualedger.demo.account-phone.v1': '+919912744675',
      'aqualedger.demo.farm.v1': 'Existing test farm',
    });
    await open(tester, '/login');
    await tester.enterText(
      find.widgetWithText(TextField, 'Mobile number'),
      '9949323142',
    );
    await tester.ensureVisible(find.text('Send OTP'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send OTP'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, '6-digit OTP'),
      '123456',
    );
    await tester.ensureVisible(find.text('Verify & continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verify & continue'));
    await tester.pumpAndSettle();
    expect(currentPath, '/role');
    expect(find.text('How will you use BlueTrace?'), findsOneWidget);
  });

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
      if (path.startsWith('/technician/')) {
        SharedPreferences.setMockInitialValues({
          'aqualedger.demo.account-phone.v1': '+919912345678',
          'aqualedger.demo.role.919912345678.v1': 'TECHNICIAN',
        });
      }
      await open(tester, path);
      expect(find.byType(BackButton), findsOneWidget);
      if (find
          .byKey(const ValueKey('pond-picker-sheet'))
          .evaluate()
          .isNotEmpty) {
        // Native Back dismisses the new picker before leaving the entry page.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(currentPath, path);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(currentPath, parent);
      expect(find.text('Close BlueTrace?'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('overview insights action opens the summary and returns', (
    tester,
  ) async {
    await open(tester, '/farmer/pond/test-id', stocked: true);
    final action = find.byKey(const ValueKey('pond-action-Pond Insights'));
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(currentPath, '/farmer/pond/test-id/insights');
    expect(find.text('Pond Insights'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(currentPath, '/farmer/pond/test-id');
    expect(tester.takeException(), isNull);
  });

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
    await open(tester, '/farmer/today-prices');
    appRouter.push('/farmer/seed-purchase/new');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(currentPath, '/farmer/today-prices');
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
    '/startup',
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
