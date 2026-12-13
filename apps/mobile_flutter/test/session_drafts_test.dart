import 'package:aqualedger_mobile/core/data/session_drafts.dart';
import 'package:aqualedger_mobile/core/data/session_provider.dart';
import 'package:aqualedger_mobile/core/widgets/session_draft.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('draft stores expire permanently and cannot resurrect old values', () {
    final first = SessionDraftStore();
    final value = SessionDraftSnapshot(text: {'name': 'Pond A'}, values: {});
    first.write('pond/new', value);
    expect(first.read('pond/new')!.text['name'], 'Pond A');
    final restarted = SessionDraftStore();
    expect(restarted.read('pond/new'), isNull);
    first.expire();
    first.write('pond/new', value);
    expect(first.read('pond/new'), isNull);
    expect(first.active, isFalse);
  });

  test(
    'account changes replace and expire the previous session store',
    () async {
      final container = ProviderContainer(
        overrides: [authUserIdProvider.overrideWithValue('farmer-a')],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        sessionDraftStoreProvider,
        (_, _) {},
      );
      addTearDown(subscription.close);
      final first = container.read(sessionDraftStoreProvider);
      first.write(
        'pond/new',
        SessionDraftSnapshot(text: {'name': 'A'}, values: {}),
      );
      container.updateOverrides([
        authUserIdProvider.overrideWithValue('farmer-b'),
      ]);
      await container.pump();
      final second = container.read(sessionDraftStoreProvider);
      expect(identical(first, second), isFalse);
      expect(first.active, isFalse);
      expect(second.read('pond/new'), isNull);
      container.updateOverrides([authUserIdProvider.overrideWithValue(null)]);
      await container.pump();
      expect(second.active, isFalse);
    },
  );

  test('completion clears a closed form without erasing a newer draft', () {
    final store = SessionDraftStore();
    final submitted = SessionDraftSnapshot(
      text: {'quantity': '12'},
      values: {},
    );
    final generation = store.generation('feed');
    store.write('feed', submitted, generation: generation);
    store.complete('feed', submitted);
    expect(store.read('feed'), isNull);
    store.write('feed', submitted, generation: generation);
    expect(store.read('feed'), isNull);
    final newer = SessionDraftSnapshot(text: {'quantity': '15'}, values: {});
    store.write('feed', newer, generation: generation);
    store.complete('feed', submitted);
    expect(store.read('feed')!.text['quantity'], '15');
    store.write('feed', submitted, generation: store.generation('feed'));
    expect(store.read('feed')!.text['quantity'], '12');
  });

  test(
    'same-user authentication updates keep the current draft store',
    () async {
      final container = ProviderContainer(
        overrides: [authUserIdProvider.overrideWithValue('farmer-a')],
      );
      addTearDown(container.dispose);
      final sub = container.listen(sessionDraftStoreProvider, (_, _) {});
      addTearDown(sub.close);
      final store = container.read(sessionDraftStoreProvider);
      container.updateOverrides([
        authUserIdProvider.overrideWithValue('farmer-a'),
      ]);
      await container.pump();
      expect(container.read(sessionDraftStoreProvider), same(store));
      expect(store.active, isTrue);
    },
  );

  testWidgets('text and selections survive leaving and recreating a page', (
    tester,
  ) async {
    final store = SessionDraftStore();
    Future<void> show(String key) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SessionDraftScope(
            store: store,
            child: _DraftForm(key: ValueKey(key), identity: key),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show('pond-a');
    await tester.enterText(find.byType(TextField), 'Unfinished pond');
    await tester.tap(find.byType(Switch));
    await show('pond-b');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    await tester.enterText(find.byType(TextField), 'Second pond');
    await show('pond-a');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Unfinished pond',
    );
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await show('pond-b');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Second pond',
    );
    await show('pond-a');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    expect(store.read('pond-a'), isNull);
    expect(tester.takeException(), isNull);
  });
}

class _DraftForm extends StatefulWidget {
  const _DraftForm({super.key, required this.identity});
  final String identity;
  @override
  State<_DraftForm> createState() => _DraftFormState();
}

class _DraftFormState extends State<_DraftForm>
    with SessionDraftMixin<_DraftForm> {
  final text = TextEditingController();
  bool selected = false;
  @override
  String get sessionDraftKey => widget.identity;
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'text': text,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<bool>(
      'selected',
      () => selected,
      (value) => selected = value,
    ),
  ];
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        TextField(controller: text),
        Switch(
          value: selected,
          onChanged: (value) => setState(() => selected = value),
        ),
        TextButton(onPressed: clearSessionDraft, child: const Text('Save')),
      ],
    ),
  );
}
