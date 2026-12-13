import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/widgets/page_navigation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<GoRouter> _openForm(
  WidgetTester tester, {
  bool pushed = true,
  bool rootForm = false,
}) async {
  final router = GoRouter(
    initialLocation: rootForm || pushed ? '/farmer/home' : '/farmer/form',
    routes: [
      for (final path in ['/farmer/home', '/farmer/form'])
        GoRoute(
          path: path,
          pageBuilder: (_, state) => MaterialPage<void>(
            key: state.pageKey,
            child: PageNavigation(
              path: state.uri.path,
              child: Builder(
                builder: (context) => Scaffold(
                  appBar: AppBar(
                    leading: pageBackButton(context),
                    title: Text(path),
                  ),
                  body: path == '/farmer/form' || rootForm
                      ? const Padding(
                          padding: EdgeInsets.all(32),
                          child: TextField(key: ValueKey('keyboard-input')),
                        )
                      : const Text('Previous page'),
                ),
              ),
            ),
          ),
        ),
    ],
  );
  addTearDown(router.dispose);
  addTearDown(tester.view.resetViewInsets);
  await tester.pumpWidget(
    MaterialApp.router(theme: AquaTheme.light, routerConfig: router),
  );
  await tester.pumpAndSettle();
  if (pushed && !rootForm) {
    router.push('/farmer/form');
    await tester.pumpAndSettle();
  }
  await tester.showKeyboard(find.byKey(const ValueKey('keyboard-input')));
  tester.view.viewInsets = const FakeViewPadding(bottom: 300);
  await tester.pumpAndSettle();
  expect(tester.testTextInput.isVisible, isTrue);
  return router;
}

Future<void> _finishKeyboardDismissal(WidgetTester tester) async {
  // Widget tests do not receive the platform's IME animation metrics.
  tester.view.resetViewInsets();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('system back hides keyboard before popping a pushed form', (
    tester,
  ) async {
    final router = await _openForm(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(router.state.uri.path, '/farmer/form');
    expect(tester.testTextInput.isVisible, isFalse);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isFalse,
    );

    await _finishKeyboardDismissal(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/home');
  });

  testWidgets('toolbar back dismisses keyboard before leaving a form', (
    tester,
  ) async {
    final router = await _openForm(tester);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/form');
    expect(tester.testTextInput.isVisible, isFalse);

    await _finishKeyboardDismissal(tester);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/home');
  });

  testWidgets('directly opened form dismisses keyboard before fallback back', (
    tester,
  ) async {
    final router = await _openForm(tester, pushed: false);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/form');
    expect(tester.testTextInput.isVisible, isFalse);

    await _finishKeyboardDismissal(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/home');
  });

  testWidgets('back navigates after the platform has already hidden the IME', (
    tester,
  ) async {
    final router = await _openForm(tester);
    tester.testTextInput.hide();
    await _finishKeyboardDismissal(tester);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/home');
  });

  testWidgets('root page hides keyboard before offering app exit', (
    tester,
  ) async {
    final router = await _openForm(tester, rootForm: true);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/home');
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.text('Close BlueTrace?'), findsNothing);

    await _finishKeyboardDismissal(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Close BlueTrace?'), findsOneWidget);
  });

  testWidgets('iOS first edge swipe hides keyboard and next swipe returns', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final router = await _openForm(tester);

    await tester.dragFrom(const Offset(2, 300), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/form');
    expect(tester.testTextInput.isVisible, isFalse);

    await _finishKeyboardDismissal(tester);
    expect(
      find.byKey(const ValueKey('keyboard-dismiss-back-edge')),
      findsNothing,
    );
    expect(
      ModalRoute.of(tester.element(find.byType(TextField)))!.popGestureEnabled,
      isTrue,
    );
    expect(
      Theme.of(tester.element(find.byType(TextField))).platform,
      TargetPlatform.iOS,
    );
    await tester.timedDragFrom(
      const Offset(2, 300),
      const Offset(700, 0),
      const Duration(milliseconds: 400),
    );
    await tester.pumpAndSettle();
    debugDefaultTargetPlatformOverride = null;
    expect(router.state.uri.path, '/farmer/home');
  });

  testWidgets('iOS cancelled edge swipe keeps keyboard and page', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final router = await _openForm(tester);

    await tester.timedDragFrom(
      const Offset(2, 300),
      const Offset(25, 0),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/form');
    expect(tester.testTextInput.isVisible, isTrue);
    debugDefaultTargetPlatformOverride = null;
  });
}
