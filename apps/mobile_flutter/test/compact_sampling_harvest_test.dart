import 'dart:convert';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_record_forms.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'record_form_test_support.dart';

Future<void> pumpCompact(
  WidgetTester tester,
  QuickInputKind kind, {
  double width = 390,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        quickInputRepositoryProvider.overrideWithValue(
          QuickInputRepository(demo: true),
        ),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: QuickRecordForm(pond: testRecordPond(), kind: kind),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(seedRecordPond);
  testWidgets('Close Cycle guidance appears only for a full harvest', (
    tester,
  ) async {
    await pumpCompact(tester, QuickInputKind.harvest);
    const guidance =
        'Save the harvest, then use Close Cycle when cultivation is finished.';
    expect(find.text(guidance), findsNothing);
    await tester.tap(find.text('Full harvest'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(guidance));
    expect(find.text(guidance), findsOneWidget);
    await tester.ensureVisible(find.text('Partial'));
    await tester.tap(find.text('Partial'));
    await tester.pumpAndSettle();
    expect(find.text(guidance), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'cancelling a sampling date keeps the completed count unfocused',
    (tester) async {
      await pumpCompact(tester, QuickInputKind.sampling);
      final count = find.byKey(const ValueKey('quick-record-count per kg'));
      await tester.enterText(count, '80');
      await tester.pumpAndSettle();
      final input = tester.widget<EditableText>(
        find.descendant(of: count, matching: find.byType(EditableText)),
      );
      expect(input.focusNode.hasFocus, isTrue);
      await tester.tap(
        find.byKey(const ValueKey('quick-record-date-sampling')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(count).controller!.text, '80');
      expect(input.focusNode.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
    },
  );

  testWidgets('moving between sampling inputs keeps normal text editing', (
    tester,
  ) async {
    await pumpCompact(tester, QuickInputKind.sampling);
    final count = find.byKey(const ValueKey('quick-record-count per kg'));
    final notes = find.byKey(const ValueKey('quick-record-notes'));
    await tester.enterText(count, '80');
    await tester.tap(notes);
    await tester.pumpAndSettle();
    final input = tester.widget<EditableText>(
      find.descendant(of: notes, matching: find.byType(EditableText)),
    );
    expect(input.focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(notes, 'Sampling completed');
    await tester.tap(count);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(count).controller!.text, '80');
    expect(
      tester.widget<TextField>(notes).controller!.text,
      'Sampling completed',
    );
    expect(input.focusNode.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets(
    'Sampling has full-width compact controls matching Feed and retains weight calculation',
    (tester) async {
      await pumpRecordForm(tester);
      final fieldHeight = tester.getSize(recordQuantity()).height;
      final dateHeight = tester
          .getSize(find.byKey(const ValueKey('feed-date')))
          .height;
      await tester.pumpWidget(const SizedBox());
      await pumpCompact(tester, QuickInputKind.sampling);
      final count = find.byKey(const ValueKey('quick-record-count per kg'));
      expect(find.text('Date'), findsOneWidget);
      expect(find.text('Average Shrimp Weight (gms)'), findsOneWidget);
      expect(tester.getSize(count).width, 358);
      expect(tester.getSize(count).height, fieldHeight);
      expect(
        tester
            .getSize(find.byKey(const ValueKey('quick-record-date-sampling')))
            .height,
        dateHeight,
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('quick-record-notes'))).height,
        fieldHeight,
      );
      await tester.enterText(count, '80');
      await tester.pump();
      expect(find.text('12.500'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Harvest compact controls retain type, price, buyer and notes when saved',
    (tester) async {
      await pumpCompact(tester, QuickInputKind.harvest);
      expect(find.text('Harvest Date'), findsOneWidget);
      expect(find.text('Partial'), findsOneWidget);
      expect(find.text('Full harvest'), findsOneWidget);
      for (final entry in {
        'harvest weight': '125',
        'count per kg': '40',
        'price per kg': '250',
      }.entries) {
        final field = find.byKey(ValueKey('quick-record-${entry.key}'));
        expect(tester.getSize(field).height, 40);
        await tester.enterText(field, entry.value);
        await tester.pump();
      }
      expect(find.text('₹31250.00'), findsOneWidget);
      final buyer = find.byWidgetPredicate(
        (w) => w is TextField && w.key == null && w.maxLines == 1,
      );
      await tester.ensureVisible(buyer);
      await tester.enterText(buyer, 'Buyer A');
      final notes = find.byWidgetPredicate(
        (w) => w is TextField && w.maxLines == 3,
      );
      await tester.ensureVisible(notes);
      await tester.enterText(notes, 'Partial harvest');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final rows = (await SharedPreferences.getInstance()).getStringList(
        'aqualedger.demo.pond_harvest_records.v1',
      )!;
      final row = jsonDecode(rows.single);
      expect(row['weight_kg'], 125);
      expect(row['total_price'], 31250);
      expect(row['buyer_name'], 'Buyer A');
      expect(row['notes'], 'Partial harvest');
      expect(row['is_partial'], isTrue);
      expect(tester.takeException(), isNull);
    },
  );
  for (final kind in [QuickInputKind.sampling, QuickInputKind.harvest]) {
    testWidgets(
      '${kind.name} remains usable on a narrow phone with larger text',
      (tester) async {
        await pumpCompact(tester, kind, width: 320, scale: 1.4);
        await tester.drag(find.byType(ListView), const Offset(0, -900));
        await tester.pumpAndSettle();
        expect(find.text('Notes (Optional)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
