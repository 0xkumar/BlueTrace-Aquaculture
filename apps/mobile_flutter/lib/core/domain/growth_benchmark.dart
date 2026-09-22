import '../models/models.dart';

enum GrowthStatus { poor, average, good, excellent }

extension GrowthStatusCopy on GrowthStatus {
  String get label => switch (this) {
    GrowthStatus.poor => 'Poor',
    GrowthStatus.average => 'Average',
    GrowthStatus.good => 'Good',
    GrowthStatus.excellent => 'Excellent',
  };

  String get databaseValue => name.toUpperCase();

  static GrowthStatus? fromDatabase(String? value) => switch (value) {
    'POOR' => GrowthStatus.poor,
    'AVERAGE' => GrowthStatus.average,
    'GOOD' => GrowthStatus.good,
    'EXCELLENT' => GrowthStatus.excellent,
    _ => null,
  };
}

class GrowthBenchmark {
  const GrowthBenchmark({
    required this.id,
    required this.species,
    required this.version,
    required this.expectedAbwByDoc,
  });
  final String id, version;
  final Species species;
  final Map<int, double> expectedAbwByDoc;

  double? expectedAbw(int doc) => expectedAbwByDoc[doc];

  double? expectedDailyGain(int doc) {
    final today = expectedAbw(doc);
    final yesterday = expectedAbw(doc - 1);
    if (today == null || yesterday == null) return null;
    return today - yesterday;
  }

  /// Demo-only fixture from approved anchor values. Production reads the fully
  /// versioned day-by-day curve from Supabase.
  factory GrowthBenchmark.fromAnchors({
    required String id,
    required String version,
    required Species species,
    required Map<int, double> anchors,
    int firstDoc = 1,
    int lastDoc = 150,
  }) {
    final points = anchors.keys.toList()..sort();
    final values = <int, double>{};
    for (var doc = firstDoc; doc <= lastDoc; doc++) {
      final exact = anchors[doc];
      if (exact != null) {
        values[doc] = exact;
        continue;
      }
      final left = points.lastWhere((point) => point < doc);
      final right = points.firstWhere((point) => point > doc);
      final fraction = (doc - left) / (right - left);
      values[doc] =
          anchors[left]! + (anchors[right]! - anchors[left]!) * fraction;
    }
    return GrowthBenchmark(
      id: id,
      species: species,
      version: version,
      expectedAbwByDoc: values,
    );
  }
}

class GrowthAssessment {
  const GrowthAssessment({
    required this.pondAbwG,
    required this.expectedAbwG,
    required this.performancePercent,
    required this.status,
  });
  final double pondAbwG, expectedAbwG, performancePercent;
  final GrowthStatus status;
  double get varianceG => pondAbwG - expectedAbwG;
}

GrowthAssessment assessGrowth({
  required double pondAbwG,
  required double expectedAbwG,
}) {
  final performance = pondAbwG / expectedAbwG * 100;
  final status = performance < 80
      ? GrowthStatus.poor
      : performance < 95
      ? GrowthStatus.average
      : performance <= 115
      ? GrowthStatus.good
      : GrowthStatus.excellent;
  return GrowthAssessment(
    pondAbwG: pondAbwG,
    expectedAbwG: expectedAbwG,
    performancePercent: performance,
    status: status,
  );
}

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
