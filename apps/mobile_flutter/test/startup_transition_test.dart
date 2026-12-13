import 'package:aqualedger_mobile/app/app.dart';
import 'package:aqualedger_mobile/app/router.dart';
import 'package:aqualedger_mobile/core/widgets/page_navigation.dart';
import 'package:aqualedger_mobile/features/auth/auth_screens.dart';
import 'package:aqualedger_mobile/features/auth/startup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> openStartup(
    WidgetTester tester, {
    bool reduceMotion = false,
  }) async {
    appRouter.go('/startup');
    await tester.pumpWidget(
      ProviderScope(
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: const AquaLedgerApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('startup fades into workspace without recreating its state', (
    tester,
  ) async {
    await openStartup(tester);
    appRouter.go('/role', extra: startupHandoff);
    await tester.pump();
    await tester.pump();

    await tester.pump(const Duration(milliseconds: 225));
    final fade = find.byKey(const ValueKey('startup-destination-fade'));
    expect(fade, findsOneWidget);
    final navigation = find.ancestor(
      of: find.text('How will you use BlueTrace?'),
      matching: find.byType(PageNavigation),
    );
    final originalState = tester.state(navigation);

    final opacity = tester.widget<FadeTransition>(fade).opacity.value;
    expect(opacity, greaterThan(0));
    expect(opacity, lessThan(1));
    expect(find.text('Blue Trace'), findsWidgets);

    await tester.pumpAndSettle();
    expect(find.text('Blue Trace'), findsNothing);
    expect(identical(tester.state(navigation), originalState), isTrue);

    appRouter.go('/login');
    await tester.pumpAndSettle();
    final loginContext = tester.element(find.byType(LoginScreen));
    expect(ModalRoute.of(loginContext)!.settings, isA<MaterialPage<void>>());
    expect(fade, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reduced motion opens workspace without a startup fade', (
    tester,
  ) async {
    await openStartup(tester, reduceMotion: true);
    appRouter.go('/role', extra: startupHandoff);
    await tester.pump();
    await tester.pump();
    expect(find.text('How will you use BlueTrace?'), findsOneWidget);
    expect(find.text('Blue Trace'), findsNothing);
    final fade = tester.widget<FadeTransition>(
      find.byKey(const ValueKey('startup-destination-fade')),
    );
    expect(fade.opacity.value, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
