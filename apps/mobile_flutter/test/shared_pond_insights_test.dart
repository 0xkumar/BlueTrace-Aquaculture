import 'package:aqualedger_mobile/core/data/pond_sharing_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_insights_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

const origin = '2026-09-01';
final stocked = DateTime.utc(2026, 9, 1);
String date(DateTime value) => value.toIso8601String().substring(0, 10);

Map<String, dynamic> fixture({
  int doc = 40,
  String species = 'VANNAMEI',
  bool count = true,
}) {
  final today = stocked.add(Duration(days: doc));
  final cycle = <String, dynamic>{
    'id': 'crop',
    'stocking_date': origin,
    'registered_on': origin,
    'total_seed': 100000,
    'total_feed_kg': 32,
  };
  return {
    'share_code': 'a1b2c3',
    'pond': {
      'id': 'pond',
      'name': 'Shared pond',
      'species': species,
      'doc': doc,
      'total_stocked_pl': 100000,
      'purchased_pl': 100000,
      'bonus_pl': 0,
      'area_square_meters': 4000,
    },
    'cycle': cycle,
    'archive': {
      'cycle': cycle,
      'feeds': [
        {'feed_date': date(today), 'session_number': 1, 'quantity_kg': 32},
      ],
      'counts': [
        if (count) {'sample_date': date(today), 'count_value': 100},
      ],
    },
    'insights': null,
  };
}

Map<String, dynamic> estimate(Map<String, dynamic> value) =>
    SharedPondCycle.fromJson(value).viewerInsights!;
Map<String, Object> feed(int days, num kg) => {
  'feed_date': date(stocked.add(Duration(days: days))),
  'session_number': 1,
  'quantity_kg': kg,
};
Map<String, Object> sample(int days, num count) => {
  'sample_date': date(stocked.add(Duration(days: days))),
  'count_value': count,
};
double biomass(num kg) => kg / (PondInsightsProtocol.feedPercent(10)! / 100);

void main() {
  test('DOC 0 works without a saved snapshot or sample', () {
    final result = estimate(fixture(doc: 0, count: false));
    expect(result['average_body_weight_g'], .01);
    expect(result['estimated_biomass_kg'], closeTo(.95, 1e-9));
    expect(result['estimated_population'], 95000);
    expect(result['estimated_survival_percent'], 95);
    expect(result['estimate_basis_date'], origin);
    expect(result['estimate_source'], 'shared_records');
    expect(result['waiting_for'], isNull);
  });

  for (final doc in [10, 25]) {
    test('DOC $doc uses the existing density growth curve', () {
      final result = estimate(fixture(doc: doc, count: false));
      final weight = PondInsightsProtocol.weightByDensity(
        density: 23.75,
        doc: doc,
      )!;
      expect(result['average_body_weight_g'], closeTo(weight, 1e-9));
      expect(result['estimated_biomass_kg'], closeTo(weight * 95, 1e-9));
      expect(result['estimated_population'], 95000);
      expect(result['estimate_method'], 'DENSITY_DOC');
    });
  }
  for (final doc in [26, 30, 31, 45]) {
    test('DOC $doc without a count uses density plus recorded feed', () {
      final result = estimate(fixture(doc: doc, count: false));
      final weight = PondInsightsProtocol.weightByDensity(
        density: 23.75,
        doc: doc,
      )!;
      expect(result['average_body_weight_g'], closeTo(weight, 1e-9));
      expect(
        result['estimated_biomass_kg'],
        closeTo(32 / (PondInsightsProtocol.feedPercent(weight)! / 100), 1e-7),
      );
      expect(result['estimate_method'], 'DENSITY_FEED');
    });
  }
  test('DOC 46 needs a count and explains the missing input', () {
    final result = estimate(fixture(doc: 46, count: false));
    expect(result['average_body_weight_g'], isNull);
    expect(result['estimated_biomass_kg'], isNull);
    expect(result['waiting_for'], 'COUNT');
  });
  test(
    'count-based weight, biomass, growth and FCR use shared records only',
    () {
      final data = fixture();
      (data['archive'] as Map)['counts'] = [sample(40, 100), sample(36, 125)];
      final result = estimate(data);
      expect(result['average_body_weight_g'], 10);
      expect(result['estimated_biomass_kg'], closeTo(biomass(32), 1e-9));
      final population = (biomass(32) * 100).round();
      expect(result['estimated_population'], population);
      expect(result['estimated_survival_percent'], population / 1000);
      expect(result['daily_growth_g'], .5);
      expect(result['weekly_growth_g'], 3.5);
      expect(result['fcr'], closeTo(32 / biomass(32), 1e-9));
    },
  );
  test('today takes priority over yesterday', () {
    final data = fixture();
    (data['archive'] as Map)['feeds'] = [feed(39, 64), feed(40, 32)];
    expect(estimate(data)['estimated_biomass_kg'], closeTo(biomass(32), 1e-9));
  });
  test('missing today uses yesterday but never older feed', () {
    final data = fixture();
    (data['archive'] as Map)['feeds'] = [feed(39, 64), feed(38, 128)];
    expect(estimate(data)['estimated_biomass_kg'], closeTo(biomass(64), 1e-9));
    (data['archive'] as Map)['feeds'] = [feed(38, 128)];
    expect(estimate(data)['estimated_biomass_kg'], isNull);
    expect(estimate(data)['waiting_for'], 'FEED');
    expect(estimate(data)['average_body_weight_g'], 10);
  });
  test('today fasting stays zero and does not borrow yesterday feed', () {
    final data = fixture();
    (data['archive'] as Map)['feeds'] = [feed(39, 64)];
    (data['archive'] as Map)['feed_days'] = [
      {
        'feed_date': date(stocked.add(const Duration(days: 40))),
        'fasting': true,
      },
    ];
    final result = estimate(data);
    expect(result['estimated_biomass_kg'], 0);
    expect(result['estimated_population'], 0);
    expect(result['fcr'], isNull);
    expect(result['waiting_for'], isNull);
  });
  test('saved zero feed is distinct from no feed', () {
    final data = fixture();
    (data['archive'] as Map)['feeds'] = [feed(39, 64), feed(40, 0)];
    expect(estimate(data)['estimated_biomass_kg'], 0);
  });
  test(
    'stale count reconstruction freezes its historical feed and FCR basis',
    () {
      final data = fixture();
      (data['archive'] as Map)['counts'] = [sample(33, 100)];
      (data['archive'] as Map)['feeds'] = [
        feed(32, 10),
        feed(39, 100),
        feed(40, 200),
      ];
      final result = estimate(data);
      expect(
        result['estimate_basis_date'],
        date(stocked.add(const Duration(days: 33))),
      );
      expect(result['estimated_biomass_kg'], closeTo(biomass(10), 1e-9));
      expect(result['fcr'], closeTo(10 / biomass(10), 1e-9));
      expect(result['fcr_frozen'], true);
    },
  );
  test('stale sample with no historical feed keeps biomass unavailable', () {
    final data = fixture();
    (data['archive'] as Map)['counts'] = [sample(33, 100)];
    final result = estimate(data);
    expect(result['estimated_biomass_kg'], isNull);
    expect(result['average_body_weight_g'], 10);
    expect(result['waiting_for'], 'HISTORICAL_FEED');
  });
  test(
    'future observations are ignored using farm DOC rather than the device clock',
    () {
      final data = fixture();
      (data['archive'] as Map)['counts'] = [sample(41, 50), sample(40, 100)];
      (data['archive'] as Map)['feeds'] = [feed(41, 1000), feed(40, 32)];
      final result = estimate(data);
      expect(result['average_body_weight_g'], 10);
      expect(result['estimated_biomass_kg'], closeTo(biomass(32), 1e-9));
      expect(result['fcr'], closeTo(32 / biomass(32), 1e-9));
      expect(
        result['estimate_basis_date'],
        date(stocked.add(const Duration(days: 40))),
      );
    },
  );
  test(
    'opening feed is counted once and incomplete histories do not invent FCR',
    () {
      final data = fixture();
      (data['cycle'] as Map).addAll(<String, Object>{
        'previous_feed_kg': 200,
        'previous_feed_through': date(stocked.add(const Duration(days: 38))),
      });
      (data['archive'] as Map)['feeds'] = [
        feed(38, 1000),
        feed(39, 10),
        feed(40, 32),
      ];
      expect(estimate(data)['fcr'], closeTo(242 / biomass(32), 1e-9));
      (data['cycle'] as Map).remove('previous_feed_kg');
      (data['cycle'] as Map)['registered_on'] = date(
        stocked.add(const Duration(days: 10)),
      );
      expect(estimate(data)['fcr'], isNull);
    },
  );
  test('outward shifts adjust population basis and exclude pre-shift feed', () {
    final data = fixture();
    (data['archive'] as Map)['transfers'] = [
      {
        'shift_date': date(stocked.add(const Duration(days: 40))),
        'source_pond_id': 'pond',
        'destination_pond_id': null,
        'pl_shifted': 10000,
        'inherited_feed_kg': 3,
        'other_pond_name': 'Another pond',
      },
    ];
    final result = estimate(data);
    expect(
      result['estimated_survival_percent'],
      (biomass(32) * 100).round() * 100 / 90000,
    );
    (data['archive'] as Map)['feeds'] = [feed(39, 1000)];
    expect(estimate(data)['estimated_biomass_kg'], isNull);
    expect(estimate(data)['waiting_for'], 'FEED');
  });
  test('unknown shifted PL does not invent available stock', () {
    final data = fixture();
    (data['archive'] as Map)['transfers'] = [
      {
        'shift_date': date(stocked.add(const Duration(days: 39))),
        'source_pond_id': 'pond',
        'destination_pond_id': null,
        'inherited_feed_kg': 3,
        'other_pond_name': 'Another pond',
      },
    ];
    final result = estimate(data);
    expect(result['estimated_biomass_kg'], isNull);
    expect(result['average_body_weight_g'], 10);
    expect(result['waiting_for'], 'STOCK');
  });
  test(
    'nursery DOC retains its origin but ignores samples before physical arrival',
    () {
      final data = fixture();
      (data['cycle'] as Map).addAll(<String, Object>{
        'stocking_date': date(stocked.add(const Duration(days: 38))),
        'culture_origin_date': origin,
      });
      (data['archive'] as Map)['counts'] = [sample(37, 50), sample(40, 100)];
      final result = estimate(data);
      expect(
        result['estimate_basis_date'],
        date(stocked.add(const Duration(days: 40))),
      );
      expect(result['average_body_weight_g'], 10);
      expect(result['estimated_biomass_kg'], closeTo(biomass(32), 1e-9));
    },
  );
  test(
    'a valid server snapshot is preserved without mixing in current calculations',
    () {
      final data = fixture();
      data['insights'] = {
        'average_body_weight_g': 12.5,
        'estimated_biomass_kg': 1234,
        'estimate_basis_date': '2026-10-01',
      };
      final shared = SharedPondCycle.fromJson(data);
      expect(shared.viewerInsights, shared.insights);
      expect(shared.viewerInsights!['estimated_biomass_kg'], 1234);
    },
  );
  test(
    'Tiger uses real sampling but does not guess a server-configured feed rule',
    () {
      final result = estimate(fixture(species: 'TIGER'));
      expect(result['average_body_weight_g'], 10);
      expect(result['estimated_biomass_kg'], isNull);
      expect(result['waiting_for'], 'FEED_RULE');
    },
  );
  test('zero, negative and invalid counts do not produce infinite weight', () {
    final data = fixture(doc: 46);
    (data['archive'] as Map)['counts'] = [sample(46, 0), sample(45, -1)];
    final result = estimate(data);
    expect(result['average_body_weight_g'], isNull);
    expect(result['estimated_biomass_kg'], isNull);
    expect(result['waiting_for'], 'COUNT');
  });
  test('invalid DOC does not produce made-up dates or estimates', () {
    final data = fixture();
    (data['pond'] as Map)['doc'] = -1;
    expect(SharedPondCycle.fromJson(data).viewerInsights, isNull);
    (data['pond'] as Map).remove('doc');
    expect(SharedPondCycle.fromJson(data).viewerInsights, isNull);
  });
}
