import 'package:flutter_test/flutter_test.dart';
import 'package:aqualedger_mobile/core/domain/calculations.dart';
import 'package:aqualedger_mobile/core/domain/feed_rules.dart';
import 'package:aqualedger_mobile/core/models/models.dart';

void main() {
  test('count to ABW follows central contract', () {
    expect(PondCalculations.averageBodyWeightFromCount(50), 20);
  });
  test('biomass follows central contract', () {
    expect(
      PondCalculations.biomassKg(population: 180000, averageBodyWeightG: 20),
      3600,
    );
  });
  test('feed calculation fails closed without approved rule', () {
    expect(
      () => PondCalculations.recommendedFeedKg(
        biomassKg: 3600,
        approvedFeedPercent: null,
      ),
      throwsStateError,
    );
  });
  test('blueprint demo rule example is reproducible', () {
    expect(
      PondCalculations.recommendedFeedKg(
        biomassKg: 3600,
        approvedFeedPercent: 3.5,
      ),
      closeTo(126, 1e-9),
    );
  });

  test('invalid count is rejected', () {
    expect(
      () => PondCalculations.averageBodyWeightFromCount(0),
      throwsArgumentError,
    );
  });

  test('tiger 50-count and 50 kg feed follows the approved 3.2% rule', () {
    final abw = PondCalculations.averageBodyWeightFromCount(50);
    final percent = ShrimpFeedRules.percentFor(
      species: Species.tiger,
      averageBodyWeightG: abw,
    );
    final biomass = PondCalculations.estimatedBiomassFromFeed(
      averageDailyFeedKg: 50,
      approvedFeedPercent: percent,
    );

    expect(abw, 20);
    expect(percent, 3.2);
    expect(biomass, closeTo(1562.5, 1e-9));
    expect(
      PondCalculations.estimatedPopulationFromBiomass(
        biomassKg: biomass,
        averageBodyWeightG: abw,
      ),
      78125,
    );
  });

  test('vannamei uses its own body-weight feed band', () {
    expect(
      ShrimpFeedRules.percentFor(
        species: Species.vannamei,
        averageBodyWeightG: 20,
      ),
      2.75,
    );
  });

  test('insights begin on stocking day DOC 0', () {
    expect(PondCalculations.insightsStartDoc, 0);
  });
}
