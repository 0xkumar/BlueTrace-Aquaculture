import 'package:aqualedger_mobile/core/widgets/session_draft.dart';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_edit_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/core/widgets/keyboard_back_navigation.dart';
import 'package:aqualedger_mobile/features/farmer/quick_cycle_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pond_edit_screen_test.dart' as support;

Future<void> choose<T>(WidgetTester tester, String label) async {
  final field = find.byType(AquaDropdownFormField<T>);
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> openCycle(
  WidgetTester tester,
  support.EditRepositoryFixture repository,
) async {
  tester.view.physicalSize = const Size(390, 1300);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final observer = KeyboardBackObserver();
  addTearDown(observer.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pondEditRepositoryProvider.overrideWithValue(repository),
        seedFarmsProvider.overrideWith(
          (ref) async => const [FarmChoice('farm', 'Blue Farm')],
        ),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => Consumer(
          builder: (_, ref, _) => SessionDraftScope(
            store: ref.watch(sessionDraftStoreProvider),
            child: child!,
          ),
        ),
        navigatorObservers: [observer],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<bool>(
                  builder: (_) => QuickCycleScreen(
                    pondId: 'pond',
                    editCycle: true,
                    now: () => DateTime.utc(2026, 10, 31, 6),
                  ),
                ),
              ),
              child: const Text('Pond overview'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Pond overview'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'saved cycle opens locked, unlocks in place and keeps selections',
    (tester) async {
      final saved = support.editContext();
      saved.cycle!['species'] = 'TIGER';
      await openCycle(
        tester,
        support.EditRepositoryFixture(savedContext: saved),
      );
      final seed = find.byKey(const ValueKey('cycle-total-seed'));
      final feed = find.byKey(const ValueKey('cycle-previous-feed'));
      expect(tester.widget<TextField>(seed).controller!.text, '100000');
      expect(tester.widget<TextField>(seed).enabled, isFalse);
      expect(tester.widget<TextField>(feed).controller!.text, '12.5');
      expect(tester.widget<TextField>(feed).enabled, isFalse);
      expect(find.text('Blue Farm'), findsOneWidget);
      expect(find.text('North Pond'), findsOneWidget);
      expect(find.text('01 Oct 2026'), findsOneWidget);
      expect(find.text('Crop 2026'), findsNothing);
      expect(find.text('Coastal Hatchery'), findsOneWidget);
      expect(find.text('Tiger'), findsOneWidget);
      expect(
        tester
            .widget<AquaDropdownFormField<int>>(
              find.byType(AquaDropdownFormField<int>),
            )
            .onChanged,
        isNull,
      );
      expect(find.textContaining('through 2 Oct 2026'), findsOneWidget);
      expect(find.textContaining('through yesterday'), findsNothing);
      await support.unlockCycle(tester);
      expect(tester.widget<TextField>(seed).enabled, isTrue);
      expect(tester.widget<TextField>(seed).controller!.text, '100000');
      expect(tester.widget<TextField>(feed).controller!.text, '12.5');
      expect(find.text('Save changes'), findsOneWidget);
      expect(find.text('Coastal Hatchery'), findsOneWidget);
      await choose<Species>(tester, 'Vannamei');
      expect(
        tester
            .widget<AquaDropdownFormField<Species>>(
              find.byType(AquaDropdownFormField<Species>),
            )
            .items
            .map((item) => item.value),
        contains(Species.tiger),
      );
      await choose<Species>(tester, 'Tiger');
      expect(find.text('Tiger'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final withPreviousFeed in [true, false]) {
    testWidgets(
      'tray-only 4 to 2 save preserves all other values (backfill $withPreviousFeed)',
      (tester) async {
        final saved = support.editContext();
        if (!withPreviousFeed) {
          saved.cycle!['previous_feed_kg'] = null;
          saved.cycle!['previous_feed_through'] = null;
        }
        final repository = support.EditRepositoryFixture(
          savedContext: saved,
          succeed: true,
        );
        await openCycle(tester, repository);
        await support.unlockCycle(tester);
        expect(
          find.byKey(const ValueKey('cycle-previous-feed')),
          withPreviousFeed ? findsOneWidget : findsNothing,
        );
        await choose<int>(tester, '2');
        await tester.tap(find.byKey(const ValueKey('start-cycle')));
        await tester.pumpAndSettle();
        final draft = repository.edits.single;
        expect(draft.pondId, 'pond');
        expect(draft.cropId, 'crop');
        expect(draft.trays, 2);
        expect(draft.totalSeed, 100000);
        expect(draft.stockingDate, DateTime(2026, 10, 1));
        expect(draft.batchMonth, DateTime(2026, 10, 1));
        expect(draft.hatchery, 'Coastal Hatchery');
        expect(draft.species, 'VANNAMEI');
        expect(draft.previousFeedKg, withPreviousFeed ? 12.5 : null);
        expect(find.byType(QuickCycleScreen), findsNothing);
        expect(find.text('Pond overview'), findsOneWidget);
        expect(find.text('Discard changes?'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('Cancel restores the saved values and locks the form again', (
    tester,
  ) async {
    final repository = support.EditRepositoryFixture();
    await support.pumpEditor(tester, repository);
    await tester.enterText(
      find.byKey(const ValueKey('cycle-total-seed')),
      '123000',
    );
    await choose<int>(tester, '2');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    final seed = tester.widget<TextField>(
      find.byKey(const ValueKey('cycle-total-seed')),
    );
    expect(seed.controller!.text, '100000');
    expect(seed.enabled, isFalse);
    expect(
      tester
          .widget<AquaDropdownFormField<int>>(
            find.byType(AquaDropdownFormField<int>),
          )
          .initialValue,
      4,
    );
    expect(repository.edits, isEmpty);
    await support.unlockCycle(tester);
    expect(seed.controller!.text, '100000');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Back closes keyboard first, then retains unsaved cycle changes for reopening',
    (tester) async {
      addTearDown(tester.view.resetViewInsets);
      final repository = support.EditRepositoryFixture();
      await openCycle(tester, repository);
      await support.unlockCycle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('cycle-total-seed')),
        '120000',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(QuickCycleScreen), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.text('Discard changes?'), findsNothing);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.byType(QuickCycleScreen), findsNothing);
      expect(find.text('Pond overview'), findsOneWidget);
      await tester.tap(find.text('Pond overview'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('cycle-total-seed')))
            .controller!
            .text,
        '120000',
      );
      expect(repository.edits, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
