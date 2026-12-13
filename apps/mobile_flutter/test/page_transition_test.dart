import 'package:aqualedger_mobile/app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _sourceKey = ValueKey('navigation-source');
const _destinationKey = ValueKey('navigation-destination');

void _setPhoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _screen(Key key, String title) => Scaffold(
  key: key,
  appBar: AppBar(title: Text(title)),
  body: const SizedBox.expand(),
);

void _expectDestinationFullyOpen(WidgetTester tester) {
  final destination = find.byKey(_destinationKey);
  expect(destination.hitTestable(), findsOneWidget);
  expect(tester.getRect(destination), const Rect.fromLTWH(0, 0, 390, 844));
  final route = ModalRoute.of(tester.element(destination))!;
  expect(route.transitionDuration, Duration.zero);
  expect(route.reverseTransitionDuration, Duration.zero);
  expect(route.animation!.isCompleted, isTrue);
}

void main() {
  testWidgets(
    'Android router pages open fully on their first frame and preserve pop results and Back',
    (tester) async {
      _setPhoneSize(tester);
      final router = GoRouter(
        initialLocation: '/source',
        routes: [
          GoRoute(
            path: '/source',
            pageBuilder: (_, state) => MaterialPage<void>(
              key: state.pageKey,
              child: _screen(_sourceKey, 'Source'),
            ),
          ),
          GoRoute(
            path: '/destination',
            pageBuilder: (_, state) => MaterialPage<String>(
              key: state.pageKey,
              child: _screen(_destinationKey, 'Destination'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          theme: AquaTheme.light.copyWith(platform: TargetPlatform.android),
          routerConfig: router,
        ),
      );
      await tester.pumpAndSettle();

      final result = router.push<String>('/destination');
      await tester.pump();
      _expectDestinationFullyOpen(tester);

      router.pop('saved');
      await tester.pump();
      expect(await result, 'saved');
      expect(router.state.uri.path, '/source');
      expect(find.byKey(_sourceKey).hitTestable(), findsOneWidget);
      expect(find.byKey(_destinationKey), findsNothing);

      final backResult = router.push<String>('/destination');
      await tester.pump();
      _expectDestinationFullyOpen(tester);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(await backResult, isNull);
      expect(router.state.uri.path, '/source');
      expect(find.byKey(_sourceKey).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Android direct MaterialPageRoute screens open fully on their first frame and preserve pop results and Back',
    (tester) async {
      _setPhoneSize(tester);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          theme: AquaTheme.light.copyWith(platform: TargetPlatform.android),
          navigatorKey: navigator,
          home: _screen(_sourceKey, 'Source'),
        ),
      );
      await tester.pumpAndSettle();

      final result = navigator.currentState!.push<String>(
        MaterialPageRoute<String>(
          builder: (_) => _screen(_destinationKey, 'Destination'),
        ),
      );
      await tester.pump();
      _expectDestinationFullyOpen(tester);

      navigator.currentState!.pop('saved');
      await tester.pump();
      expect(await result, 'saved');
      expect(find.byKey(_sourceKey).hitTestable(), findsOneWidget);
      expect(find.byKey(_destinationKey), findsNothing);

      final backResult = navigator.currentState!.push<String>(
        MaterialPageRoute<String>(
          builder: (_) => _screen(_destinationKey, 'Destination'),
        ),
      );
      await tester.pump();
      _expectDestinationFullyOpen(tester);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(await backResult, isNull);
      expect(find.byKey(_sourceKey).hitTestable(), findsOneWidget);
      expect(find.byKey(_destinationKey), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
