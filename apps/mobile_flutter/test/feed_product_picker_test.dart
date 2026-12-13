import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/features/farmer/feed_product_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('search filters actual feeds and keeps manual entry available', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FeedProductSelection? selected;
    await tester.pumpWidget(
      MaterialApp(
        theme: AquaTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                selected = await showFeedProductPicker(
                  context,
                  selectedId: null,
                  options: const [
                    FeedProductOption(id: 'avanti', name: 'Avanti Feed 2'),
                    FeedProductOption(id: 'cp', name: 'CP Feed 3'),
                    FeedProductOption(
                      id: '__manual_feed__',
                      name: 'Enter manually',
                    ),
                  ],
                );
              },
              child: const Text('Choose'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.enterText(
      find.byKey(const ValueKey('feed-product-search')),
      'cP',
    );
    await tester.pumpAndSettle();
    expect(find.text('Avanti Feed 2'), findsNothing);
    expect(find.text('CP Feed 3'), findsOneWidget);
    expect(find.text('Enter manually'), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.view.resetViewInsets();
    await tester.tap(find.text('CP Feed 3'));
    await tester.pumpAndSettle();
    expect(selected?.id, 'cp');

    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(
      selected,
      isNull,
      reason: 'Closing cancels without resetting the existing product.',
    );
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(selected, isNotNull);
    expect(
      selected?.id,
      isNull,
      reason: 'Reset explicitly clears the product.',
    );
  });
}
