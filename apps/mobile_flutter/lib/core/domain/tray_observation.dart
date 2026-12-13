import 'quick_input.dart';

const trayCheckMinutes = [60, 75, 90, 105, 120, 135, 150];
String trayCheckTimeLabel(int minutes) => switch (minutes) {
  60 => '1 hr',
  _ => '${minutes ~/ 60}.${(minutes % 60).toString().padLeft(2, '0')} hr',
};

class TrayObservation {
  const TrayObservation({
    required this.id,
    required this.date,
    required this.feedNumber,
    required this.minutes,
    required this.readings,
    this.revision,
  });
  final String id;
  final DateTime date;
  final int feedNumber, minutes;
  final List<TrayReading> readings;
  final String? revision;
  factory TrayObservation.fromJson(Map<String, dynamic> row) => TrayObservation(
    id: row['id'] as String,
    date: DateTime.parse(row['feeding_date'] as String),
    feedNumber: (row['feed_number'] as num).toInt(),
    minutes:
        (row['check_after_minutes'] as num?)?.toInt() ??
        DateTime.parse(
          row['checking_at'],
        ).difference(DateTime.parse(row['feeding_at'])).inMinutes,
    readings: (row['readings'] as List)
        .map((code) => TrayReading.values.firstWhere((r) => r.code == code))
        .toList(),
    revision: row['updated_at'] as String?,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'feeding_date': date.toIso8601String().substring(0, 10),
    'feed_number': feedNumber,
    'check_after_minutes': minutes,
    'readings': readings.map((r) => r.code).toList(),
    'expected_revision': revision,
  };
  void validate(DateTime first, DateTime today, int trayCount) {
    if (date.isBefore(first) ||
        date.isAfter(today) ||
        feedNumber < 1 ||
        !trayCheckMinutes.contains(minutes) ||
        trayCount < 1 ||
        readings.length != trayCount) {
      throw const FormatException(
        'Choose a cycle date, a Check Tray Time and a result for every feeding tray.',
      );
    }
  }
}

class TrayFeedChoice {
  const TrayFeedChoice(this.number, {this.quantity, this.label});
  final int number;
  final double? quantity;
  final String? label;
  String get title => 'Feed $number';
  String get period => label ?? '';
}
