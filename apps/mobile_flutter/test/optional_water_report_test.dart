import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'add_water_report_test.dart';
import 'record_form_test_support.dart';

Map<String, double> requiredReadings() =>
    Map.of(waterPanel)
      ..removeWhere((key, _) => waterReportOptionalReadingKeys.contains(key));

Future<void> fillRequiredWater(WidgetTester tester) async {
  await chooseWater(tester, 'ph', '8.0');
  await chooseWater(tester, 'salinity', '15');
  await chooseWater(tester, 'carbonates', '10');
  await enterWater(tester, 'bicarbonates', '120');
  await enterWater(tester, 'calcium', '40');
  await enterWater(tester, 'magnesium', '80');
}

void main() {
  setUp(seedRecordPond);

  test(
    'every combination of omitted optional readings saves without invented values',
    () async {
      final pond = testRecordPond();
      final repo = QuickInputRepository(demo: true);
      final keys = waterReportOptionalReadingKeys.toList();
      for (var mask = 0; mask < 32; mask++) {
        seedRecordPond();
        final readings = requiredReadings();
        for (var i = 0; i < keys.length; i++) {
          if (mask & (1 << i) != 0) readings[keys[i]] = waterPanel[keys[i]]!;
        }
        await repo.saveWater(
          id: 'water',
          pond: pond,
          date: DateTime.now(),
          readings: readings,
          notes: ' Active shrimp ',
        );
        final row = (await savedWater()).single;
        final history = (await DemoAppRepository().pondHistory(
          pond.id,
        )).waterReports.single;
        for (final key in keys) {
          expect(row[key], readings[key], reason: '$mask $key');
          expect(
            history.measurements[key],
            readings[key],
            reason: '$mask $key history',
          );
        }
        expect(history.notes, 'Active shrimp');
      }
    },
  );

  test('entered optional readings still reject invalid values', () async {
    final repo = QuickInputRepository(demo: true);
    for (final key in waterReportOptionalReadingKeys) {
      for (final invalid in [-1.0, double.nan, double.infinity]) {
        await expectLater(
          repo.saveWater(
            id: 'bad',
            pond: testRecordPond(),
            date: DateTime.now(),
            readings: {...requiredReadings(), key: invalid},
            notes: '',
          ),
          throwsFormatException,
        );
      }
    }
    expect(await savedWater(), isEmpty);
  });

  test(
    'live edits explicitly clear omitted readings and send the editable note',
    () async {
      var calls = 0;
      final client = SupabaseClient(
        'https://example.invalid',
        'test',
        httpClient: MockClient((request) async {
          calls++;
          expect(
            request.url.path,
            '/rest/v1/rpc/update_daily_report_observation',
          );
          final body = jsonDecode(request.body) as Map;
          final entry = body['p_entry'] as Map;
          for (final key in waterReportOptionalReadingKeys) {
            expect(entry.containsKey(key), isTrue);
            expect(entry[key], isNull);
          }
          expect(entry['notes'], 'Feeding well');
          expect(entry['update_water_notes'], isTrue);
          expect(entry['expected_revision'], '2026-11-01T00:00:00Z');
          return http.Response(
            '{}',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      await QuickInputRepository(demo: false, client: client).saveWater(
        id: 'water',
        pond: testRecordPond(),
        date: DateTime.now(),
        readings: requiredReadings(),
        notes: ' Feeding well ',
        original: {'id': 'water', 'updated_at': '2026-11-01T00:00:00Z'},
      );
      expect(calls, 1);
    },
  );

  for (final narrow in [false, true]) {
    testWidgets(
      'form saves blank optional fields and restores and edits the shrimp note${narrow ? ' on a narrow screen' : ''}',
      (tester) async {
        await mountWater(
          tester,
          width: narrow ? 320 : 390,
          scale: narrow ? 1.4 : 1,
        );
        await fillRequiredWater(tester);
        final note = find.byKey(const ValueKey('water-shrimp-condition'));
        await revealWater(tester, note);
        expect(
          tester.widget<TextField>(note).decoration!.hintText,
          'Shrimp Condition',
        );
        await tester.enterText(note, 'Shrimp are feeding well');
        await tester.tap(find.byKey(const ValueKey('save-water-report')));
        await tester.pumpAndSettle();
        var row = (await savedWater()).single;
        for (final key in waterReportOptionalReadingKeys) {
          expect(row[key], isNull);
        }
        expect(row['notes'], 'Shrimp are feeding well');
        await revealWater(tester, note);
        expect(
          tester.widget<TextField>(note).controller!.text,
          'Shrimp are feeding well',
        );
        expect(tester.widget<TextField>(note).enabled, isFalse);
        await tester.tap(find.byKey(const ValueKey('save-water-report')));
        await tester.pumpAndSettle();
        await enterWater(tester, 'potassium', '0');
        await revealWater(tester, note);
        await tester.enterText(note, 'Less active today');
        await tester.tap(find.byKey(const ValueKey('save-water-report')));
        await tester.pumpAndSettle();
        row = (await savedWater()).single;
        expect(row['potassium'], 0);
        expect(row['notes'], 'Less active today');
        await tester.tap(find.byKey(const ValueKey('save-water-report')));
        await tester.pumpAndSettle();
        await enterWater(tester, 'potassium', '');
        await revealWater(tester, note);
        await tester.enterText(note, '');
        await tester.tap(find.byKey(const ValueKey('save-water-report')));
        await tester.pumpAndSettle();
        row = (await savedWater()).single;
        expect(row['potassium'], isNull);
        expect(row['notes'], isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('invalid entered optional field keeps the report draft', (
    tester,
  ) async {
    await mountWater(tester);
    await fillRequiredWater(tester);
    await enterWater(tester, 'potassium', 'wrong');
    await tester.tap(find.byKey(const ValueKey('save-water-report')));
    await tester.pumpAndSettle();
    expect(await savedWater(), isEmpty);
    expect(find.text('Enter a valid Potassium (K).'), findsOneWidget);
    expect(
      tester.widget<TextField>(waterInput('potassium')).controller!.text,
      'wrong',
    );
  });
}
