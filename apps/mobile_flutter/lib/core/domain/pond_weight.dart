import 'package:intl/intl.dart';

import '../models/models.dart';
import 'count_protocol.dart';

/// One reading for both Pond Overview and Pond Insights. Growth estimates come
/// from the operational protocol; this never loads a separate target curve.
class PondWeightReading {
  const PondWeightReading({
    required this.grams,
    required this.detail,
    this.isEstimate = false,
    this.calculatedOn,
  });

  final double? grams;
  final String detail;
  final bool isEstimate;

  /// Actual saved estimate basis, calculation timestamp, or count sample date.
  /// Missing readings never acquire today's date merely because they are read.
  final DateTime? calculatedOn;

  factory PondWeightReading.fromInsights(
    PondInsightsData data,
    PondSummary? pond,
  ) {
    final modeled =
        data.estimateMethod == 'DENSITY_DOC' ||
        data.estimateMethod == 'DENSITY_FEED';
    final count = pond?.latestCount;
    final currentCount =
        count != null &&
        count.isFinite &&
        count > 0 &&
        (pond!.countAgeDays == null ||
            (pond.countAgeDays! >= 0 && pond.countAgeDays! < pond.doc));
    final sampled = data.countSampleDate;
    final savedCount =
        !modeled &&
        sampled != null &&
        (pond?.cultureStartDate == null ||
            !sampled.isBefore(pond!.cultureStartDate!));
    final doc = pond?.doc;
    final early = doc != null && doc <= 30;
    final countOnly = doc != null && doc >= PondCountProtocol.requiredFromDoc;
    // The backend uses these same stages. Guard delayed/older responses too:
    // an early count cannot replace the density estimate, and late ponds can
    // never display a density estimate while waiting for a supplied count.
    final useEstimate = early || (modeled && !currentCount && !countOnly);
    final countOverridesModel = !early && modeled && currentCount;
    final weight = early
        ? (modeled ? data.averageBodyWeightG : null)
        : countOverridesModel
        ? 1000 / count
        : modeled
        ? (countOnly ? null : data.averageBodyWeightG)
        : (pond == null || currentCount || savedCount)
        ? data.averageBodyWeightG ?? (currentCount ? 1000 / count : null)
        : null;
    final grams = weight != null && weight.isFinite && weight > 0
        ? weight
        : null;
    final date = grams == null
        ? null
        : countOverridesModel
        ? data.countSampleDate
        : data.estimateBasisDate ??
              data.calculatedAt?.toLocal() ??
              (useEstimate ? null : data.countSampleDate);
    return PondWeightReading(
      grams: grams,
      isEstimate: useEstimate,
      calculatedOn: date,
      detail: useEstimate
          ? 'Based on density & DOC'
          : data.countSampleDate != null
          ? 'Sampled ${DateFormat.yMMMd().format(data.countSampleDate!)}'
          : !countOverridesModel && data.averageBodyWeightG != null
          ? 'From saved sample'
          : currentCount
          ? 'From count ${count.toStringAsFixed(0)}'
          : 'Count required',
    );
  }

  String get formatted =>
      grams == null ? '—' : '${grams!.toStringAsFixed(2)} g';
}
