import 'dart:async';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/domain/pond_organization.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/create_pond_block_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PondSummary _pond(int index) => PondSummary(
  id: 'pond-$index',
  name: 'Pond $index',
  species: Species.vannamei,
  doc: 0,
  todayFeedKg: 0,
  latestCount: null,
  countAgeDays: null,
  estimatedBiomassKg: null,
  status: DataStatus.unstocked,
  farmId: 'farm-1',
);

Future<void> _open(
  WidgetTester tester, {
  required Future<void> Function(String, Set<String>) onCreate,
  List<PondSummary> ponds = const [],
  List<PondBlock> blocks = const [],
  void Function(bool?)? onClose,
  double textScale = 1,
  PondBlock? block,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AquaTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              final result = block == null
                  ? await openCreatePondBlockPage(
                      context,
                      ponds: ponds,
                      blocks: blocks,
                      onCreate: onCreate,
                    )
                  : await openEditPondBlockPage(
                      context,
                      ponds: ponds,
                      blocks: blocks,
                      block: block,
                      onSave: onCreate,
                    );
              onClose?.call(result);
            },
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'editing prefills the name and ponds and locks only other blocks',
    (tester) async {
      const block = PondBlock(id: 'a', name: 'Block A', pondIds: {'pond-1'});
      var attempts = 0;
      Set<String>? saved;
      await _open(
        tester,
        block: block,
        ponds: [_pond(1), _pond(2), _pond(3)],
        blocks: [
          block,
          const PondBlock(id: 'b', name: 'Block B', pondIds: {'pond-3'}),
        ],
        onCreate: (name, ids) async {
          attempts++;
          expect(name, 'Renamed block');
          expect(ids, {'pond-2'});
          if (attempts == 1) throw const FormatException('Please retry');
          saved = ids;
        },
      );
      expect(find.text('Edit Block'), findsOneWidget);
      expect(find.text('Save Changes'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('create-block-name')),
            )
            .controller!
            .text,
        'Block A',
      );
      final own = find.byKey(const ValueKey('block-pond-pond-1'));
      expect(tester.widget<CheckboxListTile>(own).value, isTrue);
      expect(tester.widget<CheckboxListTile>(own).onChanged, isNotNull);
      expect(
        tester
            .widget<ListTile>(find.byKey(const ValueKey('block-pond-pond-3')))
            .enabled,
        isFalse,
      );
      await tester.tap(own);
      await tester.tap(find.byKey(const ValueKey('block-pond-pond-2')));
      await tester.enterText(
        find.byKey(const ValueKey('create-block-name')),
        'Renamed block',
      );
      await tester.tap(find.byKey(const ValueKey('create-block-save')));
      await tester.pumpAndSettle();
      expect(find.text('Please retry'), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(own).value, isFalse);
      expect(find.text('1 selected'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('create-block-save')));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(saved, {'pond-2'});
      expect(find.text('Open'), findsOneWidget);
    },
  );

  testWidgets('opens a full page and Back returns without creating a block', (
    tester,
  ) async {
    var creates = 0;
    var returned = false;
    await _open(
      tester,
      ponds: [_pond(1)],
      onCreate: (_, _) async => creates++,
      onClose: (result) {
        returned = true;
        expect(result, isNull);
      },
    );
    final screen = tester.element(find.byType(CreatePondBlockScreen));
    final route = ModalRoute.of(screen)!;
    expect(route, isA<MaterialPageRoute<bool>>());
    expect(route.settings.name, '/farmer/create-block');
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byIcon(Icons.close), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('create-block-name')),
      'Draft block',
    );
    await tester.tap(find.byKey(const ValueKey('block-pond-pond-1')));
    await tester.tap(find.byKey(const ValueKey('create-block-back')));
    await tester.pumpAndSettle();
    expect(find.byType(CreatePondBlockScreen), findsNothing);
    expect(find.text('Open'), findsOneWidget);
    expect(creates, 0);
    expect(returned, isTrue);
  });

  testWidgets(
    'searches 50 ponds at large text with keyboard and saves selection',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      String? savedName;
      Set<String>? savedIds;
      bool? closed;
      await _open(
        tester,
        ponds: List.generate(50, (i) => _pond(i + 1)),
        textScale: 1.5,
        onCreate: (name, ids) async {
          savedName = name;
          savedIds = ids;
        },
        onClose: (value) => closed = value,
      );
      await tester.enterText(
        find.byKey(const ValueKey('create-block-name')),
        '  Block A  ',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      final search = find.byKey(const ValueKey('create-block-search'));
      await tester.ensureVisible(search);
      await tester.enterText(search, 'Pond 50');
      await tester.pumpAndSettle();
      final checkbox = find.byKey(const ValueKey('block-pond-pond-50'));
      await tester.ensureVisible(checkbox);
      await tester.tap(checkbox);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('create-block-save')));
      await tester.pumpAndSettle();
      expect(savedName, 'Block A');
      expect(savedIds, {'pond-50'});
      expect(closed, isTrue);
      expect(find.byKey(const ValueKey('create-block-name')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'prevents assigned ponds and preserves input after a save error',
    (tester) async {
      var attempts = 0;
      Set<String>? savedIds;
      await _open(
        tester,
        ponds: [_pond(1), _pond(2)],
        blocks: const [
          PondBlock(
            id: 'block-old',
            name: 'Existing Block',
            pondIds: {'pond-1'},
          ),
        ],
        onCreate: (_, ids) async {
          attempts++;
          if (attempts == 1) {
            throw const FormatException(
              'A block with this name already exists.',
            );
          }
          savedIds = ids;
        },
      );
      await tester.tap(find.byKey(const ValueKey('create-block-save')));
      await tester.pumpAndSettle();
      expect(find.text('Enter a block name.'), findsOneWidget);
      expect(attempts, 0);
      await tester.enterText(
        find.byKey(const ValueKey('create-block-name')),
        'Block A',
      );
      final assigned = find.byKey(const ValueKey('block-pond-pond-1'));
      await tester.ensureVisible(assigned);
      await tester.pumpAndSettle();
      expect(tester.widget<ListTile>(assigned).enabled, isFalse);
      expect(tester.widget<ListTile>(assigned).onTap, isNull);
      expect(
        find.descendant(of: assigned, matching: find.byType(Checkbox)),
        findsNothing,
      );
      expect(find.textContaining('Already in Existing Block'), findsOneWidget);
      final available = find.byKey(const ValueKey('block-pond-pond-2'));
      await tester.ensureVisible(available);
      await tester.pumpAndSettle();
      await tester.tap(available);
      await tester.tap(find.byKey(const ValueKey('create-block-save')));
      await tester.pumpAndSettle();
      expect(
        find.text('A block with this name already exists.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('create-block-name')),
            )
            .controller!
            .text,
        'Block A',
      );
      await tester.tap(find.byKey(const ValueKey('create-block-save')));
      await tester.pumpAndSettle();
      expect(savedIds, {'pond-2'});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'assigned ponds follow available ponds and stay locked during search',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _open(
        tester,
        ponds: [_pond(1), _pond(2), _pond(3), _pond(4)],
        blocks: const [
          PondBlock(
            id: 'existing',
            name: 'Block B',
            pondIds: {'pond-1', 'pond-3'},
          ),
        ],
        onCreate: (_, _) async => fail('This test should not save'),
      );
      Finder pond(int id) => find.byKey(ValueKey('block-pond-pond-$id'));
      expect(
        tester.getTopLeft(pond(2)).dy,
        lessThan(tester.getTopLeft(pond(4)).dy),
      );
      expect(
        tester.getTopLeft(pond(4)).dy,
        lessThan(tester.getTopLeft(pond(1)).dy),
      );
      expect(
        tester.getTopLeft(pond(1)).dy,
        lessThan(tester.getTopLeft(pond(3)).dy),
      );
      expect(find.text('Already in a block'), findsOneWidget);
      expect(find.text('These ponds cannot be added.'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsNWidgets(2));
      await tester.tap(pond(1));
      expect(find.text('0 selected'), findsOneWidget);
      await tester.tap(pond(4));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('create-block-search')),
        'Pond 1',
      );
      await tester.pumpAndSettle();
      expect(pond(4), findsNothing);
      expect(tester.widget<ListTile>(pond(1)).enabled, isFalse);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(find.text('1 selected'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('create-block-search')),
        '',
      );
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(pond(4)).value, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('allows empty blocks and prevents dismissing a pending save', (
    tester,
  ) async {
    final pending = Completer<void>();
    var attempts = 0;
    await _open(
      tester,
      onCreate: (_, ids) {
        attempts++;
        expect(ids, isEmpty);
        return pending.future;
      },
    );
    await tester.enterText(
      find.byKey(const ValueKey('create-block-name')),
      'Block A',
    );
    final save = find.byKey(const ValueKey('create-block-save'));
    await tester.tap(save);
    await tester.pump();
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('create-block-back')))
          .onPressed,
      isNull,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Saving…'), findsOneWidget);
    expect(attempts, 1);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('create-block-name')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
