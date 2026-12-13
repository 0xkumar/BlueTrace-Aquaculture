import 'dart:math' as math;

import '../models/models.dart';
import 'pond_insights_protocol.dart';
import 'sampling_growth.dart';

/// Reconstruct an absent shared snapshot from the authorized crop's records.
/// Matches the density/count, feed-date and stale-count rules in
/// 202610280001_sampling_observation_controls.sql. Never writes a snapshot or
/// queries an owner's endpoints. A supplied server snapshot takes precedence.
Map<String, dynamic>? sharedPondInsightsFromRecords({
  required Map<String, dynamic> pond,
  required Map<String, dynamic> cycle,
  required PondHistory history,
}) {
  final start = _date(cycle['stocking_date']);
  final origin =
      _date(cycle['culture_origin_date']) ??
      _date(pond['culture_origin_date']) ??
      start;
  final doc = _number(pond['doc']);
  if (start == null ||
      origin == null ||
      origin.isAfter(start) ||
      doc == null ||
      doc < 0 ||
      doc != doc.truncateToDouble()) {
    return null;
  }
  // DOC comes from the shared RPC in the farm's timezone; do not substitute
  // the visitor's device clock or infer the crop age from its first record.
  final today = origin.add(Duration(days: doc.toInt()));
  if (today.isBefore(start)) return null;
  final counts =
      history.counts
          .where(
            (sample) =>
                !_day(sample.date).isBefore(start) &&
                !_day(sample.date).isAfter(today) &&
                sample.count.isFinite &&
                sample.count > 0,
          )
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
  final current = counts.firstOrNull;
  final previous = current == null
      ? null
      : counts
            .where((sample) => _day(sample.date).isBefore(_day(current.date)))
            .firstOrNull;
  final countBased = doc > 30 && (current != null || doc > 45);
  final method = doc <= 25
      ? 'DENSITY_DOC'
      : countBased
      ? 'YESTERDAY_FEED'
      : 'DENSITY_FEED';
  final age = current == null
      ? null
      : today.difference(_day(current.date)).inDays;
  final stale = countBased && age != null && age > 5;
  final original =
      _number(pond['total_stocked_pl']) ??
      _number(cycle['total_seed']) ??
      ((_number(pond['purchased_pl']) ?? 0) + (_number(pond['bonus_pl']) ?? 0));
  final outward = history.feedTransfers
      .where(
        (transfer) => !transfer.incoming && !_day(transfer.date).isAfter(today),
      )
      .toList();
  final stockKnown = outward.every((transfer) => transfer.shiftedPl != null);
  final available = stockKnown
      ? math.max(
          0.0,
          original -
              outward.fold<double>(
                0,
                (sum, transfer) => sum + transfer.shiftedPl!,
              ),
        )
      : null;
  final lastShift = outward.isEmpty
      ? null
      : outward
            .map((transfer) => _day(transfer.date))
            .reduce((a, b) => a.isAfter(b) ? a : b);
  var basis = today;
  if (stale) {
    basis = [
      _day(current!.date),
      start.add(const Duration(days: 1)),
      if (lastShift != null) lastShift.add(const Duration(days: 1)),
    ].reduce((a, b) => a.isAfter(b) ? a : b);
  }
  final vannamei = pond['species'] == 'VANNAMEI';
  final area = _number(pond['area_square_meters']);
  double? weight;
  if (countBased) {
    if (current != null) weight = current.averageBodyWeightG;
  } else if (vannamei &&
      area != null &&
      area > 0 &&
      available != null &&
      available > 0) {
    weight = PondInsightsProtocol.weightByDensity(
      density: available * PondInsightsProtocol.earlySurvivalFraction / area,
      doc: doc.toInt(),
    );
  }
  final rate = vannamei && weight != null
      ? PondInsightsProtocol.feedPercent(weight)
      : null;
  double? biomass, survival;
  int? population;
  String? waiting;
  if (weight == null) waiting = countBased ? 'COUNT' : 'GROWTH_MODEL';
  if (!stockKnown || available == null || available <= 0) waiting ??= 'STOCK';
  if (method == 'DENSITY_DOC' &&
      weight != null &&
      available != null &&
      available > 0) {
    population = (available * PondInsightsProtocol.earlySurvivalFraction)
        .round();
    biomass =
        available * PondInsightsProtocol.earlySurvivalFraction * weight / 1000;
    survival = 95;
  } else if (weight != null && available != null && available > 0) {
    double? feedOn(DateTime date, {required bool includeFasting}) {
      if (date.isBefore(start) ||
          date.isAfter(today) ||
          (lastShift != null && date.isBefore(lastShift))) {
        return null;
      }
      final entries = history.feedEntries
          .where((entry) => _day(entry.date) == date)
          .toList();
      if (entries.any(
        (entry) => !entry.quantityKg.isFinite || entry.quantityKg < 0,
      )) {
        return null;
      }
      if (entries.isNotEmpty) {
        return entries.fold<double>(0, (sum, entry) => sum + entry.quantityKg);
      }
      if (includeFasting &&
          history.feedDays.any(
            (day) => _day(day.date) == date && day.fasting,
          )) {
        return 0;
      }
      return null;
    }

    final feed = stale
        ? basis.isAfter(today)
              ? null
              : feedOn(
                  basis.subtract(const Duration(days: 1)),
                  includeFasting: false,
                )
        : feedOn(today, includeFasting: true) ??
              feedOn(
                today.subtract(const Duration(days: 1)),
                includeFasting: true,
              );
    if (rate == null || rate <= 0) {
      // Tiger's active rule is server-configured and not part of the shared
      // response. Display its real count/weight/growth without guessing a rate.
      waiting ??= 'FEED_RULE';
    } else if (feed == null) {
      waiting ??= stale ? 'HISTORICAL_FEED' : 'FEED';
    } else {
      biomass = feed / (rate / 100);
      population = (biomass * 1000 / weight).round();
      survival = population * 100 / available;
    }
  }
  final growth = current != null && previous != null
      ? averageDailyGain(
          currentAbwG: current.averageBodyWeightG,
          currentDate: _day(current.date),
          previousAbwG: previous.averageBodyWeightG,
          previousDate: _day(previous.date),
        )
      : null;
  final opening = _number(cycle['previous_feed_kg']);
  final through = _date(cycle['previous_feed_through']);
  final registered = _date(cycle['registered_on']);
  final totalComplete = opening != null
      ? through == null || !basis.isBefore(through)
      : history.feedTransfers.any(
              (transfer) =>
                  transfer.incoming && !_day(transfer.date).isAfter(basis),
            ) ||
            (registered != null &&
                registered.difference(start).inDays >= 0 &&
                registered.difference(start).inDays <= 1);
  final feedTotal =
      (opening != null && (through == null || !basis.isBefore(through))
          ? opening
          : 0.0) +
      history.feedEntries
          .where(
            (entry) =>
                !_day(entry.date).isBefore(start) &&
                !_day(entry.date).isAfter(basis) &&
                (opening == null ||
                    through == null ||
                    basis.isBefore(through) ||
                    _day(entry.date).isAfter(through)),
          )
          .fold<double>(0, (sum, entry) => sum + entry.quantityKg);
  return {
    'estimate_source': 'shared_records',
    'estimate_method': method,
    'estimate_basis_date': _key(basis),
    'average_body_weight_g': weight,
    'estimated_biomass_kg': biomass,
    'estimated_population': population,
    'estimated_survival_percent': survival,
    'daily_growth_g': growth,
    'weekly_growth_g': growth == null ? null : growth * 7,
    'fcr':
        totalComplete &&
            biomass != null &&
            biomass > 0 &&
            feedTotal.isFinite &&
            feedTotal >= 0
        ? feedTotal / biomass
        : null,
    'count_sample_date': countBased && current != null
        ? _key(current.date)
        : null,
    'fcr_frozen': stale,
    'waiting_for': waiting,
  };
}

double? _number(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;
DateTime? _date(Object? value) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  return date == null ? null : _day(date);
}

DateTime _day(DateTime date) => DateTime.utc(date.year, date.month, date.day);
String _key(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
