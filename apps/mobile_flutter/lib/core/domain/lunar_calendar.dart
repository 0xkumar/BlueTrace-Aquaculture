import 'dart:math' as math;

part 'lunar_longitude_terms.dart';

/// The geocentric lunar phase and tithi at one instant.
class LunarReading {
  const LunarReading._(this.at, this.phaseDegrees);

  final DateTime at;
  final double phaseDegrees;

  int get tithiNumber => (phaseDegrees / 12).floor() + 1;
  bool get waxing => phaseDegrees < 180;
  String get paksha => waxing ? 'Shukla' : 'Krishna';
  String get tithi {
    if (tithiNumber == 15) return 'Purnima';
    if (tithiNumber == 30) return 'Amavasya';
    return _tithiNames[(tithiNumber - 1) % 15];
  }

  String get tithiTelugu {
    if (tithiNumber == 15) return 'పౌర్ణమి';
    if (tithiNumber == 30) return 'అమావాస్య';
    return _teluguTithiNames[(tithiNumber - 1) % 15];
  }

  double get illuminatedFraction =>
      (1 - math.cos(phaseDegrees * math.pi / 180)) / 2;

  String get phaseName => switch (phaseDegrees) {
    < 1 || >= 359 => 'New moon',
    < 89 => 'Waxing crescent',
    < 91 => 'First quarter',
    < 179 => 'Waxing gibbous',
    < 181 => 'Full moon',
    < 269 => 'Waning gibbous',
    < 271 => 'Last quarter',
    _ => 'Waning crescent',
  };
}

/// A full or new moon, counted by the observer's local calendar dates.
class LunarEvent {
  const LunarEvent({
    required this.at,
    required this.isFullMoon,
    required this.daysLeft,
  });

  final DateTime at;
  final bool isFullMoon;
  final int daysLeft;
  String get name => isFullMoon ? 'Full moon' : 'New moon';
  String get tithi => isFullMoon ? 'Purnima' : 'Amavasya';
}

/// The four lunar dates in the user's moulting-care calendar.
enum MoultingEventKind {
  ashtami('అష్టమి'),
  navami('నవమి'),
  pournami('పౌర్ణమి'),
  amavasya('అమావాస్య');

  const MoultingEventKind(this.teluguName);
  final String teluguName;
}

/// An upcoming lunar care-calendar event, not a measurement of pond moulting.
class LunarMoultingEvent {
  const LunarMoultingEvent({
    required this.kind,
    required this.at,
    required this.daysLeft,
  });

  final MoultingEventKind kind;
  final DateTime at;
  final int daysLeft;
  String get nameTelugu => kind.teluguName;
}

/// Yesterday, today and tomorrow at the same clock time, plus the next event.
class LunarSnapshot {
  const LunarSnapshot({
    required this.readings,
    required this.event,
    required this.moultingEvent,
    required this.showMoultingReminder,
  });

  final List<LunarReading> readings;
  final LunarEvent event;
  final LunarMoultingEvent moultingEvent;
  final bool showMoultingReminder;
  LunarReading get today => readings[1];
}

/// Calculates lunar readings without network access or location permissions.
///
/// Tithis use the Moon's excess ecliptic longitude over the Sun, in 12 degree
/// intervals. These are readings at the current local clock time, rather than
/// a sunrise-based religious calendar. The Moon longitude uses Meeus chapter
/// 47's 60 periodic terms; the Sun uses chapter 25. The MIT-licensed Astronomia
/// adaptation and NASA imagery are credited in assets/licenses/lunar-sources.txt.
abstract final class LunarCalendar {
  static LunarReading readingAt(DateTime at) =>
      LunarReading._(at, phaseDegreesAt(at));

  static LunarSnapshot snapshotAt(DateTime now) {
    final readings = List.generate(3, (index) {
      final offset = index - 1;
      final at = now.isUtc
          ? DateTime.utc(
              now.year,
              now.month,
              now.day + offset,
              now.hour,
              now.minute,
              now.second,
              now.millisecond,
              now.microsecond,
            )
          : DateTime(
              now.year,
              now.month,
              now.day + offset,
              now.hour,
              now.minute,
              now.second,
              now.millisecond,
              now.microsecond,
            );
      return readingAt(at);
    });
    // Keep an event marked Today for its entire local date, including after
    // its precise instant. Starting at local midnight also avoids a stale
    // countdown of 15 days on the actual full/new moon day.
    final midnight = now.isUtc
        ? DateTime.utc(now.year, now.month, now.day)
        : DateTime(now.year, now.month, now.day);
    final full = phaseAfter(midnight, fullMoon: true);
    final newMoon = phaseAfter(midnight, fullMoon: false);
    final isFull = full.isBefore(newMoon);
    final eventAtUtc = isFull ? full : newMoon;
    final eventAt = now.isUtc ? eventAtUtc : eventAtUtc.toLocal();
    final days = DateTime.utc(
      eventAt.year,
      eventAt.month,
      eventAt.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    return LunarSnapshot(
      readings: List.unmodifiable(readings),
      event: LunarEvent(at: eventAt, isFullMoon: isFull, daysLeft: days),
      moultingEvent: moultingEventAfter(now),
      showMoultingReminder: _showMoultingReminder(now, readings[1]),
    );
  }

  static bool _showMoultingReminder(DateTime now, LunarReading today) {
    // Saptami through Dashami: one tithi before Ashtami, through one after
    // Navami. Apply the same four-tithi window in both pakshas.
    final dayInPaksha = (today.tithiNumber - 1) % 15 + 1;
    if (dayInPaksha >= 7 && dayInPaksha <= 10) return true;

    // Include the full/new moon's entire local date and the two civil dates
    // on either side, even after that event has left the upcoming countdown.
    final start = now.isUtc
        ? DateTime.utc(now.year, now.month, now.day - 2)
        : DateTime(now.year, now.month, now.day - 2);
    for (final fullMoon in [false, true]) {
      final event = phaseAfter(start, fullMoon: fullMoon);
      final local = now.isUtc ? event : event.toLocal();
      final days = DateTime.utc(
        local.year,
        local.month,
        local.day,
      ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
      if (days.abs() <= 2) return true;
    }
    return false;
  }

  /// Finds the next care-calendar event at or after [now].
  ///
  /// Ashtami and Navami use their astronomical tithi entry instants in both
  /// pakshas. Pournami and Amavasya use the full/new moon instants. After an
  /// event passes the footer advances, while the care reminder keeps its
  /// existing wider windows. Countdown days use local civil dates.
  static LunarMoultingEvent moultingEventAfter(DateTime now) {
    var bestAt = _angleAfter(now, 0);
    var bestKind = MoultingEventKind.amavasya;
    for (final (angle, kind) in const [
      (84.0, MoultingEventKind.ashtami),
      (96.0, MoultingEventKind.navami),
      (180.0, MoultingEventKind.pournami),
      (264.0, MoultingEventKind.ashtami),
      (276.0, MoultingEventKind.navami),
    ]) {
      final at = _angleAfter(now, angle);
      if (at.isBefore(bestAt)) {
        bestAt = at;
        bestKind = kind;
      }
    }
    final localAt = now.isUtc ? bestAt : bestAt.toLocal();
    final days = DateTime.utc(
      localAt.year,
      localAt.month,
      localAt.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    return LunarMoultingEvent(kind: bestKind, at: localAt, daysLeft: days);
  }

  /// Finds the first requested phase at or after [start], in UTC.
  static DateTime phaseAfter(DateTime start, {required bool fullMoon}) =>
      _angleAfter(start, fullMoon ? 180 : 0);

  static DateTime _angleAfter(DateTime start, double target) {
    var low = start.toUtc();
    var lowPhase = phaseDegreesAt(low);
    var remaining = _normalize(target - lowPhase);
    if (remaining < 0.000001) return low;
    for (var day = 0; day < 35; day++) {
      final high = low.add(const Duration(days: 1));
      final highPhase = phaseDegreesAt(high);
      final advance = _normalize(highPhase - lowPhase);
      if (advance >= remaining) {
        var right = high;
        while (right.difference(low).inSeconds > 1) {
          final middle = low.add(
            Duration(microseconds: right.difference(low).inMicroseconds ~/ 2),
          );
          final middlePhase = phaseDegreesAt(middle);
          final progress = _normalize(middlePhase - lowPhase);
          if (progress >= remaining) {
            right = middle;
          } else {
            remaining -= progress;
            low = middle;
            lowPhase = middlePhase;
          }
        }
        return right;
      }
      remaining -= advance;
      low = high;
      lowPhase = highPhase;
    }
    throw StateError('Could not bracket the next lunar phase.');
  }

  /// The Moon's excess ecliptic longitude over the Sun, in [0, 360) degrees.
  static double phaseDegreesAt(DateTime at) {
    final utc = at.toUtc();
    final year = utc.year + (utc.month - .5) / 12;
    final years = year - 2000;
    final deltaT = year < 2050
        ? 62.92 + .32217 * years + .005589 * years * years
        : -20 + 32 * math.pow((year - 1820) / 100, 2) - .5628 * (2150 - year);
    final jde =
        utc.microsecondsSinceEpoch / Duration.microsecondsPerDay +
        2440587.5 +
        deltaT / 86400;
    final t = (jde - 2451545) / 36525;
    final t2 = t * t;
    final t3 = t2 * t;
    final t4 = t3 * t;
    final meanMoon =
        218.3164477 +
        481267.88123421 * t -
        .0015786 * t2 +
        t3 / 538841 -
        t4 / 65194000;
    final elongation =
        297.8501921 +
        445267.1114034 * t -
        .0018819 * t2 +
        t3 / 545868 -
        t4 / 113065000;
    final sunAnomaly =
        357.5291092 + 35999.0502909 * t - .0001536 * t2 + t3 / 24490000;
    final moonAnomaly =
        134.9633964 +
        477198.8675055 * t +
        .0087414 * t2 +
        t3 / 69699 -
        t4 / 14712000;
    final latitudeArgument =
        93.272095 +
        483202.0175233 * t -
        .0036539 * t2 -
        t3 / 3526000 +
        t4 / 863310000;
    final eccentricity = 1 - .002516 * t - .0000074 * t2;
    var correction =
        3958 * _sin(119.75 + 131.849 * t) +
        1962 * _sin(meanMoon - latitudeArgument) +
        318 * _sin(53.09 + 479264.29 * t);
    for (final (d, m, moon, f, coefficient) in _longitudeTerms) {
      final weight = switch (m.abs()) {
        1 => eccentricity,
        2 => eccentricity * eccentricity,
        _ => 1.0,
      };
      correction +=
          coefficient *
          weight *
          _sin(
            d * elongation +
                m * sunAnomaly +
                moon * moonAnomaly +
                f * latitudeArgument,
          );
    }
    final moonLongitude = meanMoon + correction / 1000000;
    final meanSun = 280.46646 + 36000.76983 * t + .0003032 * t2;
    final solarMeanAnomaly = 357.52911 + 35999.05029 * t - .0001537 * t2;
    final sunLongitude =
        meanSun +
        (1.914602 - .004817 * t - .000014 * t2) * _sin(solarMeanAnomaly) +
        (.019993 - .000101 * t) * _sin(2 * solarMeanAnomaly) +
        .000289 * _sin(3 * solarMeanAnomaly);
    // Nutation in longitude is common to both positions and cancels. Correct
    // solar aberration before forming the apparent longitude difference.
    return _normalize(moonLongitude - sunLongitude + .00569);
  }

  static double _sin(double degrees) => math.sin(degrees * math.pi / 180);
  static double _normalize(double degrees) => degrees % 360;
}

const _tithiNames = [
  'Pratipada',
  'Dvitiya',
  'Tritiya',
  'Chaturthi',
  'Panchami',
  'Shashthi',
  'Saptami',
  'Ashtami',
  'Navami',
  'Dashami',
  'Ekadashi',
  'Dwadashi',
  'Trayodashi',
  'Chaturdashi',
];

const _teluguTithiNames = [
  'పాడ్యమి',
  'విదియ',
  'తదియ',
  'చవితి',
  'పంచమి',
  'షష్ఠి',
  'సప్తమి',
  'అష్టమి',
  'నవమి',
  'దశమి',
  'ఏకాదశి',
  'ద్వాదశి',
  'త్రయోదశి',
  'చతుర్దశి',
];
