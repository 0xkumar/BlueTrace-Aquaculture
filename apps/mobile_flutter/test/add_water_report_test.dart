import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/core/widgets/inline_manual_input.dart';
import 'dart:convert';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/features/farmer/water_report_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'record_form_test_support.dart';

const waterPanel = <String, double>{
  'ph': 8,
  'salinity': 15,
  'carbonates': 10,
  'bicarbonates': 120,
  'total_alkalinity': 130,
  'calcium': 40,
  'magnesium': 80,
  'total_hardness': 429.32,
  'potassium': 20,
  'sodium': 200,
  'total_ammonia': 0.1,
  'un_ionised_ammonia': 0.0123,
  'nitrites': 0.2,
};
Finder get waterScroll => find
    .byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    )
    .first;
Finder waterInput(String key) => find.byKey(ValueKey('water-input-$key'));
Future<void> revealWater(
  WidgetTester tester,
  Finder finder, {
  double delta = 200,
}) async {
  await tester.scrollUntilVisible(finder, delta, scrollable: waterScroll);
  await tester.pumpAndSettle();
}

Future<void> enterWater(
  WidgetTester tester,
  String key,
  String value, {
  double delta = 200,
}) async {
  await revealWater(tester, waterInput(key), delta: delta);
  await tester.enterText(waterInput(key), value);
  await tester.pumpAndSettle();
}

Future<void> chooseWater(
  WidgetTester tester,
  String key,
  String value, {
  double delta = 200,
}) async {
  final finder = find.byWidgetPredicate(
    (w) =>
        w is AquaDropdownFormField<String> &&
        (w.key as ValueKey).value.toString().startsWith('water-select-$key-'),
  );
  final current = find.byWidgetPredicate(
    (w) =>
        (w is AquaDropdownFormField<String> &&
            (w.key as ValueKey).value.toString().startsWith(
              'water-select-$key-',
            )) ||
        (w is TextField && w.key == ValueKey('water-input-$key')),
  );
  await revealWater(tester, current, delta: delta);
  if (waterInput(key).evaluate().isNotEmpty) {
    final field = find.ancestor(
      of: waterInput(key),
      matching: find.byType(InlineManualInput),
    );
    await tester.tap(
      find.descendant(of: field, matching: find.byType(IconButton)),
    );
    await tester.pumpAndSettle();
  }
  await tester.tap(finder);
  await tester.pumpAndSettle();
  final option = find.text(value);
  await tester.scrollUntilVisible(
    option,
    150,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.tap(option.last);
  await tester.pumpAndSettle();
}

Future<void> mountWater(
  WidgetTester tester, {
  double width = 390,
  double scale = 1,
  QuickPond? pond,
  QuickInputRepository? repository,
  DateTime Function()? now,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        quickInputRepositoryProvider.overrideWithValue(
          repository ?? QuickInputRepository(demo: true),
        ),
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: WaterReportForm(pond: pond ?? testRecordPond(), now: now),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<List<Map<String, dynamic>>> savedWater() async =>
    ((await SharedPreferences.getInstance()).getStringList(
              'aqualedger.demo.pond_water_reports.v1',
            ) ??
            [])
        .map((s) => Map<String, dynamic>.from(jsonDecode(s)))
        .toList();
void main() {
  setUp(seedRecordPond);
  test(
    'new panel persists to the selected pond without invented area, depth or NH4 values',
    () async {
      final repo = QuickInputRepository(demo: true);
      await repo.saveWater(
        id: 'water',
        pond: testRecordPond(),
        date: DateTime.now(),
        readings: waterPanel,
        notes: '',
      );
      await repo.saveWater(
        id: 'water',
        pond: testRecordPond(),
        date: DateTime.now(),
        readings: waterPanel,
        notes: '',
      );
      final row = (await savedWater()).single;
      expect(row['pond_id'], 'pond');
      expect(row['carbonates'], 10);
      expect(row['ionised_ammonia'], isNull);
      expect(row['water_depth_feet'], isNull);
      expect(row['pond_area_acres'], isNull);
      final report = (await DemoAppRepository().pondHistory(
        'pond',
      )).waterReports.single;
      expect(report.measurements['carbonates'], 10);
      expect(report.measurements['total_hardness'], 429.32);
    },
  );
  test('invalid new panels cannot be stored', () async {
    final repo = QuickInputRepository(demo: true);
    for (final panel in [
      {...waterPanel, 'ph': 15.0},
      {...waterPanel, 'salinity': 101.0},
      {...waterPanel, 'carbonates': -1.0},
      {...waterPanel, 'un_ionised_ammonia': 0.00001},
      {...waterPanel, 'nitrites': double.nan},
      Map<String, double>.from(waterPanel)..remove('bicarbonates'),
    ]) {
      await expectLater(
        repo.saveWater(
          id: 'bad',
          pond: testRecordPond(),
          date: DateTime.now(),
          readings: panel,
          notes: '',
        ),
        throwsFormatException,
      );
    }
    expect(await savedWater(), isEmpty);
  });
  testWidgets(
    'dropdowns have all requested choices followed by Enter Manually',
    (tester) async {
      await mountWater(tester);
      for (final key in ['ph', 'salinity', 'carbonates']) {
        final finder = find.byWidgetPredicate(
          (w) =>
              w is AquaDropdownFormField<String> &&
              (w.key as ValueKey).value.toString().startsWith(
                'water-select-$key-',
              ),
        );
        await revealWater(tester, finder);
        final items = tester
            .widget<AquaDropdownButton<String>>(
              find.descendant(
                of: finder,
                matching: find.byType(AquaDropdownButton<String>),
              ),
            )
            .items;
        expect(items.last.value, 'manual');
        expect(items.map((e) => e.value).toList(), [
          if (key == 'ph')
            for (var n = 70; n <= 90; n++) (n / 10).toStringAsFixed(1)
          else
            for (var n = key == 'salinity' ? 1 : 0; n <= 40; n++) '$n',
          'manual',
        ]);
        await chooseWater(tester, key, 'Enter Manually');
        expect(finder, findsNothing);
        expect(find.byType(AlertDialog), findsNothing);
        expect(
          tester.widget<TextField>(waterInput(key)).controller!.text,
          isEmpty,
        );
        await enterWater(
          tester,
          key,
          key == 'ph'
              ? '6.8'
              : key == 'salinity'
              ? '0.5'
              : '45.5',
        );
      }
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'calculations preserve manual alkalinity and clear incomplete calculated totals',
    (tester) async {
      await mountWater(tester);
      await chooseWater(tester, 'carbonates', '10');
      await enterWater(tester, 'bicarbonates', '120');
      expect(
        tester
            .widget<TextField>(waterInput('total_alkalinity'))
            .controller!
            .text,
        '130',
      );
      await enterWater(tester, 'total_alkalinity', '150');
      await enterWater(tester, 'bicarbonates', '130', delta: -160);
      expect(
        tester
            .widget<TextField>(waterInput('total_alkalinity'))
            .controller!
            .text,
        '150',
      );
      final reset = find.byKey(
        const ValueKey('water-use-calculated-alkalinity'),
      );
      await revealWater(tester, reset);
      await tester.tap(reset);
      await tester.pumpAndSettle();
      await revealWater(tester, waterInput('total_alkalinity'), delta: -160);
      expect(
        tester
            .widget<TextField>(waterInput('total_alkalinity'))
            .controller!
            .text,
        '140',
      );
      await enterWater(tester, 'bicarbonates', '', delta: -160);
      expect(
        tester
            .widget<TextField>(waterInput('total_alkalinity'))
            .controller!
            .text,
        isEmpty,
      );
      await enterWater(tester, 'calcium', '40');
      await enterWater(tester, 'magnesium', '80');
      final hardness = tester.widget<TextField>(waterInput('total_hardness'));
      expect(hardness.controller!.text, '429.32');
      expect(hardness.readOnly, isTrue);
      await enterWater(tester, 'calcium', '0', delta: -160);
      expect(
        tester.widget<TextField>(waterInput('total_hardness')).controller!.text,
        '329.44',
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Save stores requested values and resets dropdowns and calculated fields',
    (tester) async {
      await mountWater(tester);
      final india = DateTime.now().toUtc().add(
        const Duration(hours: 5, minutes: 30),
      );
      final previousDate = DateTime(
        india.year,
        india.month,
        india.day,
      ).subtract(const Duration(days: 1));
      await tester.tap(find.byKey(const ValueKey('water-date')));
      await tester.pumpAndSettle();
      if (india.day == 1) {
        await tester.tap(find.byTooltip('Previous month'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('${previousDate.day}').last);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await chooseWater(tester, 'ph', '8.0');
      await chooseWater(tester, 'salinity', '15');
      await chooseWater(tester, 'carbonates', '10');
      for (final key in waterPanel.keys.where(
        (k) => ![
          'ph',
          'salinity',
          'carbonates',
          'total_alkalinity',
          'total_hardness',
        ].contains(k),
      )) {
        await enterWater(tester, key, '${waterPanel[key]}');
      }
      await enterWater(tester, 'total_alkalinity', '150', delta: -200);
      await tester.tap(find.byKey(const ValueKey('save-water-report')));
      await tester.pumpAndSettle();
      final row = (await savedWater()).single;
      expect(
        row['report_date'],
        previousDate.toIso8601String().substring(0, 10),
      );
      for (final key in waterPanel.keys) {
        expect(
          row[key],
          key == 'total_alkalinity' ? 150 : waterPanel[key],
          reason: key,
        );
      }
      expect(find.text('Water report added to Pond One'), findsOneWidget);
      await revealWater(
        tester,
        find.byKey(const ValueKey('water-date')),
        delta: -250,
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
    'missing values keep the draft and narrow layouts support larger text',
    (tester) async {
      await mountWater(tester, width: 320, scale: 1.4);
      await chooseWater(tester, 'ph', 'Enter Manually');
      await enterWater(tester, 'ph', '6.8');
      await tester.tap(find.byKey(const ValueKey('save-water-report')));
      await tester.pumpAndSettle();
      expect(await savedWater(), isEmpty);
      expect(
        tester.widget<TextField>(waterInput('ph')).controller!.text,
        '6.8',
      );
      expect(find.text('Enter a valid Salinity.'), findsOneWidget);
      expect(find.text('Generate Smart Report'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
