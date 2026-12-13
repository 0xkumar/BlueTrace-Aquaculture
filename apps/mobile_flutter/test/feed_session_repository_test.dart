import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'feed sessions retain entry time and remain editable after 48 hours',
    () async {
      final repository = DemoAppRepository();
      final now = DateTime.now();
      await repository.saveFeed(
        pondId: 'pond-a',
        date: now,
        session: 1,
        feedProductId: 'feed-a',
        quantityKg: 12.5,
        idempotencyKey: 'first-feed',
      );
      final current = await repository.dailyFeedSessions('pond-a', now);
      expect(current[1]!.quantityKg, 12.5);
      expect(current[1]!.canCorrect, isTrue);

      final prefs = await SharedPreferences.getInstance();
      final rows = (prefs.getStringList('aqualedger.demo.feed.v1') ?? [])
          .map((row) => jsonDecode(row) as Map<String, dynamic>)
          .toList();
      rows.single['created_at'] = DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 48, minutes: 1))
          .toIso8601String();
      await prefs.setStringList(
        'aqualedger.demo.feed.v1',
        rows.map(jsonEncode).toList(),
      );

      await repository.saveFeed(
        pondId: 'pond-a',
        date: now,
        session: 1,
        feedProductId: 'feed-a',
        quantityKg: 13,
        idempotencyKey: 'correction',
      );
      final corrected = await repository.dailyFeedSessions('pond-a', now);
      expect(corrected[1]!.quantityKg, 13);
      expect(corrected[1]!.canCorrect, isTrue);
      await repository.deleteFeed(pondId: 'pond-a', date: now, session: 1);
      expect(await repository.dailyFeedSessions('pond-a', now), isEmpty);
    },
  );
}
