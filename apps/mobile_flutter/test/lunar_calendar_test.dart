import 'package:aqualedger_mobile/core/domain/lunar_calendar.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Next moulting calendar date', () {
    for (final (at, kind, day, beforeNumber, afterNumber) in [
      (DateTime.utc(2026, 12, 15, 23), MoultingEventKind.ashtami, 16, 7, 8),
      (DateTime.utc(2026, 12, 16, 23), MoultingEventKind.navami, 17, 8, 9),
      (
        DateTime.utc(2026, 12, 23, 1, 28),
        MoultingEventKind.pournami,
        24,
        15,
        16,
      ),
      (DateTime.utc(2026, 12, 8, 12), MoultingEventKind.amavasya, 9, 30, 1),
      (DateTime.utc(2026, 12, 29, 12), MoultingEventKind.ashtami, 30, 22, 23),
      (DateTime.utc(2026, 12, 30, 20), MoultingEventKind.navami, 31, 23, 24),
    ]) {
      test('$at chooses $kind before any later event', () {
        final event = LunarCalendar.moultingEventAfter(at);
        expect(event.kind, kind);
        expect(event.at.year, 2026);
        expect(event.at.month, 12);
        expect(event.at.day, day);
        expect(event.at.isBefore(at), isFalse);
        expect(
          LunarCalendar.readingAt(
            event.at.subtract(const Duration(minutes: 1)),
          ).tithiNumber,
          beforeNumber,
        );
        expect(
          LunarCalendar.readingAt(
            event.at.add(const Duration(minutes: 1)),
          ).tithiNumber,
          afterNumber,
        );
        final following = LunarCalendar.moultingEventAfter(
          event.at.add(const Duration(minutes: 1)),
        );
        expect(following.at.isAfter(event.at), isTrue);
        expect(
          following.kind,
          isNot(kind),
          reason:
              'Advance after the actual event instead of keeping a past date',
        );
      });
    }

    test(
      'Approved Navami and Pournami examples select the nearest future instant',
      () {
        final navami = LunarCalendar.snapshotAt(DateTime.utc(2026, 12, 16, 23));
        expect(navami.moultingEvent.nameTelugu, 'నవమి');
        expect(navami.moultingEvent.daysLeft, 1);
        final fullPassed = LunarCalendar.snapshotAt(
          DateTime.utc(2026, 12, 24, 12),
        );
        expect(fullPassed.moultingEvent.nameTelugu, 'అష్టమి');
        expect(fullPassed.moultingEvent.daysLeft, 6);
        expect(fullPassed.showMoultingReminder, isTrue);
      },
    );

    test(
      'Local event date and countdown cross the UTC year/date correctly',
      () {
        final now = DateTime(2027, 1, 7, 12);
        final event = LunarCalendar.moultingEventAfter(now);
        final reference = LunarCalendar.phaseAfter(
          now,
          fullMoon: false,
        ).toLocal();
        expect(event.kind, MoultingEventKind.amavasya);
        expect(event.at.isUtc, isFalse);
        expect(event.at.year, reference.year);
        expect(event.at.month, reference.month);
        expect(event.at.day, reference.day);
        expect(
          event.daysLeft,
          DateTime.utc(
            reference.year,
            reference.month,
            reference.day,
          ).difference(DateTime.utc(now.year, now.month, now.day)).inDays,
        );
        final monthBoundary = LunarCalendar.moultingEventAfter(
          DateTime.utc(2026, 12, 31, 23),
        );
        expect(monthBoundary.kind, MoultingEventKind.amavasya);
        expect(monthBoundary.at.year, 2027);
        expect(monthBoundary.at.month, 1);
        expect(monthBoundary.at.day, 7);
        expect(monthBoundary.daysLeft, 7);
      },
    );

    test('A month of dates always selects a nearby future care event', () {
      final kinds = <MoultingEventKind>{};
      final ashtamiPakshas = <bool>{};
      final navamiPakshas = <bool>{};
      for (var day = 0; day < 32; day++) {
        final now = DateTime.utc(2026, 12, 1 + day, 12);
        final event = LunarCalendar.moultingEventAfter(now);
        expect(event.at.isBefore(now), isFalse);
        expect(event.daysLeft, inInclusiveRange(0, 9));
        kinds.add(event.kind);
        final reading = LunarCalendar.readingAt(
          event.at.add(const Duration(minutes: 1)),
        );
        if (event.kind == MoultingEventKind.ashtami) {
          ashtamiPakshas.add(reading.waxing);
        }
        if (event.kind == MoultingEventKind.navami) {
          navamiPakshas.add(reading.waxing);
        }
      }
      expect(kinds, MoultingEventKind.values.toSet());
      expect(ashtamiPakshas, {true, false});
      expect(navamiPakshas, {true, false});
    });
  });

  group('Published US Naval Observatory phase times', () {
    // UTC fixtures, independently published by USNO. A three-minute tolerance
    // covers the compact solar model and the minute-rounded reference times.
    // https://aa.usno.navy.mil/calculated/moon/phases?date=2026-08-01&nump=50&format=t
    for (final (instant, full) in [
      ('2026-08-12T17:37:00Z', false),
      ('2026-08-28T04:18:00Z', true),
      ('2026-09-11T03:27:00Z', false),
      ('2026-09-26T16:49:00Z', true),
      ('2026-10-10T15:50:00Z', false),
      ('2026-10-26T04:12:00Z', true),
      ('2026-11-09T07:02:00Z', false),
      ('2026-11-24T14:53:00Z', true),
      ('2026-12-09T00:52:00Z', false),
      ('2026-12-24T01:28:00Z', true),
      ('2027-01-07T20:24:00Z', false),
      ('2027-01-22T12:17:00Z', true),
      ('2027-02-06T15:56:00Z', false),
      ('2027-02-20T23:23:00Z', true),
    ]) {
      test(instant, () {
        final expected = DateTime.parse(instant);
        final actual = LunarCalendar.phaseAfter(
          expected.subtract(const Duration(days: 10)),
          fullMoon: full,
        );
        expect(actual.difference(expected).inSeconds.abs(), lessThan(180));
      });
    }
  });

  test('Tithis progress across full and new moon boundaries', () {
    final start = DateTime.utc(2026, 12, 1);
    final newMoon = LunarCalendar.phaseAfter(start, fullMoon: false);
    final fullMoon = LunarCalendar.phaseAfter(start, fullMoon: true);
    for (final (instant, number, name, paksha) in [
      (newMoon.subtract(const Duration(minutes: 1)), 30, 'Amavasya', 'Krishna'),
      (newMoon.add(const Duration(minutes: 1)), 1, 'Pratipada', 'Shukla'),
      (fullMoon.subtract(const Duration(minutes: 1)), 15, 'Purnima', 'Shukla'),
      (fullMoon.add(const Duration(minutes: 1)), 16, 'Pratipada', 'Krishna'),
    ]) {
      final reading = LunarCalendar.readingAt(instant);
      expect(reading.tithiNumber, number);
      expect(reading.tithi, name);
      expect(reading.paksha, paksha);
    }
  });

  test('Day before full moon is nearly full with a small shadow', () {
    final reading = LunarCalendar.readingAt(DateTime.utc(2026, 12, 23, 1, 28));
    expect(reading.illuminatedFraction, greaterThan(.98));
    expect(reading.illuminatedFraction, lessThan(1));
    expect(reading.waxing, isTrue);
    expect(reading.phaseName, 'Waxing gibbous');
  });

  test('Waxing and waning quarters are half lit on opposite sides', () {
    final first = LunarCalendar.readingAt(DateTime.utc(2026, 12, 17, 5, 42));
    final last = LunarCalendar.readingAt(DateTime.utc(2026, 12, 30, 18, 59));
    expect(first.illuminatedFraction, closeTo(.5, .003));
    expect(last.illuminatedFraction, closeTo(.5, .003));
    expect(first.waxing, isTrue);
    expect(last.waxing, isFalse);
  });

  test(
    'Upcoming event remains Today after its instant until local midnight',
    () {
      final after = DateTime.utc(2026, 12, 24, 12);
      final today = LunarCalendar.snapshotAt(after);
      expect(today.event.isFullMoon, isTrue);
      expect(today.event.daysLeft, 0);
      final nextDay = LunarCalendar.snapshotAt(DateTime.utc(2026, 12, 25));
      expect(nextDay.event.isFullMoon, isFalse);
      expect(nextDay.event.daysLeft, 13);
    },
  );

  test(
    'Countdown uses calendar days rather than a rounded 24-hour duration',
    () {
      final snapshot = LunarCalendar.snapshotAt(
        DateTime.utc(2026, 12, 8, 23, 59),
      );
      expect(snapshot.event.name, 'New moon');
      expect(snapshot.event.daysLeft, 1);
      expect(snapshot.event.at.hour, 0);
      expect(snapshot.event.at.minute, 52);
    },
  );

  test(
    'Local readings retain civil dates and wall time over month changes',
    () {
      final now = DateTime(2026, 12, 31, 23, 50);
      final snapshot = LunarCalendar.snapshotAt(now);
      expect(snapshot.readings.map((r) => r.at.day), [30, 31, 1]);
      expect(snapshot.today.at, now);
      expect(snapshot.readings[2].at.year, 2027);
      for (final reading in snapshot.readings) {
        expect(reading.at.isUtc, isFalse);
        expect(reading.at.hour, 23);
        expect(reading.at.minute, 50);
      }
    },
  );

  test('Local calendar countdown handles daylight-saving changes', () {
    final now = DateTime(2026, 3, 7, 23, 55);
    final snapshot = LunarCalendar.snapshotAt(now);
    final expected = DateTime.utc(
      snapshot.event.at.year,
      snapshot.event.at.month,
      snapshot.event.at.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    expect(snapshot.event.daysLeft, expected);
    expect(snapshot.event.daysLeft, greaterThanOrEqualTo(0));
    expect(snapshot.event.daysLeft, lessThanOrEqualTo(16));
  });

  test('A full cycle has all 30 tithis, bounded phases and illumination', () {
    final start = DateTime.utc(2026, 12, 8);
    final numbers = <int>{};
    for (var hour = 0; hour < 31 * 24; hour++) {
      final reading = LunarCalendar.readingAt(start.add(Duration(hours: hour)));
      numbers.add(reading.tithiNumber);
      expect(reading.phaseDegrees, inInclusiveRange(0, 360));
      expect(reading.illuminatedFraction, inInclusiveRange(0, 1));
      expect(reading.tithi, isNotEmpty);
    }
    expect(numbers.length, 30);
  });

  test('Telugu names follow Amavasya and Pournami tithi boundaries', () {
    for (final (full, telugu, next) in [
      (false, 'అమావాస్య', 'పాడ్యమి'),
      (true, 'పౌర్ణమి', 'పాడ్యమి'),
    ]) {
      final event = LunarCalendar.phaseAfter(
        DateTime.utc(2026, 12, 1),
        fullMoon: full,
      );
      expect(
        LunarCalendar.readingAt(
          event.subtract(const Duration(minutes: 1)),
        ).tithiTelugu,
        telugu,
      );
      expect(
        LunarCalendar.readingAt(
          event.add(const Duration(minutes: 1)),
        ).tithiTelugu,
        next,
      );
    }
  });

  for (final eventDay in [
    DateTime.utc(2026, 12, 9),
    DateTime.utc(2026, 12, 24),
    DateTime.utc(2027, 1, 7),
  ]) {
    test(
      'Moulting reminder includes exactly two dates either side of $eventDay',
      () {
        for (var offset = -3; offset <= 3; offset++) {
          final now = DateTime.utc(
            eventDay.year,
            eventDay.month,
            eventDay.day + offset,
            23,
            59,
          );
          expect(
            LunarCalendar.snapshotAt(now).showMoultingReminder,
            offset.abs() <= 2,
            reason:
                'Calendar offset $offset, including the event day after its exact instant',
          );
        }
      },
    );
  }

  test(
    'Moulting reminder follows local event dates across a UTC date boundary',
    () {
      final eventLocal = DateTime.utc(2027, 1, 7, 20, 24).toLocal();
      for (var offset = -3; offset <= 3; offset++) {
        final now = DateTime(
          eventLocal.year,
          eventLocal.month,
          eventLocal.day + offset,
          12,
        );
        expect(
          LunarCalendar.snapshotAt(now).showMoultingReminder,
          offset.abs() <= 2,
        );
      }
    },
  );

  test(
    'Saptami through Dashami reminder applies in both pakshas with no extra days',
    () {
      const cases = {
        6: false,
        7: true,
        8: true,
        9: true,
        10: true,
        11: false,
        21: false,
        22: true,
        23: true,
        24: true,
        25: true,
        26: false,
      };
      final checked = <int>{};
      final start = DateTime.utc(2026, 12, 1);
      for (var hour = 0; hour < 31 * 24; hour++) {
        final at = start.add(Duration(hours: hour));
        final number = LunarCalendar.readingAt(at).tithiNumber;
        if (!cases.containsKey(number) || !checked.add(number)) continue;
        expect(
          LunarCalendar.snapshotAt(at).showMoultingReminder,
          cases[number],
          reason: 'Tithi $number',
        );
      }
      expect(checked, cases.keys.toSet());
    },
  );
}
