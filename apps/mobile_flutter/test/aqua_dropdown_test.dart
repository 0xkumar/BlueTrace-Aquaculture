import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'empty selector calls its action without choosing a value or opening a menu',
    (tester) async {
      var taps = 0, changes = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AquaDropdownFormField<String>(
              key: const ValueKey('empty-choice'),
              items: const [],
              hint: const Text('Choose product'),
              onEmptyTap: () => taps++,
              onChanged: (_) => changes++,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('empty-choice')));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(changes, 0);
      expect(find.byType(PopupMenuItem), findsNothing);
      expect(
        tester
            .state<FormFieldState<String>>(
              find.byKey(const ValueKey('empty-choice')),
            )
            .value,
        isNull,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AquaDropdownFormField<String>(
              key: const ValueKey('disabled-choice'),
              items: const [],
              hint: const Text('Choose product'),
              onEmptyTap: () => taps++,
              onChanged: null,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('disabled-choice')));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('late selection reopens below the field with a scrolling list', (
    tester,
  ) async {
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.fromLTRB(24, 72, 24, 0),
            child: StatefulBuilder(
              builder: (context, setState) => AquaDropdownFormField<String>(
                initialValue: selected,
                decoration: const InputDecoration(
                  labelText: 'Destination pond',
                ),
                menuMaxHeight: 240,
                items: [
                  for (var i = 1; i <= 14; i++)
                    DropdownMenuItem(value: 'Pond $i', child: Text('Pond $i')),
                ],
                onChanged: (value) => setState(() => selected = value),
              ),
            ),
          ),
        ),
      ),
    );
    final field = find.byType(AquaDropdownFormField<String>);
    await tester.tap(field);
    await tester.pumpAndSettle();
    final menuTop = tester
        .getTopLeft(
          find.byWidgetPredicate((widget) => widget is PopupMenuItem).first,
        )
        .dy;
    expect(menuTop, greaterThan(tester.getBottomLeft(field).dy));
    await tester.scrollUntilVisible(
      find.text('Pond 14'),
      160,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Pond 14'));
    await tester.pumpAndSettle();
    expect(selected, 'Pond 14');

    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(
      tester
          .getTopLeft(
            find.byWidgetPredicate((widget) => widget is PopupMenuItem).first,
          )
          .dy,
      closeTo(menuTop, .1),
    );
    expect(find.text('Pond 1').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'low fields use a scrollable sheet and preserve disabled options',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: AquaDropdownFormField<String>(
                decoration: const InputDecoration(labelText: 'Destination'),
                items: const [
                  DropdownMenuItem(
                    value: 'unavailable',
                    enabled: false,
                    child: Text('Unavailable pond'),
                  ),
                  DropdownMenuItem(value: 'ready', child: Text('Ready pond')),
                ],
                onChanged: (value) => selected = value,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(AquaDropdownFormField<String>));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tap(find.text('Unavailable pond'));
      await tester.pumpAndSettle();
      expect(selected, isNull);
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tap(find.text('Ready pond'));
      await tester.pumpAndSettle();
      expect(selected, 'ready');
      expect(find.byType(BottomSheet), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'form validation, external value changes and reset stay in sync',
    (tester) async {
      final key = GlobalKey<FormState>();
      String? selected;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Form(
              key: key,
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return AquaDropdownFormField<String>(
                    initialValue: selected,
                    validator: (value) =>
                        value == null ? 'Choose a pond' : null,
                    items: const [
                      DropdownMenuItem(value: 'one', child: Text('First pond')),
                      DropdownMenuItem(
                        value: 'two',
                        child: Text('Second pond'),
                      ),
                    ],
                    onChanged: (value) => rebuild(() => selected = value),
                  );
                },
              ),
            ),
          ),
        ),
      );
      expect(key.currentState!.validate(), isFalse);
      await tester.pumpAndSettle();
      expect(find.text('Choose a pond'), findsOneWidget);
      rebuild(() => selected = 'two');
      await tester.pumpAndSettle();
      expect(find.text('Second pond'), findsOneWidget);
      expect(key.currentState!.validate(), isTrue);
      rebuild(() => selected = null);
      await tester.pumpAndSettle();
      key.currentState!.reset();
      await tester.pumpAndSettle();
      expect(find.text('Second pond'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'nullable options can be selected and disabled fields stay closed',
    (tester) async {
      int? selected = 2026;
      bool enabled = true;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return AquaDropdownFormField<int?>(
                  initialValue: selected,
                  items: const [
                    DropdownMenuItem(value: null, child: Text('All years')),
                    DropdownMenuItem(value: 2026, child: Text('2026')),
                  ],
                  onChanged: enabled
                      ? (value) => rebuild(() => selected = value)
                      : null,
                );
              },
            ),
          ),
        ),
      );
      final field = find.byType(AquaDropdownFormField<int?>);
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text('All years'));
      await tester.pumpAndSettle();
      expect(selected, isNull);
      expect(find.text('All years'), findsOneWidget);
      rebuild(() => enabled = false);
      await tester.pumpAndSettle();
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate((widget) => widget is PopupMenuItem),
        findsNothing,
      );
    },
  );
}
