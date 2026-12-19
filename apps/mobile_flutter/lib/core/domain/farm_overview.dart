import '../models/models.dart';
import 'pond_economics.dart';

class ReferencePrice {
  const ReferencePrice({
    required this.species,
    required this.count,
    required this.pricePerKg,
    required this.market,
  });
  final Species species;
  final double count, pricePerKg;
  final String market;
}

/// Verified inputs for one currently running crop, supplied by the backend.
class RunningFarmPondData {
  const RunningFarmPondData({
    required this.pondId,
    required this.cropId,
    required this.species,
    required this.count,
    required this.biomassKg,
    required this.population,
    required this.availablePl,
    required this.survivalPercent,
    required this.feedKg,
    required this.feedComplete,
    required this.canViewValue,
    this.hasRetainedEstimate = false,
  });

  factory RunningFarmPondData.fromJson(Map<String, dynamic> row) {
    double? number(String key) {
      final value = row[key];
      final parsed = value is num
          ? value.toDouble()
          : value is String
          ? double.tryParse(value)
          : null;
      return parsed != null && parsed.isFinite && parsed >= 0 ? parsed : null;
    }

    final pondId = row['pond_id'];
    final cropId = row['crop_id'];
    final species = switch (row['species']) {
      'VANNAMEI' => Species.vannamei,
      'TIGER' => Species.tiger,
      _ => null,
    };
    if (pondId is! String ||
        pondId.isEmpty ||
        cropId is! String ||
        cropId.isEmpty ||
        species == null) {
      throw const FormatException('A running pond could not be verified.');
    }
    return RunningFarmPondData(
      pondId: pondId,
      cropId: cropId,
      species: species,
      count: number('count_value'),
      biomassKg: number('biomass_kg'),
      population: number('estimated_population'),
      availablePl: number('available_pl'),
      survivalPercent: number('survival_percent'),
      feedKg: number('total_feed_kg'),
      feedComplete: row['total_feed_complete'] == true,
      canViewValue: row['can_view_value'] == true,
      hasRetainedEstimate: row['has_retained_estimate'] == true,
    );
  }

  final String pondId, cropId;
  final Species species;
  final double? count,
      biomassKg,
      population,
      availablePl,
      survivalPercent,
      feedKg;
  final bool feedComplete, canViewValue, hasRetainedEstimate;
}

class FarmOverviewTotals {
  const FarmOverviewTotals({
    required this.pondCount,
    required this.biomassKg,
    required this.feedKg,
    required this.survivalPercent,
    required this.runningValueRupees,
    this.valuedPondCount = 0,
    this.above200PondCount = 0,
    this.hasRetainedEstimates = false,
  });

  factory FarmOverviewTotals.fromInputs(
    List<RunningFarmPondData> ponds, {
    required List<ReferencePrice>? prices,
  }) {
    final pondIds = <String>{};
    final cropIds = <String>{};
    var biomass = 0.0, feed = 0.0, population = 0.0, availablePl = 0.0;
    var valuePaise = BigInt.zero;
    const maximumExactInteger = 9007199254740991.0;
    final maximumExactPaise = BigInt.from(maximumExactInteger);
    var biomassComplete = true, feedComplete = true, survivalComplete = true;
    var valueComplete = true, retained = false;
    var valueOverflow = false;
    var valuedPonds = 0, above200 = 0;
    bool valid(double? value) => value != null && value.isFinite && value >= 0;

    final bySpecies = <Species, Map<double, double>>{};
    var pricesValid = prices != null;
    for (final price in prices ?? <ReferencePrice>[]) {
      if (price.market != 'India' || price.count > 200) continue;
      if (!valid(price.count) || price.count == 0 || !valid(price.pricePerKg)) {
        pricesValid = false;
        continue;
      }
      final map = bySpecies.putIfAbsent(price.species, () => {});
      if (map.containsKey(price.count) &&
          map[price.count] != price.pricePerKg) {
        pricesValid = false;
      }
      map[price.count] = price.pricePerKg;
    }

    for (final pond in ponds) {
      if (!pondIds.add(pond.pondId) || !cropIds.add(pond.cropId)) {
        throw const FormatException(
          'Running pond totals contain a duplicate crop.',
        );
      }
      retained |= pond.hasRetainedEstimate;
      if (valid(pond.biomassKg)) {
        biomass += pond.biomassKg!;
      } else {
        biomassComplete = false;
      }
      if (pond.feedComplete && valid(pond.feedKg)) {
        feed += pond.feedKg!;
      } else {
        feedComplete = false;
      }

      if (pond.availablePl == 0 && pond.population == 0) {
        // Fully shifted ponds add no population or denominator.
      } else if (valid(pond.availablePl) &&
          pond.availablePl! > 0 &&
          valid(pond.population) &&
          valid(pond.survivalPercent)) {
        population += pond.population!;
        availablePl += pond.availablePl!;
      } else {
        survivalComplete = false;
      }

      final count = pond.count;
      if (valid(count) && count! > 200) {
        above200++;
        continue;
      }
      if (pond.availablePl == 0 &&
          pond.population == 0 &&
          pond.biomassKg == 0) {
        continue;
      }
      if (!valid(count) ||
          count! <= 0 ||
          !pond.canViewValue ||
          !valid(pond.biomassKg) ||
          !pricesValid) {
        valueComplete = false;
        continue;
      }
      final price = PondEconomics.priceForCount(
        countPerKg: count,
        countPrices: bySpecies[pond.species] ?? {},
      );
      final grams = pond.biomassKg! * 1000;
      final pricePaise = price == null ? null : price * 100;
      if (!valid(grams) ||
          grams > maximumExactInteger ||
          !valid(pricePaise) ||
          pricePaise! > maximumExactInteger) {
        valueComplete = false;
        continue;
      }
      // The database stores biomass to 3 decimals and rates to 2 decimals.
      // Integer grams/paise preserve PostgreSQL's half-up currency rounding.
      final pondPaise =
          (BigInt.from(grams.round()) * BigInt.from(pricePaise.round()) +
              BigInt.from(500)) ~/
          BigInt.from(1000);
      if (valuePaise + pondPaise > maximumExactPaise) {
        valueOverflow = true;
        continue;
      }
      valuePaise += pondPaise;
      valuedPonds++;
    }

    final survival = survivalComplete && availablePl > 0
        ? population / availablePl * 100
        : null;
    return FarmOverviewTotals(
      pondCount: ponds.length,
      biomassKg: biomassComplete && biomass.isFinite ? biomass : null,
      feedKg: feedComplete && feed.isFinite ? feed : null,
      survivalPercent: survival != null && survival.isFinite ? survival : null,
      // A known subtotal remains useful when another pond cannot be valued.
      // Keep an entirely unknown value distinct from a genuine zero, and
      // never present an overflowing sum as a partial valuation.
      runningValueRupees: !valueOverflow && (valueComplete || valuedPonds > 0)
          ? valuePaise.toDouble() / 100
          : null,
      valuedPondCount: valuedPonds,
      above200PondCount: above200,
      hasRetainedEstimates: retained,
    );
  }

  final int pondCount, valuedPondCount, above200PondCount;
  final double? biomassKg, feedKg, survivalPercent, runningValueRupees;
  final bool hasRetainedEstimates;
}
