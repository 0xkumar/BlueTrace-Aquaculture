import 'dart:convert';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/domain/smart_water_report.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'add_water_report_test.dart'
    show
        mountWater,
        chooseWater,
        enterWater,
        revealWater,
        savedWater,
        waterInput,
        waterPanel;
import 'record_form_test_support.dart';

class _FailingWaterSave extends QuickInputRepository {
  _FailingWaterSave() : super(demo: true);
  bool fail = true;

  @override
  Future<void> saveWater({
    required String id,
    required QuickPond pond,
    required DateTime date,
    required Map<String, double> readings,
    double? waterDepthFeet,
    double? pondAreaAcres,
    required String notes,
    Map<String, double> contextReadings = const {},
    AmmoniaBasis ammoniaBasis = AmmoniaBasis.unknown,
    NitriteBasis nitriteBasis = NitriteBasis.unknown,
    bool shrimpDistress = false,
    Map<String, dynamic>? original,
  }) async {
    if (fail) throw StateError('offline');
    return super.saveWater(
      id: id,
      pond: pond,
      date: date,
      readings: readings,
      notes: notes,
      original: original,
    );
  }
}

DateTime get _today {
  final india = DateTime.now().toUtc().add(
    const Duration(hours: 5, minutes: 30),
  );
  return DateTime(india.year, india.month, india.day);
}

Future<void> _fillPanel(WidgetTester tester) async {
  await chooseWater(tester, 'ph', '8.0', delta: -250);
  await chooseWater(tester, 'salinity', '15');
  await chooseWater(tester, 'carbonates', '10');
  for (final key in waterPanel.keys.where(
    (key) => ![
      'ph',
      'salinity',
      'carbonates',
      'total_alkalinity',
      'total_hardness',
    ].contains(key),
  )) {
    await enterWater(tester, key, '${waterPanel[key]}');
  }
}

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('save-water-report')));
  await tester.pumpAndSettle();
}

Future<void> _expectSavedPh(WidgetTester tester, String ph) async {
  final picker = find.byWidgetPredicate(
    (widget) =>
        widget is AquaDropdownFormField<String> &&
        (widget.key as ValueKey).value.toString().startsWith(
          'water-select-ph-',
        ),
  );
  await revealWater(tester, picker, delta: -250);
  final field = tester.widget<AquaDropdownFormField<String>>(picker);
  expect(field.initialValue, ph);
  expect(field.onChanged, isNull);
  expect(
    tester
        .widget<FilledButton>(find.byKey(const ValueKey('save-water-report')))
        .onPressed,
    isNotNull,
  );
  await tester.drag(find.byType(ListView), const Offset(0, 2000));
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('save-water-report')), findsOneWidget);
}

Future<void> _chooseDay(WidgetTester tester, DateTime day) async {
  await revealWater(
    tester,
    find.byKey(const ValueKey('water-date')),
    delta: -250,
  );
  await tester.tap(find.byKey(const ValueKey('water-date')));
  await tester.pumpAndSettle();
  if (day.month != _today.month) {
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text('${day.day}').last);
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(seedRecordPond);

  testWidgets(
    'today readings remain saved, cannot duplicate and restore after reopening',
    (tester) async {
      await mountWater(tester);
      await _fillPanel(tester);
      await _save(tester);
      expect(await savedWater(), hasLength(1));
      await _expectSavedPh(tester, '8.0');
      await revealWater(tester, waterInput('bicarbonates'));
      expect(
        double.parse(
          tester.widget<TextField>(waterInput('bicarbonates')).controller!.text,
        ),
        120,
      );
      expect(
        tester.widget<TextField>(waterInput('bicarbonates')).enabled,
        isFalse,
      );
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await _save(tester);
      expect(await savedWater(), hasLength(1));

      await tester.pumpWidget(const SizedBox());
      await mountWater(tester);
      await _expectSavedPh(tester, '8.0');
      await revealWater(
        tester,
        find.text('Today’s water report is saved.'),
        delta: -250,
      );
      expect(find.text('Today’s water report is saved.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'saved report edits the same record and deletion removes it from history',
    (tester) async {
      await QuickInputRepository(demo: true).saveWater(
        id: 'first',
        pond: testRecordPond(),
        date: _today,
        readings: waterPanel,
        notes: '',
      );
      await mountWater(tester);
      await _expectSavedPh(tester, '8.0');
      await tester.tap(find.byKey(const ValueKey('save-water-report')));
      await tester.pumpAndSettle();
      await chooseWater(tester, 'ph', '8.5');
      await _save(tester);
      final rows = await savedWater();
      expect(rows, hasLength(1));
      expect(rows.single['id'], 'first');
      await _expectSavedPh(tester, '8.5');
      await revealWater(
        tester,
        find.byKey(const ValueKey('delete-water-report')),
      );
      final delete = find.byKey(const ValueKey('delete-water-report'));
      expect(
        find.ancestor(of: delete, matching: find.byType(ListView)),
        findsOneWidget,
      );
      expect(tester.getRect(delete).right, greaterThan(300));
      await tester.tap(find.byKey(const ValueKey('delete-water-report')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('confirm-delete-water-report')),
      );
      await tester.pumpAndSettle();
      expect((await savedWater()).single['deleted'], isTrue);
      expect(
        (await DemoAppRepository().pondHistory('pond')).waterReports,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'past save returns to today and restores an existing saved report',
    (tester) async {
      final repo = QuickInputRepository(demo: true);
      await repo.saveWater(
        id: 'today',
        pond: testRecordPond(),
        date: _today,
        readings: {...waterPanel, 'ph': 7.5},
        notes: '',
      );
      await mountWater(tester);
      await _chooseDay(tester, _today.subtract(const Duration(days: 1)));
      await _fillPanel(tester);
      await _save(tester);
      expect(await savedWater(), hasLength(2));
      await revealWater(
        tester,
        find.byKey(const ValueKey('water-date')),
        delta: -250,
      );
      expect(
        find.text(DateFormat('dd MMMM yyyy').format(_today)),
        findsOneWidget,
      );
      final ph = tester.widget<AquaDropdownFormField<String>>(
        find.byType(AquaDropdownFormField<String>).first,
      );
      expect(ph.initialValue, '7.5');
      expect(ph.onChanged, isNull);
      expect(
        find.byKey(const ValueKey('add-another-water-report')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
      await mountWater(tester);
      await _expectSavedPh(tester, '7.5');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'changing the date after entering readings keeps the unfinished panel',
    (tester) async {
      await mountWater(tester);
      await _fillPanel(tester);
      final previous = _today.subtract(const Duration(days: 1));
      await _chooseDay(tester, previous);
      await revealWater(tester, waterInput('bicarbonates'));
      expect(
        double.parse(
          tester.widget<TextField>(waterInput('bicarbonates')).controller!.text,
        ),
        120,
      );
      await _save(tester);
      expect(
        (await savedWater()).single['report_date'],
        DateFormat('yyyy-MM-dd').format(previous),
      );
      await revealWater(
        tester,
        find.byKey(const ValueKey('water-date')),
        delta: -250,
      );
      expect(
        find.text(DateFormat('dd MMMM yyyy').format(_today)),
        findsOneWidget,
      );
      expect(
        tester
            .widget<AquaDropdownFormField<String>>(
              find.byType(AquaDropdownFormField<String>).first,
            )
            .initialValue,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'water calendar marks saved dates for the selected pond and restores that report',
    (tester) async {
      final previous = _today.subtract(const Duration(days: 1));
      await QuickInputRepository(demo: true).saveWater(
        id: 'past',
        pond: testRecordPond(),
        date: previous,
        readings: {...waterPanel, 'ph': 7.5},
        notes: '',
      );
      await mountWater(tester);
      await tester.tap(find.byKey(const ValueKey('water-date')));
      await tester.pumpAndSettle();
      if (previous.month != _today.month) {
        await tester.tap(find.byTooltip('Previous month'));
        await tester.pumpAndSettle();
      }
      expect(
        find.byKey(
          ValueKey(
            'record-date-marker-${DateFormat('yyyy-MM-dd').format(previous)}',
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(
          ValueKey('record-date-${DateFormat('yyyy-MM-dd').format(previous)}'),
        ),
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await _expectSavedPh(tester, '7.5');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'saved readings are scoped to the selected pond when switching and reopening',
    (tester) async {
      final one = testRecordPond();
      final two = QuickPond({...one.data, 'id': 'other', 'name': 'Pond Two'});
      await (await SharedPreferences.getInstance()).setStringList(
        QuickInputRepository.pondsKey,
        [jsonEncode(one.data), jsonEncode(two.data)],
      );
      final repo = QuickInputRepository(demo: true);
      await repo.saveWater(
        id: 'one',
        pond: one,
        date: _today,
        readings: waterPanel,
        notes: '',
      );
      await repo.saveWater(
        id: 'two',
        pond: two,
        date: _today,
        readings: {...waterPanel, 'ph': 7.5},
        notes: '',
      );
      await mountWater(tester, pond: one);
      await _expectSavedPh(tester, '8.0');
      await mountWater(tester, pond: two);
      await _expectSavedPh(tester, '7.5');
      await tester.pumpWidget(const SizedBox());
      await mountWater(tester, pond: one);
      await _expectSavedPh(tester, '8.0');
      expect(tester.takeException(), isNull);
    },
  );

  for (final resume in [false, true]) {
    testWidgets(
      '${resume ? 'resume' : 'midnight timer'} advances retained readings to the new India day',
      (tester) async {
        await QuickInputRepository(demo: true).saveWater(
          id: 'today',
          pond: testRecordPond(),
          date: _today,
          readings: waterPanel,
          notes: '',
        );
        var clock = DateTime.utc(
          _today.year,
          _today.month,
          _today.day,
          18,
          29,
          59,
        );
        await mountWater(tester, now: () => clock);
        await _expectSavedPh(tester, '8.0');
        if (resume) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.hidden,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
        }
        clock = clock.add(const Duration(seconds: 2));
        if (resume) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.hidden,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        } else {
          await tester.pump(const Duration(seconds: 2));
        }
        await tester.pumpAndSettle();
        await revealWater(
          tester,
          find.byKey(const ValueKey('water-date')),
          delta: -250,
        );
        expect(
          find.text(
            DateFormat(
              'dd MMMM yyyy',
            ).format(_today.add(const Duration(days: 1))),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<AquaDropdownFormField<String>>(
                find.byType(AquaDropdownFormField<String>).first,
              )
              .initialValue,
          isNull,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey('save-water-report')),
              )
              .onPressed,
          isNotNull,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'midnight preserves an unfinished draft on its actual report date',
    (tester) async {
      var clock = DateTime.utc(
        _today.year,
        _today.month,
        _today.day,
        18,
        29,
        59,
      );
      await mountWater(tester, now: () => clock);
      await chooseWater(tester, 'ph', 'Enter Manually');
      await enterWater(tester, 'ph', '6.8');
      clock = clock.add(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(waterInput('ph')).controller!.text,
        '6.8',
      );
      await revealWater(
        tester,
        find.byKey(const ValueKey('water-date')),
        delta: -250,
      );
      expect(
        find.text(DateFormat('dd MMMM yyyy').format(_today)),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(waterInput('ph')).enabled, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed saves preserve readings and retry writes once', (
    tester,
  ) async {
    final repo = _FailingWaterSave();
    await mountWater(tester, repository: repo);
    await _fillPanel(tester);
    await _save(tester);
    expect(await savedWater(), isEmpty);
    expect(
      find.text(
        'Could not save the water report. Check your connection and retry.',
      ),
      findsOneWidget,
    );
    await revealWater(tester, waterInput('bicarbonates'), delta: -250);
    expect(
      double.parse(
        tester.widget<TextField>(waterInput('bicarbonates')).controller!.text,
      ),
      120,
    );
    expect(
      tester.widget<TextField>(waterInput('bicarbonates')).enabled,
      isTrue,
    );
    repo.fail = false;
    await _save(tester);
    expect(await savedWater(), hasLength(1));
    await _expectSavedPh(tester, '8.0');
    expect(tester.takeException(), isNull);
  });
}
