import 'package:aqualedger_mobile/core/domain/pond_activity.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/pond_activity.dart';

void main() {
  test('Feed labels use the saved session, including edits and deletions', () {
    for (final type in ['Add', 'Edit', 'Delete']) {
      final row = pondActivityJson(
        'feed',
        type: type,
        product: 'Avanti Starter',
      );
      for (final key in ['before_value', 'after_value']) {
        final value = row[key] as Map<String, dynamic>?;
        if (value != null) {
          value['session_number'] = key == 'before_value' ? 1 : 2;
          value['session_label'] = key == 'before_value' ? 'Feed 1' : 'Feed 2';
        }
      }
      final activity = PondActivity.fromJson(row);
      expect(activity.productLabel, type == 'Delete' ? 'Feed 1' : 'Feed 2');
      expect(activity.value['product'], 'Avanti Starter');
    }
  });

  test(
    'missing session labels fall back to recorded numbers, never a guess',
    () {
      expect(pondActivity('number', sessionNumber: 4).productLabel, 'Feed 4');
      expect(
        pondActivity(
          'blank',
          sessionNumber: 3,
          sessionLabel: '  ',
        ).productLabel,
        'Feed 3',
      );
      expect(
        pondActivity(
          'balance',
          sessionNumber: 5,
          sessionLabel: ' Daily balance ',
        ).productLabel,
        'Daily balance',
      );
      expect(
        pondActivity('missing', product: 'Avanti Starter').productLabel,
        'Feed',
      );
      expect(
        pondActivity(
          'minerals',
          category: 'Minerals',
          product: 'Calcium',
        ).productLabel,
        'Minerals',
      );
    },
  );

  test('Ponds sorts within each day; Time sorts timestamps and key ties', () {
    PondActivity event(String key, String pond, int hour, {int day = 15}) =>
        PondActivity.fromJson({
          ...pondActivityJson(key, pond: pond, day: day),
          'occurred_at': DateTime.utc(2026, 12, day, hour).toIso8601String(),
        });
    final source = [
      event('z', 'Pond 2', 14),
      event('y', 'Pond 1', 13),
      event('x', 'pond 2', 12),
      event('w', 'Pond 1', 11),
      event('v', 'Pond 1', 11),
      event('u', 'Pond 1', 23, day: 14),
    ];
    expect(
      sortedPondActivities(source, PondActivitySort.ponds).map((e) => e.key),
      ['y', 'w', 'v', 'z', 'x', 'u'],
    );
    expect(
      sortedPondActivities(
        source.reversed,
        PondActivitySort.time,
      ).map((e) => e.key),
      ['z', 'y', 'x', 'w', 'v', 'u'],
    );
    // Paging keeps the oldest raw event, rather than the last displayed pond.
    expect(source.map((e) => e.key), ['z', 'y', 'x', 'w', 'v', 'u']);
  });
}
