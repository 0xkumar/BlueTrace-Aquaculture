/// Average body weight gained per day between two recorded samples.
double? averageDailyGain({
  required double currentAbwG,
  required DateTime currentDate,
  required double previousAbwG,
  required DateTime previousDate,
}) {
  final days = currentDate.difference(previousDate).inDays;
  if (days <= 0) return null;
  return (currentAbwG - previousAbwG) / days;
}
