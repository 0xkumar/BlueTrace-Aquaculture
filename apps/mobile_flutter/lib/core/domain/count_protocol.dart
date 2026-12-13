import '../models/models.dart';

/// Farmer-facing count schedule for the current crop.
///
/// DOC 31–45 is intentionally optional. A missing/stale count only becomes an
/// attention item from DOC 46. Unstocked ponds never show count warnings.
abstract final class PondCountProtocol {
  static const optionalFromDoc = 31;
  static const requiredFromDoc = 46;

  static const _invalidCount = FormatException(
    'Enter a count greater than zero with up to 2 decimal places.',
  );

  static double parseSampleCount(String text) {
    final value = text.trim();
    if (!RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(value)) {
      throw _invalidCount;
    }
    return validateSampleCount(double.tryParse(value));
  }

  static double validateSampleCount(double? count) {
    if (count == null ||
        !count.isFinite ||
        count < 0.01 ||
        count > 99999999.99 ||
        (count * 100 - (count * 100).round()).abs() > 0.00001) {
      throw _invalidCount;
    }
    return count;
  }

  static DataStatus status({
    required int doc,
    required double? latestCount,
    required int? countAgeDays,
    int maxCountAgeDays = 5,
    bool stocked = true,
  }) {
    if (!stocked || doc < 0) return DataStatus.unstocked;
    if (doc < optionalFromDoc) {
      return latestCount == null || (countAgeDays ?? 0) > maxCountAgeDays
          ? DataStatus.countNotDue
          : DataStatus.good;
    }
    if (doc < requiredFromDoc) {
      return latestCount == null || (countAgeDays ?? 0) > maxCountAgeDays
          ? DataStatus.countOptional
          : DataStatus.good;
    }
    if (latestCount == null) return DataStatus.missing;
    return (countAgeDays ?? maxCountAgeDays + 1) > maxCountAgeDays
        ? DataStatus.stale
        : DataStatus.good;
  }

  static bool needsAttention(DataStatus status) => switch (status) {
    DataStatus.warning || DataStatus.stale || DataStatus.missing => true,
    _ => false,
  };
}
