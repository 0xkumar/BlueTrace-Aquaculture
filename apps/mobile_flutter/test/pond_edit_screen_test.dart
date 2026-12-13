import 'dart:async';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_edit_repository.dart';
import 'package:aqualedger_mobile/features/farmer/pond_edit_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_cycle_screen.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

PondEditContext editContext({
  bool locked = false,
  int trays = 4,
}) => PondEditContext.fromJson({
  'pond': {
    'id': 'pond',
    'farm_id': 'farm',
    'name': 'North Pond',
    'area': 0.65,
    'area_unit': 'hectare',
    'depth': 1.5,
    'depth_unit': 'meters',
    'purchased_pl': 100000,
    'bonus_pl': 0,
  },
  'cycle': {
    'id': 'crop',
    'from_store': true,
    'total_seed': 100000,
    'stocking_date': '2026-10-01',
    'batch_month': '2026-10-01',
    'check_tray_count': trays,
    'hatchery_name': 'Coastal Hatchery',
    'species': 'VANNAMEI',
    'crop_name': 'Crop 2026',
    'previous_feed_kg': 12.5,
    'previous_feed_through': '2026-10-02',
  },
  'can_edit_stocking': !locked,
  'can_edit_previous_feed': !locked,
  'stocking_locked_reason': locked ? 'PL follows the nursery transfer.' : null,
  'store_balance': {'purchased_pl': 10000, 'bonus_pl': 1000, 'total_pl': 11000},
});

class EditRepositoryFixture extends PondEditRepository {
  EditRepositoryFixture({
    this.locked = false,
    this.succeed = false,
    this.trays = 4,
    this.savedContext,
  }) : super(demo: true);
  final bool locked;
  final bool succeed;
  final int trays;
  final PondEditContext? savedContext;
  final edits = <CycleEditDraft>[];
  final pondEdits = <PondDetailsDraft>[];
  Completer<void>? pending;
  bool failLoad = false;

  @override
  Future<PondEditContext> context(String pondId) async {
    if (failLoad) throw const FormatException('Owner access is required.');
    return savedContext ?? editContext(locked: locked, trays: trays);
  }

  @override
  Future<void> updateCycle(CycleEditDraft draft) async {
    edits.add(draft);
    if (succeed) return;
    if (pending != null) return pending!.future;
    throw const FormatException('Only 11,000 PL are available in Store.');
  }

  @override
  Future<void> updatePond(PondDetailsDraft draft) async {
    pondEdits.add(draft);
    throw const FormatException('Retry this save.');
  }
}

Future<void> pumpEditor(
  WidgetTester tester,
  EditRepositoryFixture repository, {
  bool pond = false,
  bool unlock = true,
  double width = 390,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 1300);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [pondEditRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: pond
            ? const EditPondScreen(pondId: 'pond')
            : QuickCycleScreen(
                editCycle: true,
                pondId: 'pond',
                now: () => DateTime.utc(2026, 10, 31, 6),
              ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (!pond && unlock && !repository.failLoad) await unlockCycle(tester);
}

Future<void> unlockCycle(WidgetTester tester) async {
  final button = find.byKey(const ValueKey('start-cycle'));
  expect(
    find.descendant(of: button, matching: find.text('Edit Cycle')),
    findsOneWidget,
  );
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'shared Start Cycle form updates the existing cycle and returns to its caller',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1300);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = EditRepositoryFixture(succeed: true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [pondEditRepositoryProvider.overrideWithValue(repository)],
          child: MaterialApp(
            theme: AquaTheme.light,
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
                  child: const Text('Open existing cycle'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open existing cycle'));
      await tester.pumpAndSettle();
      expect(find.byType(QuickCycleScreen), findsOneWidget);
      expect(
        tester
            .widget<AquaDropdownFormField<int>>(
              find.byType(AquaDropdownFormField<int>),
            )
            .items
            .map((item) => item.value),
        [1, 2, 3, 4],
      );
      expect(find.text('From Store'), findsNothing);
      await unlockCycle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('cycle-total-seed')),
        '105000',
      );
      await tester.tap(find.byKey(const ValueKey('start-cycle')));
      await tester.pumpAndSettle();
      expect(repository.edits.single.cropId, 'crop');
      expect(repository.edits.single.totalSeed, 105000);
      expect(repository.edits.single.trays, 4);
      expect(find.byType(QuickCycleScreen), findsNothing);
      expect(find.text('Open existing cycle'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('legacy tray counts are not silently reduced to four', (
    tester,
  ) async {
    final repository = EditRepositoryFixture(trays: 7);
    await pumpEditor(tester, repository);
    expect(
      tester
          .widget<AquaDropdownFormField<int>>(
            find.byType(AquaDropdownFormField<int>),
          )
          .initialValue,
      isNull,
    );
    expect(
      tester
          .widget<AquaDropdownFormField<int>>(
            find.byType(AquaDropdownFormField<int>),
          )
          .items
          .map((item) => item.value),
      [1, 2, 3, 4],
    );
    await tester.tap(find.byKey(const ValueKey('start-cycle')));
    await tester.pumpAndSettle();
    expect(repository.edits, isEmpty);
    expect(
      find.text('Enter total stocking PL and select 1–4 check trays.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'cycle form preloads values and explains preservation of past trays',
    (tester) async {
      await pumpEditor(tester, EditRepositoryFixture(), unlock: false);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('cycle-total-seed')))
            .controller!
            .text,
        '100000',
      );
      expect(
        tester
            .widget<AquaDropdownFormField<int>>(
              find.byType(AquaDropdownFormField<int>),
            )
            .initialValue,
        4,
      );
      expect(
        find.textContaining('Saved observations keep their original trays.'),
        findsOneWidget,
      );
      expect(find.text('Available in Store: 11,000 PL'), findsOneWidget);
      expect(find.byType(QuickCycleScreen), findsOneWidget);
      expect(find.text('Select Crop'), findsNothing);
      expect(find.text('Crop 2026'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unchanged retry reuses request and changed values get a fresh request',
    (tester) async {
      final repository = EditRepositoryFixture();
      await pumpEditor(tester, repository);
      await tester.enterText(
        find.byKey(const ValueKey('cycle-total-seed')),
        '120000',
      );
      await tester.tap(find.byKey(const ValueKey('start-cycle')));
      await tester.pumpAndSettle();
      expect(repository.edits.length, 1);
      expect(
        find.text('Only 11,000 PL are available in Store.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('start-cycle')));
      await tester.pumpAndSettle();
      expect(repository.edits[0].requestId, repository.edits[1].requestId);
      await tester.ensureVisible(find.byType(AquaDropdownFormField<int>));
      await tester.tap(find.byType(AquaDropdownFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('start-cycle')));
      await tester.pumpAndSettle();
      expect(
        repository.edits[2].requestId,
        isNot(repository.edits[0].requestId),
      );
      expect(repository.edits[2].trays, 2);
      expect(repository.edits[2].totalSeed, 120000);
    },
  );

  testWidgets(
    'pending cycle save disables controls and prevents duplicate submission',
    (tester) async {
      final repository = EditRepositoryFixture()..pending = Completer<void>();
      await pumpEditor(tester, repository);
      await tester.tap(find.byKey(const ValueKey('start-cycle')));
      await tester.pump();
      expect(
        tester
            .widget<AquaDropdownFormField<int>>(
              find.byType(AquaDropdownFormField<int>),
            )
            .onChanged,
        isNull,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('cycle-total-seed')))
            .enabled,
        isFalse,
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('start-cycle')))
            .onPressed,
        isNull,
      );
      expect(repository.edits.length, 1);
      repository.pending!.completeError(const FormatException('Try again.'));
      await tester.pumpAndSettle();
      expect(find.text('Try again.'), findsOneWidget);
      expect(
        tester
            .widget<AquaDropdownFormField<int>>(
              find.byType(AquaDropdownFormField<int>),
            )
            .onChanged,
        isNotNull,
      );
    },
  );

  testWidgets(
    'nursery stocking fields are locked while trays remain editable',
    (tester) async {
      await pumpEditor(tester, EditRepositoryFixture(locked: true));
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('cycle-total-seed')))
            .enabled,
        isFalse,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('cycle-stocking-date')),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<AquaDropdownFormField<int>>(
              find.byType(AquaDropdownFormField<int>),
            )
            .onChanged,
        isNotNull,
      );
      expect(find.text('PL follows the nursery transfer.'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('cycle-previous-feed')),
            )
            .enabled,
        isFalse,
      );
    },
  );

  testWidgets(
    'pond details preload original units and validate before saving',
    (tester) async {
      final repository = EditRepositoryFixture();
      await pumpEditor(tester, repository, pond: true);
      expect(find.text('Hectares'), findsOneWidget);
      expect(find.text('Meters'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('edit-pond-area')))
            .controller!
            .text,
        '0.65',
      );
      await tester.enterText(
        find.byKey(const ValueKey('edit-pond-depth')),
        '-1',
      );
      await tester.tap(find.byKey(const ValueKey('save-pond-edit')));
      await tester.pumpAndSettle();
      expect(repository.pondEdits, isEmpty);
      await tester.enterText(
        find.byKey(const ValueKey('edit-pond-depth')),
        '2.5',
      );
      await tester.enterText(
        find.byKey(const ValueKey('edit-pond-area')),
        '0.345556',
      );
      await tester.tap(find.byKey(const ValueKey('save-pond-edit')));
      await tester.pumpAndSettle();
      expect(repository.pondEdits.single.area, 0.34);
      expect(repository.pondEdits.single.areaUnit, 'hectare');
      expect(repository.pondEdits.single.depth, 2.5);
      expect(find.text('Retry this save.'), findsOneWidget);
    },
  );

  testWidgets('denied editing context exposes retry and disables save', (
    tester,
  ) async {
    await pumpEditor(tester, EditRepositoryFixture()..failLoad = true);
    expect(find.text('Owner access is required.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byKey(const ValueKey('start-cycle')), findsNothing);
    expect(find.byKey(const ValueKey('cycle-total-seed')), findsNothing);
  });

  testWidgets('edit forms fit narrow screens with enlarged text', (
    tester,
  ) async {
    await pumpEditor(tester, EditRepositoryFixture(), width: 320, scale: 1.5);
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await pumpEditor(
      tester,
      EditRepositoryFixture(),
      pond: true,
      width: 320,
      scale: 1.5,
    );
    expect(tester.takeException(), isNull);
  });
}
