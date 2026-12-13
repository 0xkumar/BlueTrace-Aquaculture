import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/core/widgets/form_control_design.dart';
import 'package:aqualedger_mobile/core/widgets/inline_manual_input.dart';
import 'package:aqualedger_mobile/features/farmer/compact_record_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('normal controls match Store while search stays larger', (
    t,
  ) async {
    final controller = TextEditingController();
    final search = TextEditingController();
    addTearDown(controller.dispose);
    addTearDown(search.dispose);
    var selected = 'A';
    await t.pumpWidget(
      MaterialApp(
        theme: AquaTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  key: const Key('store'),
                  style: CompactRecordControls.value,
                  decoration: CompactRecordControls.storeInput('Product'),
                ),
                const TextField(
                  key: Key('normal'),
                  style: FormControlDesign.value,
                  decoration: InputDecoration(hintText: 'Product'),
                ),
                const TextField(
                  key: Key('labelled'),
                  style: FormControlDesign.value,
                  decoration: InputDecoration(labelText: 'Product'),
                ),
                TextField(
                  key: const Key('disabled'),
                  enabled: false,
                  style: FormControlDesign.value,
                  decoration: CompactRecordControls.input('Product'),
                ),
                InlineManualInput(
                  inputKey: const Key('manual'),
                  controller: controller,
                  enabled: true,
                  decoration: CompactRecordControls.input('Product'),
                  style: CompactRecordControls.value,
                  onSelectSaved: () {},
                ),
                AquaDropdownFormField<String>(
                  key: const Key('dropdown'),
                  initialValue: selected,
                  items: const [
                    DropdownMenuItem(value: 'A', child: Text('A')),
                    DropdownMenuItem(value: 'B', child: Text('B')),
                  ],
                  onChanged: (v) => setState(() => selected = v!),
                ),
                OutlinedButton(
                  key: const Key('date'),
                  style: CompactRecordControls.date,
                  onPressed: () {},
                  child: const Text('3 December 2026'),
                ),
                TextField(
                  key: const Key('search'),
                  controller: search,
                  style: FormControlDesign.value,
                  onChanged: (_) => setState(() {}),
                  decoration: FormControlDesign.search(
                    InputDecoration(
                      hintText: 'Search products',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: () => setState(search.clear),
                              icon: const Icon(Icons.close),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final height = t.getSize(find.byKey(const Key('store'))).height;
    expect(height, 40);
    for (final name in [
      'normal',
      'labelled',
      'disabled',
      'manual',
      'dropdown',
    ]) {
      expect(t.getSize(find.byKey(Key(name))).height, height, reason: name);
    }
    final dateSurface = find.descendant(
      of: find.byKey(const Key('date')),
      matching: find.byType(Material),
    );
    expect(t.getSize(dateSurface).height, height);
    final searchField = find.byKey(const Key('search'));
    expect(t.getSize(searchField).height, 48);
    await t.enterText(searchField, 'xyz');
    await t.pumpAndSettle();
    expect(t.getSize(searchField).height, 48);
    await t.tap(find.byTooltip('Clear search'));
    await t.pumpAndSettle();
    expect(search.text, isEmpty);
    expect(t.getSize(searchField).height, 48);
    await t.tap(find.byKey(const Key('dropdown')));
    await t.pumpAndSettle();
    await t.tap(find.text('B').last);
    await t.pumpAndSettle();
    expect(selected, 'B');
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'compact controls expand for text and validation on narrow phones',
    (t) async {
      t.view.physicalSize = const Size(320, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final form = GlobalKey<FormState>();
      await t.pumpWidget(
        MaterialApp(
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: Scaffold(
            body: Form(
              key: form,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextFormField(
                    key: const Key('validated'),
                    style: FormControlDesign.value,
                    decoration: const InputDecoration(
                      labelText: 'Product name',
                    ),
                    validator: (_) =>
                        'Please select a product before saving this record.',
                  ),
                  TextField(
                    key: const Key('notes'),
                    minLines: 3,
                    maxLines: 5,
                    style: FormControlDesign.value,
                    decoration: CompactRecordControls.input('Notes'),
                  ),
                  TextField(
                    key: const Key('large-search'),
                    style: FormControlDesign.value,
                    decoration: FormControlDesign.search(
                      const InputDecoration(
                        hintText: 'Search products',
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.getSize(find.byKey(const Key('notes'))).height, greaterThan(40));
      expect(
        t.getSize(find.byKey(const Key('large-search'))).height,
        greaterThanOrEqualTo(48),
      );
      expect(form.currentState!.validate(), isFalse);
      await t.pumpAndSettle();
      expect(
        find.text('Please select a product before saving this record.'),
        findsOneWidget,
      );
      expect(
        t.getSize(find.byKey(const Key('validated'))).height,
        greaterThan(40),
      );
      expect(t.takeException(), isNull);
    },
  );
}
