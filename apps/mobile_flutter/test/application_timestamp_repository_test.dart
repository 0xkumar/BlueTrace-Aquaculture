import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'demo pond applications store UTC and return device-local time',
    () async {
      final before = DateTime.now();
      final repository = DemoAppRepository();

      await repository.saveApplication(
        pondId: 'pond-1',
        catalogItemId: 'probiotic',
        displayName: 'Probiotic',
        quantity: 2,
        unit: 'kg',
        amount: 450,
      );

      final history = await repository.pondHistory('pond-1');
      final recorded = history.applications.single.date;
      final after = DateTime.now();
      expect(recorded.isUtc, isFalse);
      expect(recorded.isBefore(before), isFalse);
      expect(recorded.isAfter(after), isFalse);

      final prefs = await SharedPreferences.getInstance();
      final raw =
          jsonDecode(
                prefs.getStringList('aqualedger.demo.applications.v1')!.single,
              )
              as Map<String, dynamic>;
      expect(raw['application_date'] as String, endsWith('Z'));
    },
  );
}
