import 'package:aqualedger_mobile/core/domain/smart_water_report.dart';
import 'package:flutter_test/flutter_test.dart';

final sampleDate = DateTime.utc(2026, 10, 2);
final generatedAt = DateTime.utc(2026, 10, 2, 10);
Map<String, double> measurements([double sal = 15]) => {
  'ph': 8,
  'ph_morning': 7.8,
  'ph_evening': 8.2,
  'salinity': sal,
  'temperature': 29,
  'dissolved_oxygen': 5.2,
  'total_alkalinity': 150,
  'bicarbonates': 183,
  'calcium': 11.59 * sal,
  'magnesium': 39.13 * sal,
  'total_hardness': (11.59 * 2.497 + 39.13 * 4.118) * sal,
  'potassium': 11.01 * sal,
  'sodium': 304.35 * sal,
  'total_ammonia': 0.2,
  'ionised_ammonia': 0.19,
  'un_ionised_ammonia': 0.01,
  'nitrites': 0.1,
  'chloride': 550 * sal,
};
WaterReportInput input({
  Map<String, double>? readings,
  Map<String, double> overrides = const {},
  String species = 'Vannamei',
  int doc = 30,
  AmmoniaBasis ammonia = AmmoniaBasis.nitrogen,
  NitriteBasis nitrite = NitriteBasis.nitrogen,
  bool distress = false,
  double? area = 2,
  double? depth = 4,
}) => WaterReportInput(
  pondName: 'Pond A',
  species: species,
  reportDate: sampleDate,
  daysOfCulture: doc,
  readings: {...(readings ?? measurements()), ...overrides},
  pondAreaAcres: area,
  waterDepthFeet: depth,
  ammoniaBasis: ammonia,
  nitriteBasis: nitrite,
  shrimpDistress: distress,
);
SmartWaterReport report({
  Map<String, double>? readings,
  Map<String, double> overrides = const {},
  String species = 'Vannamei',
  int doc = 30,
  AmmoniaBasis ammonia = AmmoniaBasis.nitrogen,
  NitriteBasis nitrite = NitriteBasis.nitrogen,
  bool distress = false,
}) => generateSmartWaterReport(
  input(
    readings: readings,
    overrides: overrides,
    species: species,
    doc: doc,
    ammonia: ammonia,
    nitrite: nitrite,
    distress: distress,
  ),
  now: generatedAt,
);
Set<String> ids(SmartWaterReport r) => r.findings.map((f) => f.id).toSet();
WaterFinding finding(SmartWaterReport r, String id) =>
    r.findings.singleWhere((f) => f.id == id);
WaterParameterAssessment parameter(SmartWaterReport r, String key) =>
    r.parameters.singleWhere((p) => p.key == key);
bool suggestsBuffer(SmartWaterReport r) => r.findings.any(
  (f) => f.actions.any((a) => a.toLowerCase().contains('sodium bicarbonate')),
);
const lowPh = {'ph': 7.1, 'total_alkalinity': 100.0};

void main() {
  group('combined pH, minerals and treatment choices', () {
    test('DOC5 salinity2 low pH high calcium is reviewed together', () {
      final r = report(
        readings: measurements(2),
        overrides: {
          ...lowPh,
          'calcium': 150,
          'total_hardness': 150 * 2.497 + 78.26 * 4.118,
        },
        doc: 5,
      );
      expect(
        ids(r),
        containsAll(['low_ph', 'mineral_calcium', 'low_salinity_context']),
      );
      expect(finding(r, 'low_ph').avoid.join(' '), contains('calcium'));
      expect(finding(r, 'low_ph').avoid.join(' '), contains('hydrated lime'));
      expect(
        finding(r, 'mineral_calcium').impact,
        contains('does not prove calcium toxicity'),
      );
      expect(
        finding(r, 'low_salinity_context').evidence.join(' '),
        contains('DOC is 5'),
      );
      expect(
        finding(r, 'low_salinity_context').actions.join(' '),
        contains('acclimation'),
      );
    });
    test(
      'complete stable low alkalinity context permits qualified buffer discussion',
      () {
        expect(suggestsBuffer(report(overrides: lowPh)), isTrue);
      },
    );
    test('adequate alkalinity prevents blanket buffer recommendation', () {
      final r = report(overrides: {'ph': 7.1});
      expect(suggestsBuffer(r), isFalse);
      expect(finding(r, 'low_ph').actions.join(' '), contains('CO2'));
    });
    test('high evening pH blocks contradictory bicarbonate suggestion', () {
      final r = report(
        overrides: {...lowPh, 'ph_morning': 7, 'ph_evening': 9.1},
      );
      expect(ids(r), containsAll(['low_ph', 'high_ph', 'ph_swing']));
      expect(suggestsBuffer(r), isFalse);
    });
    test('reported distress blocks buffering', () {
      final r = report(overrides: lowPh, distress: true);
      expect(r.risk, WaterRisk.urgent);
      expect(suggestsBuffer(r), isFalse);
    });
    test('ammonia mismatch blocks buffering', () {
      final r = report(overrides: {...lowPh, 'ionised_ammonia': 0.8});
      expect(ids(r), contains('ammonia_consistency'));
      expect(suggestsBuffer(r), isFalse);
    });
    test('hardness mismatch blocks composition-based product discussion', () {
      final r = report(overrides: {...lowPh, 'total_hardness': 1});
      expect(ids(r), contains('hardness_consistency'));
      expect(suggestsBuffer(r), isFalse);
    });
    for (final temp in [0.0, 60.0]) {
      test('temperature $temp blocks buffering', () {
        final r = report(overrides: {...lowPh, 'temperature': temp});
        expect(ids(r), contains('temperature_review'));
        expect(suggestsBuffer(r), isFalse);
      });
    }
    test('low oxygen takes urgent priority and blocks buffering', () {
      final r = report(overrides: {...lowPh, 'dissolved_oxygen': 2.5});
      expect(r.risk, WaterRisk.urgent);
      expect(r.findings.first.id, 'low_oxygen');
      expect(suggestsBuffer(r), isFalse);
      expect(
        finding(r, 'low_oxygen').actions.join(' '),
        contains('Pause feeding'),
      );
    });
    test('unknown ammonia units block pH-raising treatment', () {
      final r = report(overrides: lowPh, ammonia: AmmoniaBasis.unknown);
      expect(
        ids(r),
        containsAll(['buffer_ammonia_guardrail', 'ammonia_basis_unknown']),
      );
      expect(suggestsBuffer(r), isFalse);
    });
    test('elevated ammonia blocks pH-raising treatment', () {
      final r = report(
        overrides: {...lowPh, 'total_ammonia': 2, 'ionised_ammonia': 1.99},
      );
      expect(ids(r), containsAll(['buffer_ammonia_guardrail', 'elevated_tan']));
      expect(suggestsBuffer(r), isFalse);
    });
    test(
      'high absolute minerals at seawater proportions are not misflagged',
      () {
        final r = report(readings: measurements(35));
        expect(ids(r).where((id) => id.startsWith('mineral_')), isEmpty);
        for (final key in ['calcium', 'magnesium', 'potassium', 'sodium']) {
          expect(parameter(r, key).risk, WaterRisk.reference);
        }
      },
    );
    test('missing or zero salinity withholds concentration judgement', () {
      for (final readings in [
        <String, double>{'calcium': 150},
        <String, double>{'salinity': 0, 'calcium': 150},
      ]) {
        final r = report(readings: readings);
        expect(parameter(r, 'calcium').risk, WaterRisk.unknown);
        expect(ids(r), isNot(contains('mineral_calcium')));
      }
    });
    test('low potassium at low salinity gets action review without dose', () {
      final r = report(readings: measurements(2), overrides: {'potassium': 5});
      expect(parameter(r, 'potassium').risk, WaterRisk.action);
      expect(finding(r, 'mineral_potassium').avoid.join(' '), contains('dose'));
      expect(parameter(r, 'potassium').reference, contains('±25%'));
    });
    test('consistent elemental Ca and Mg agree with hardness formula', () {
      final r = report();
      expect(ids(r), isNot(contains('hardness_consistency')));
      expect(parameter(r, 'total_hardness').reference, contains('2.497'));
      expect(parameter(r, 'total_hardness').reference, contains('4.118'));
    });
  });
  group('nitrogen bases and interactions', () {
    test(
      'unknown ammonia basis withholds all ammonia concentration thresholds',
      () {
        final r = report(
          overrides: {'total_ammonia': 10, 'un_ionised_ammonia': 1},
          ammonia: AmmoniaBasis.unknown,
        );
        expect(parameter(r, 'un_ionised_ammonia').risk, WaterRisk.unknown);
        expect(ids(r), isNot(contains('un_ionised_ammonia')));
        expect(ids(r), isNot(contains('elevated_tan')));
      },
    );
    test('NH3 mass is converted to N before screening', () {
      final mass = report(
        overrides: {'un_ionised_ammonia': 0.12},
        ammonia: AmmoniaBasis.compound,
      );
      final n = report(overrides: {'un_ionised_ammonia': 0.12});
      expect(parameter(mass, 'un_ionised_ammonia').risk, WaterRisk.watch);
      expect(parameter(n, 'un_ionised_ammonia').risk, WaterRisk.action);
      expect(parameter(mass, 'un_ionised_ammonia').unit, 'mg/L as NH3');
    });
    test('TAN NH3 equivalent is converted to N before comparison', () {
      expect(
        ids(
          report(
            overrides: {'total_ammonia': 1.1},
            ammonia: AmmoniaBasis.compound,
          ),
        ),
        isNot(contains('elevated_tan')),
      );
      expect(
        ids(report(overrides: {'total_ammonia': 1.1})),
        contains('elevated_tan'),
      );
    });
    test('NH4, NH3 and TAN use distinct compound factors', () {
      final r = report(
        overrides: {
          'total_ammonia': 0.2 * 17 / 14,
          'ionised_ammonia': 0.19 * 18 / 14,
          'un_ionised_ammonia': 0.01 * 17 / 14,
        },
        ammonia: AmmoniaBasis.compound,
      );
      expect(ids(r), isNot(contains('ammonia_consistency')));
    });
    test('NO2 ion is not interchangeable with NO2-N', () {
      final ion = report(
        overrides: {'nitrites': 0.5},
        nitrite: NitriteBasis.ion,
      );
      final n = report(overrides: {'nitrites': 0.5});
      expect(parameter(ion, 'nitrites').risk, WaterRisk.reference);
      expect(parameter(n, 'nitrites').risk, WaterRisk.action);
      expect(ids(ion), isNot(contains('elevated_nitrite')));
    });
    test('unknown nitrite basis withholds threshold', () {
      final r = report(
        overrides: {'nitrites': 10},
        nitrite: NitriteBasis.unknown,
      );
      expect(parameter(r, 'nitrites').risk, WaterRisk.unknown);
      expect(ids(r), contains('nitrite_basis_unknown'));
      expect(ids(r), isNot(contains('elevated_nitrite')));
    });
    test('nitrite reports actual missing chloride and low oxygen together', () {
      final r = report(
        readings: measurements(2)..remove('chloride'),
        overrides: {'nitrites': 1, 'dissolved_oxygen': 3.5},
      );
      final f = finding(r, 'elevated_nitrite');
      expect(f.evidence.join(' '), contains('chloride is missing'));
      expect(f.evidence.join(' '), contains('Low oxygen'));
      expect(f.avoid.join(' '), contains('ratio developed for fish'));
      expect(r.missingInformation.join(' '), contains('Measured chloride'));
    });
    test('high pH escalates TAN concern without estimating NH3', () {
      final r = report(overrides: {'ph': 8.8, 'total_ammonia': 2});
      expect(finding(r, 'elevated_tan').risk, WaterRisk.action);
      expect(
        finding(r, 'elevated_tan').evidence.join(' '),
        contains('No NH3 concentration was estimated'),
      );
    });
    test('TAN never manufactures measured NH3', () {
      final r = report(
        readings: measurements()..remove('un_ionised_ammonia'),
        overrides: {'total_ammonia': 2},
      );
      expect(parameter(r, 'un_ionised_ammonia').value, isNull);
      expect(parameter(r, 'un_ionised_ammonia').risk, WaterRisk.unknown);
      expect(ids(r), contains('incomplete_data'));
    });
  });
  group('validation and report invariants', () {
    test('empty partial report never gives all clear', () {
      final r = report(readings: {});
      expect(r.risk, WaterRisk.unknown);
      expect(ids(r), contains('incomplete_data'));
      expect(r.missingInformation, isNotEmpty);
      expect(
        r.parameters.every(
          (p) => p.value == null && p.risk == WaterRisk.unknown,
        ),
        isTrue,
      );
    });
    test('complete reference fixture remains qualified', () {
      final r = report();
      expect(r.risk, WaterRisk.reference);
      expect(r.summary, contains('cannot establish pond safety'));
      expect(ids(r), isNot(contains('incomplete_data')));
    });
    test('unsupported species withholds vannamei mineral judgement', () {
      final r = report(overrides: {'calcium': 1000}, species: 'Tiger shrimp');
      expect(ids(r), contains('species_scope'));
      expect(ids(r), isNot(contains('mineral_calcium')));
      expect(parameter(r, 'calcium').risk, WaterRisk.unknown);
    });
    test('input and nested result collections are immutable snapshots', () {
      final mutable = measurements();
      final i = WaterReportInput(
        pondName: 'A',
        species: 'Vannamei',
        reportDate: sampleDate,
        daysOfCulture: 1,
        readings: mutable,
      );
      mutable['ph'] = 4;
      expect(i.readings['ph'], 8);
      expect(() => i.readings['ph'] = 4, throwsUnsupportedError);
      final r = generateSmartWaterReport(i, now: generatedAt);
      expect(() => r.findings.clear(), throwsUnsupportedError);
      expect(() => r.parameters.clear(), throwsUnsupportedError);
      expect(() => r.missingInformation.clear(), throwsUnsupportedError);
      expect(() => r.sources.clear(), throwsUnsupportedError);
      expect(() => r.findings.first.evidence.clear(), throwsUnsupportedError);
      expect(() => r.findings.first.actions.clear(), throwsUnsupportedError);
      expect(() => r.findings.first.avoid.clear(), throwsUnsupportedError);
    });
    test(
      'findings have unique stable IDs, valid sources and urgency ordering',
      () {
        final r = report(
          overrides: {
            'ph': 6.8,
            'ph_evening': 9.5,
            'total_alkalinity': 50,
            'dissolved_oxygen': 2,
            'total_ammonia': 5,
            'nitrites': 2,
          },
          distress: true,
        );
        expect(ids(r).length, r.findings.length);
        final sources = r.sources.map((s) => s.id).toSet();
        for (final f in r.findings) {
          expect(f.sourceIds, isNotEmpty, reason: f.id);
          expect(f.sourceIds.every(sources.contains), isTrue, reason: f.id);
          expect(f.evidence, isNotEmpty);
          expect(f.actions, isNotEmpty);
          expect(f.avoid, isNotEmpty);
          expect(f.impact, isNotEmpty);
        }
        expect(
          r.sources.every((s) => Uri.parse(s.url).scheme == 'https'),
          isTrue,
        );
        final ranks = {
          WaterRisk.reference: 0,
          WaterRisk.unknown: 1,
          WaterRisk.watch: 2,
          WaterRisk.action: 3,
          WaterRisk.urgent: 4,
        };
        for (var i = 1; i < r.findings.length; i++) {
          expect(
            ranks[r.findings[i - 1].risk]! >= ranks[r.findings[i].risk]!,
            isTrue,
          );
        }
      },
    );
    test('fixed generation time produces reproducible exports', () {
      final i = input(overrides: {'ph': 7.1});
      final a = generateSmartWaterReport(i, now: generatedAt);
      final b = generateSmartWaterReport(i, now: generatedAt);
      expect(a.toPlainText(), b.toPlainText());
      expect(a.generatedAt, generatedAt);
      expect(a.input.reportDate, sampleDate);
      expect(a.version, isNotEmpty);
    });
    test('export preserves tiny raw values and full input context', () {
      final r = report(overrides: {'un_ionised_ammonia': 0.04999});
      final text = r.toPlainText();
      expect(text, contains('0.04999'));
      expect(parameter(r, 'un_ionised_ammonia').risk, WaterRisk.reference);
      expect(text, contains('Area: 2.0'));
      expect(text, contains('depth: 4.0'));
      expect(text, contains('Reported shrimp distress: No'));
      expect(text, contains('Ammonia basis: nitrogen'));
      expect(text, contains('Nitrite basis: nitrogen'));
      expect(text, contains('Rules:'));
      expect(text, contains('https://'));
    });
    test('old samples require remeasurement and block buffering', () {
      final i = WaterReportInput(
        pondName: 'Pond A',
        species: 'Vannamei',
        reportDate: DateTime.utc(2026, 10, 1),
        daysOfCulture: 30,
        readings: {...measurements(), ...lowPh},
        ammoniaBasis: AmmoniaBasis.nitrogen,
        nitriteBasis: NitriteBasis.nitrogen,
      );
      final r = generateSmartWaterReport(i, now: generatedAt);
      expect(ids(r), contains('historical_sample'));
      expect(suggestsBuffer(r), isFalse);
      expect(
        finding(r, 'historical_sample').actions.join(' '),
        contains('current'),
      );
    });
    test('future-dated samples are rejected', () {
      final i = WaterReportInput(
        pondName: 'Pond A',
        species: 'Vannamei',
        reportDate: DateTime.utc(2026, 10, 3),
        daysOfCulture: 30,
        readings: measurements(),
      );
      expect(
        () => generateSmartWaterReport(i, now: generatedAt),
        throwsFormatException,
      );
    });
    test('NH3 above zero TAN is inconsistent even with missing ammonium', () {
      final readings = measurements()..remove('ionised_ammonia');
      final r = report(
        readings: readings,
        overrides: {...lowPh, 'total_ammonia': 0, 'un_ionised_ammonia': 0.01},
      );
      expect(ids(r), contains('ammonia_consistency'));
      expect(suggestsBuffer(r), isFalse);
    });
    for (final key in [
      'calcium',
      'magnesium',
      'potassium',
      'total_hardness',
      'ionised_ammonia',
    ]) {
      test('missing $key blocks composition-based buffering', () {
        final readings = measurements()..remove(key);
        expect(
          suggestsBuffer(report(readings: readings, overrides: lowPh)),
          isFalse,
        );
      });
    }
    test('zero readings remain measurements', () {
      final r = report(
        overrides: {
          'total_ammonia': 0,
          'ionised_ammonia': 0,
          'un_ionised_ammonia': 0,
          'nitrites': 0,
        },
      );
      expect(parameter(r, 'total_ammonia').value, 0);
      expect(parameter(r, 'nitrites').risk, WaterRisk.reference);
      expect(ids(r), isNot(contains('ammonia_consistency')));
    });
    for (final value in [
      -1.0,
      double.nan,
      double.infinity,
      double.negativeInfinity,
      1e308,
    ]) {
      test('invalid or overflow-prone concentration $value rejected', () {
        expect(
          () => input(overrides: {'calcium': value}),
          throwsFormatException,
        );
      });
    }
    for (final e in {
      'ph': 14.1,
      'ph_morning': 14.1,
      'ph_evening': 14.1,
      'salinity': 100.1,
      'dissolved_oxygen': 30.1,
      'temperature': 60.1,
      'chloride': 100000.1,
    }.entries) {
      test('invalid ${e.key} range rejected', () {
        expect(() => input(overrides: {e.key: e.value}), throwsFormatException);
      });
    }
    test('unknown measurement keys fail instead of silently disappearing', () {
      expect(
        () => input(overrides: {'nitrate_typo': 1}),
        throwsFormatException,
      );
    });
    test('stocking day is DOC zero', () {
      expect(input(doc: 0).daysOfCulture, 0);
      expect(() => input(doc: -1), throwsFormatException);
      expect(input(doc: 1).daysOfCulture, 1);
    });
    test('pond dimensions are bounded and finite', () {
      for (final v in [0.0, -1.0, double.nan, double.infinity, 25001.0]) {
        expect(() => input(area: v), throwsFormatException);
      }
      for (final v in [0.0, -1.0, double.nan, double.infinity, 100.1]) {
        expect(() => input(depth: v), throwsFormatException);
      }
      expect(input(area: null, depth: null).pondAreaAcres, isNull);
    });
  });
}
