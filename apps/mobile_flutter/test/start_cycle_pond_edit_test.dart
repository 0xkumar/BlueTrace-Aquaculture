import 'dart:async';
import 'dart:convert';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_edit_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/pond_edit_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_cycle_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _menuKey = ValueKey('start-cycle-pond-menu');
final _now = DateTime.utc(2026, 10, 22, 6);
const _hatchery = HatcherySummary(
  id: 'hatchery',
  companyName: 'Coastal Hatchery',
  location: '',
  mobile: '',
  rating: 0,
  availability: {Species.vannamei: true},
  updatedLabel: '',
);

Map<String, dynamic> _pond(String id, String name, {bool active = false}) => {
  'id': id,
  'farm_id': 'demo-farm',
  'name': name,
  'species': 'VANNAMEI',
  'status': 'ACTIVE',
  'stocking_date': active ? '2026-10-01' : null,
  'purchased_pl': active ? 100000 : 0,
  'bonus_pl': 0,
  'area': 0.65,
  'area_unit': 'hectare',
  'area_square_meters': 6500,
  'depth': 1.5,
  'depth_unit': 'meters',
  'depth_meters': 1.5,
  'planned_total_seed': 11000,
  'planned_stocking_date': '2026-10-20',
  'check_tray_count': 2,
  'hatchery_name': 'Planned Hatchery',
};

class _PendingCycleRepository extends QuickInputRepository {
  _PendingCycleRepository() : super(demo: true);

  final pending = Completer<void>();

  @override
  Future<void> createCycle(
    QuickPond pond, {
    required String requestId,
    required int totalSeed,
    required DateTime stockingDate,
    required DateTime batchMonth,
    String? cropName,
    required int trays,
    required String hatchery,
    required Species species,
    double? previousFeedKg,
    bool? fromStore,
  }) => pending.future;
}

class _ReloadFailureRepository extends QuickInputRepository {
  _ReloadFailureRepository() : super(demo: true);

  bool failNextRead = false;

  @override
  Future<List<QuickPond>> ponds() {
    if (failNextRead) {
      failNextRead = false;
      throw const FormatException('Pond refresh temporarily unavailable.');
    }
    return super.ponds();
  }
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  bool chooser = false,
  bool active = false,
  QuickInputRepository? repository,
  double width = 390,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(SeedRepository.farmKey, 'Blue Farm');
  await prefs.setStringList(QuickInputRepository.pondsKey, [
    jsonEncode(_pond('pond', 'North Pond', active: active)),
    jsonEncode(_pond('other-pond', 'South Pond')),
  ]);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        quickInputRepositoryProvider.overrideWithValue(
          repository ?? QuickInputRepository(demo: true),
        ),
        pondEditRepositoryProvider.overrideWithValue(
          PondEditRepository(demo: true),
        ),
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        seedRepositoryProvider.overrideWithValue(SeedRepository(demo: true)),
        hatcheriesProvider.overrideWith((ref) async => const [_hatchery]),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: QuickCycleScreen(
          pondId: chooser ? null : 'pond',
          now: () => _now,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(QuickCycleScreen)),
  );
}

Finder _dropdown<T>(String prefix) => find.byWidgetPredicate(
  (widget) =>
      widget is AquaDropdownFormField<T> &&
      (widget.key as ValueKey?)?.value.toString().startsWith(prefix) == true,
);

Future<void> _choose<T>(
  WidgetTester tester,
  String prefix,
  String label,
) async {
  final field = _dropdown<T>(prefix);
  await tester.ensureVisible(field);
  await tester.tap(field);
  await tester.pumpAndSettle();
  final choice = find.text(label).last;
  await tester.ensureVisible(choice);
  await tester.tap(choice);
  await tester.pumpAndSettle();
}

Future<void> _fillDraft(WidgetTester tester) async {
  final date = find.byKey(const ValueKey('cycle-stocking-date'));
  await tester.ensureVisible(date);
  await tester.tap(date);
  await tester.pumpAndSettle();
  await tester.tap(find.text('17').last);
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();

  await tester.enterText(
    find.byKey(const ValueKey('cycle-total-seed')),
    '27000',
  );
  await tester.enterText(
    find.byKey(const ValueKey('cycle-previous-feed')),
    '12.5',
  );
  tester.testTextInput.hide();
  await _choose<int>(tester, 'cycle-trays-', '3');
  await _choose<String>(tester, 'hatchery-', 'Coastal Hatchery');
}

String _text(WidgetTester tester, String key) =>
    tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text;

void _expectDraft(WidgetTester tester) {
  expect(_text(tester, 'cycle-total-seed'), '27000');
  expect(_text(tester, 'cycle-previous-feed'), '12.5');
  expect(find.text('17 Oct 2026'), findsOneWidget);
  expect(find.text('Select Crop'), findsNothing);
  expect(find.text('From Store'), findsNothing);
  expect(
    tester.state<FormFieldState<int>>(_dropdown<int>('cycle-trays-')).value,
    3,
  );
  expect(
    tester.state<FormFieldState<String>>(_dropdown<String>('hatchery-')).value,
    'coastal hatchery',
  );
  expect(
    tester
        .state<FormFieldState<Species>>(
          _dropdown<Species>('cycle-species-pond'),
        )
        .value,
    Species.vannamei,
  );
}

Future<void> _openEditor(WidgetTester tester) async {
  expect(find.byTooltip('Pond options'), findsOneWidget);
  await tester.tap(find.byKey(_menuKey));
  await tester.pumpAndSettle();
  expect(find.text('Edit Pond'), findsOneWidget);
  await tester.tap(find.text('Edit Pond'));
  await tester.pumpAndSettle();
  expect(find.byType(EditPondScreen), findsOneWidget);
  expect(
    tester.widget<EditPondScreen>(find.byType(EditPondScreen)).pondId,
    'pond',
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final chooser in [false, true]) {
    testWidgets(
      '${chooser ? 'chosen' : 'direct'} pond saves details and returns to the same cycle draft',
      (tester) async {
        final container = await _pump(tester, chooser: chooser);
        if (chooser) {
          expect(find.text('Choose a pond'), findsOneWidget);
          expect(find.byKey(_menuKey), findsNothing);
          await tester.tap(find.byKey(const ValueKey('choose-pond-pond')));
          await tester.pumpAndSettle();
        }
        final before = await container.read(pondsProvider.future);
        expect(
          before.singleWhere((pond) => pond.id == 'pond').name,
          'North Pond',
        );
        await _fillDraft(tester);
        _expectDraft(tester);
        await _openEditor(tester);
        expect(_text(tester, 'edit-pond-name'), 'North Pond');
        expect(_text(tester, 'edit-pond-area'), '0.65');
        expect(find.text('Hectares'), findsOneWidget);
        expect(find.text('Meters'), findsOneWidget);
        for (final (key, value) in [
          ('edit-pond-name', 'North Pond Updated'),
          ('edit-pond-area', '0.85'),
          ('edit-pond-depth', '1.8'),
          ('edit-pond-location', 'Beside the inlet'),
        ]) {
          await tester.enterText(find.byKey(ValueKey(key)), value);
        }
        tester.testTextInput.hide();
        await tester.tap(find.byKey(const ValueKey('save-pond-edit')));
        await tester.pumpAndSettle();

        expect(find.byType(EditPondScreen), findsNothing);
        expect(find.text('North Pond Updated'), findsOneWidget);
        expect(find.text('North Pond'), findsNothing);
        expect(find.text('South Pond'), findsNothing);
        expect(find.text('Choose a pond'), findsNothing);
        _expectDraft(tester);

        final saved = (await QuickInputRepository(
          demo: true,
        ).ponds()).singleWhere((pond) => pond.id == 'pond');
        expect(saved.data['area_square_meters'], 8500);
        expect(saved.data['depth_meters'], 1.8);
        expect(saved.data['location_text'], 'Beside the inlet');
        final refreshed = await container.read(pondsProvider.future);
        expect(
          refreshed.singleWhere((pond) => pond.id == 'pond').name,
          'North Pond Updated',
        );
        expect(
          refreshed.singleWhere((pond) => pond.id == 'pond').areaSquareMeters,
          8500,
        );

        // Reopening confirms this still targets the original pond after a
        // chooser launch, where the screen itself has no pondId argument.
        await _openEditor(tester);
        expect(_text(tester, 'edit-pond-name'), 'North Pond Updated');
        expect(_text(tester, 'edit-pond-area'), '0.85');
        expect(_text(tester, 'edit-pond-depth'), '1.8');
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        _expectDraft(tester);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('canceling Edit Pond keeps pond details and the cycle draft', (
    tester,
  ) async {
    await _pump(tester);
    await _fillDraft(tester);
    await _openEditor(tester);
    await tester.enterText(
      find.byKey(const ValueKey('edit-pond-name')),
      'Unsaved name',
    );
    tester.testTextInput.hide();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.byType(EditPondScreen), findsNothing);
    expect(find.text('North Pond'), findsOneWidget);
    _expectDraft(tester);
    final saved = (await QuickInputRepository(
      demo: true,
    ).ponds()).singleWhere((pond) => pond.id == 'pond');
    expect(saved.name, 'North Pond');
    expect(saved.data['area_square_meters'], 6500);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pond with a running cycle has no Start Cycle pond menu', (
    tester,
  ) async {
    await _pump(tester, active: true);
    expect(find.textContaining('already has a running cycle'), findsOneWidget);
    expect(find.byKey(_menuKey), findsNothing);
    expect(find.byTooltip('Pond options'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed pond refresh can be retried without losing the draft', (
    tester,
  ) async {
    final repository = _ReloadFailureRepository();
    await _pump(tester, repository: repository);
    await _fillDraft(tester);
    await _openEditor(tester);
    await tester.enterText(
      find.byKey(const ValueKey('edit-pond-name')),
      'Updated before refresh failure',
    );
    tester.testTextInput.hide();
    repository.failNextRead = true;
    await tester.tap(find.byKey(const ValueKey('save-pond-edit')));
    await tester.pumpAndSettle();

    expect(find.byType(EditPondScreen), findsNothing);
    expect(find.text('Pond refresh temporarily unavailable.'), findsOneWidget);
    _expectDraft(tester);
    final retry = find.widgetWithText(TextButton, 'Retry');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text('Updated before refresh failure'), findsOneWidget);
    expect(find.text('Pond refresh temporarily unavailable.'), findsNothing);
    _expectDraft(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pond menu and editor fit a narrow screen with enlarged text', (
    tester,
  ) async {
    await _pump(tester, width: 320, scale: 1.5);
    await _openEditor(tester);
    final name = find.byKey(const ValueKey('edit-pond-name'));
    await tester.ensureVisible(name);
    await tester.enterText(name, 'Updated on narrow phone');
    tester.testTextInput.hide();
    await tester.tap(find.byKey(const ValueKey('save-pond-edit')));
    await tester.pumpAndSettle();
    expect(find.text('Updated on narrow phone'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pond editing is disabled while the cycle is being started', (
    tester,
  ) async {
    final repository = _PendingCycleRepository();
    await _pump(tester, repository: repository);
    await _fillDraft(tester);
    await tester.tap(find.byKey(const ValueKey('start-cycle')));
    await tester.pump();

    expect(find.text('Starting…'), findsOneWidget);
    expect(
      tester.widget<PopupMenuButton<String>>(find.byKey(_menuKey)).enabled,
      false,
    );
    await tester.tap(find.byKey(_menuKey));
    await tester.pump();
    expect(find.text('Edit Pond'), findsNothing);
    repository.pending.completeError(const FormatException('Please retry.'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PopupMenuButton<String>>(find.byKey(_menuKey)).enabled,
      true,
    );
    _expectDraft(tester);
    expect(tester.takeException(), isNull);
  });
}
