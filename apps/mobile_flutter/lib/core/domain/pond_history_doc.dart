import '../models/models.dart';

DateTime _day(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);

/// Culture age follows the recorded crop origin even after the pond starts a
/// later crop. Never infer DOC from the first available observation.
DateTime? pondHistoryCultureOrigin(PondHistory history, DateTime date) {
  final day = _day(date);
  final starts = {
    for (final crop in history.cropCycles) _day(crop.stockingDate),
    if (history.currentCropStartDate != null)
      _day(history.currentCropStartDate!),
  }.where((start) => !start.isAfter(day)).toList()..sort();
  if (starts.isEmpty) return null;
  final start = starts.last;
  DateTime? savedOrigin;
  for (final crop in history.cropCycles) {
    if (_day(crop.stockingDate) == start) {
      savedOrigin = crop.cultureOriginDate;
      break;
    }
  }
  if (history.currentCropStartDate != null &&
      _day(history.currentCropStartDate!) == start) {
    savedOrigin = history.currentCultureOriginDate ?? savedOrigin;
  }
  final origin = _day(savedOrigin ?? start);
  return origin.isAfter(start) ? null : origin;
}

int? pondHistoryCultureDay(PondHistory history, DateTime date) {
  final origin = pondHistoryCultureOrigin(history, date);
  return origin == null ? null : _day(date).difference(origin).inDays;
}
