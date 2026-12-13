import 'dart:convert';

import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/smart_water_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const panel = <String, double>{
  'ph': 6.8,
  'salinity': 2,
  'total_alkalinity': 60,
  'bicarbonates': 70,
  'calcium': 150,
  'magnesium': 80,
  'total_hardness': 704,
  'potassium': 22,
  'sodium': 610,
  'total_ammonia': .1,
  'ionised_ammonia': .09,
  'un_ionised_ammonia': .01,
  'nitrites': .1,
};

void main() {
  late QuickPond pond;
  late QuickInputRepository repo;
  setUp(() {
    pond = QuickPond({
      'id': 'smart-pond',
      'name': 'Smart Pond',
      'farm_id': 'farm',
      'species': 'VANNAMEI',
      'status': 'ACTIVE',
      'purchased_pl': 10000,
      'stocking_date': DateTime.now()
          .subtract(const Duration(days: 4))
          .toIso8601String(),
      'area_square_meters': 4046.8564224,
    });
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [jsonEncode(pond.data)],
    });
    repo = QuickInputRepository(demo: true);
  });

  Future<List<dynamic>> saved() async =>
      ((await SharedPreferences.getInstance()).getStringList(
                'aqualedger.demo.pond_water_reports.v1',
              ) ??
              [])
          .map(jsonDecode)
          .toList();

  test(
    'lab bases and optional conditions survive saving without unit conversion',
    () async {
      await repo.saveWater(
        id: 'context',
        pond: pond,
        date: DateTime.now(),
        readings: panel,
        waterDepthFeet: 4,
        notes: 'Sample',
        ammoniaBasis: AmmoniaBasis.compound,
        nitriteBasis: NitriteBasis.ion,
        contextReadings: {
          'dissolved_oxygen': 3.8,
          'temperature': 30,
          'chloride': 900,
          'ph_morning': 6.8,
          'ph_evening': 7.8,
        },
        shrimpDistress: true,
      );
      final row = (await saved()).single;
      expect(row['ammonia_basis'], 'compound');
      expect(row['nitrite_basis'], 'ion');
      expect(row['un_ionised_ammonia'], .01);
      expect(row['nitrites'], .1);
      expect(row['chloride'], 900);
      expect(row['dissolved_oxygen'], 3.8);
      expect(row['temperature'], 30);
      expect(row['ph_morning'], 6.8);
      expect(row['ph_evening'], 7.8);
      expect(row['shrimp_distress'], true);
      expect(row['days_of_culture'], 4);
    },
  );

  test(
    'unspecified bases remain unknown and missing oxygen is not a zero',
    () async {
      await repo.saveWater(
        id: 'unknown',
        pond: pond,
        date: DateTime.now(),
        readings: panel,
        waterDepthFeet: 4,
        notes: '',
      );
      final row = (await saved()).single;
      expect(row['ammonia_basis'], 'unknown');
      expect(row['nitrite_basis'], 'unknown');
      expect(row['dissolved_oxygen'], isNull);
      expect(row['temperature'], isNull);
      expect(row['shrimp_distress'], false);
    },
  );

  test(
    'optional context cannot override measured panel or accept invalid values',
    () async {
      for (final context in <Map<String, double>>[
        {'ph': 9},
        {'dissolved_oxygen': -1},
        {'dissolved_oxygen': double.nan},
        {'temperature': double.infinity},
        {'temperature': 61},
        {'chloride': 100001},
        {'ph_morning': 15},
        {'ph_evening': -1},
      ]) {
        await expectLater(
          repo.saveWater(
            id: 'bad',
            pond: pond,
            date: DateTime.now(),
            readings: panel,
            waterDepthFeet: 4,
            notes: '',
            contextReadings: context,
          ),
          throwsFormatException,
        );
      }
      expect(await saved(), isEmpty);
    },
  );

  test(
    'saving cannot silently round ammonia across a screening threshold',
    () async {
      for (final key in ['ionised_ammonia', 'un_ionised_ammonia', 'nitrites']) {
        await expectLater(
          repo.saveWater(
            id: 'precision',
            pond: pond,
            date: DateTime.now(),
            readings: {...panel, key: 0.04999},
            waterDepthFeet: 4,
            notes: '',
          ),
          throwsFormatException,
        );
      }
      expect(await saved(), isEmpty);
    },
  );
}
