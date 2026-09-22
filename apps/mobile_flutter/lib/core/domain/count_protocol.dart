import '../models/models.dart';

/// Farmer-facing count schedule for the current crop.
///
/// DOC 30–44 is intentionally optional. A missing/stale count only becomes an
/// attention item from DOC 45. Unstocked ponds never show count warnings.
abstract final class PondCountProtocol {
  static const optionalFromDoc = 30;
  static const requiredFromDoc = 45;

  static DataStatus status({
    required int doc,
    required double? latestCount,
    required int? countAgeDays,
    int maxCountAgeDays = 8,
  }) {
    if (doc <= 0) return DataStatus.unstocked;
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
