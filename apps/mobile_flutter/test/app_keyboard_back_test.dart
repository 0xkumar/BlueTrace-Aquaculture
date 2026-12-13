import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/widgets/keyboard_back_navigation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _input = ValueKey('route-keyboard-input');

void main() {
  for (final kind in ['page', 'dialog', 'sheet', 'replacement']) {
    testWidgets(
      'keyboard Back stays on an imperative $kind before closing it',
      (tester) async {
        final observer = KeyboardBackObserver();
        addTearDown(observer.dispose);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpWidget(
          MaterialApp(
            theme: AquaTheme.light,
            navigatorObservers: [observer],
            builder: (context, child) => KeyboardBackBoundary(child: child!),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () {
                    const field = TextField(key: _input);
                    switch (kind) {
                      case 'dialog':
                        showDialog<void>(
                          context: context,
                          builder: (_) => const AlertDialog(content: field),
                        );
                      case 'sheet':
                        showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => const Padding(
                            padding: EdgeInsets.all(32),
                            child: field,
                          ),
                        );
                      default:
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                const Scaffold(body: SafeArea(child: field)),
                          ),
                        );
                    }
                  },
                  child: const Text('Open form'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open form'));
        await tester.pumpAndSettle();
        if (kind == 'replacement') {
          Navigator.of(tester.element(find.byKey(_input))).pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(
                body: SafeArea(child: TextField(key: _input)),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }
        await tester.showKeyboard(find.byKey(_input));
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isTrue);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(_input), findsOneWidget);
        expect(tester.testTextInput.isVisible, isFalse);
        expect(
          tester
              .widget<EditableText>(
                find.descendant(
                  of: find.byKey(_input),
                  matching: find.byType(EditableText),
                ),
              )
              .focusNode
              .hasFocus,
          isFalse,
        );

        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(_input), findsNothing);
        expect(find.text('Open form'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'iOS keyboard swipe works on an imperative page without PageNavigation',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      addTearDown(tester.view.resetViewInsets);
      final observer = KeyboardBackObserver();
      addTearDown(observer.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AquaTheme.light,
          navigatorObservers: [observer],
          builder: (context, child) => KeyboardBackBoundary(child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const Scaffold(
                      body: SafeArea(child: TextField(key: _input)),
                    ),
                  ),
                ),
                child: const Text('Open form'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open form'));
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byKey(_input));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(2, 300), const Offset(500, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(_input), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.timedDragFrom(
        const Offset(2, 300),
        const Offset(700, 0),
        const Duration(milliseconds: 400),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(_input), findsNothing);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
      await tester.pumpWidget(const SizedBox());
    },
  );
}
