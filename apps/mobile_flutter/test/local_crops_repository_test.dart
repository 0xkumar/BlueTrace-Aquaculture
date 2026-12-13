import 'dart:convert';

import 'package:aqualedger_mobile/core/data/local_crops_repository.dart';
import 'package:aqualedger_mobile/core/domain/crop_name.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'custom names survive reopening, normalize duplicates and keep first expiry',
    () async {
      var now = DateTime.utc(2026, 8, 31, 12, 30);
      final repo = LocalCropsRepository(accountId: 'owner', now: () => now);
      expect(await repo.add('  My\t Crop  2026 '), 'My Crop 2026');
      expect(
        (await repo.entries()).single.expiresAt,
        DateTime.utc(2027, 2, 28, 12, 30),
      );
      now = DateTime.utc(2027, 1, 1);
      expect(
        await LocalCropsRepository(
          accountId: 'owner',
          now: () => now,
        ).add('my crop 2026'),
        'My Crop 2026',
      );
      expect(
        (await repo.entries()).single.expiresAt,
        DateTime.utc(2027, 2, 28, 12, 30),
      );
      now = DateTime.utc(2027, 2, 28, 12, 29, 59, 999, 999);
      expect(await repo.entries(), hasLength(1));
      now = DateTime.utc(2027, 2, 28, 12, 30);
      expect(await repo.entries(), isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('aqualedger.crops.local.v1:owner'), isEmpty);
      expect(await repo.add('My Crop 2026'), 'My Crop 2026');
      expect(
        (await repo.entries()).single.expiresAt,
        DateTime.utc(2027, 8, 28, 12, 30),
      );
    },
  );

  test('calendar retention clamps month ends and handles leap years', () {
    expect(
      LocalCropsRepository.sixMonthsAfter(DateTime.utc(2023, 8, 31)),
      DateTime.utc(2024, 2, 29),
    );
    expect(
      LocalCropsRepository.sixMonthsAfter(DateTime.utc(2026, 3, 31)),
      DateTime.utc(2026, 9, 30),
    );
    expect(
      LocalCropsRepository.sixMonthsAfter(DateTime.utc(2026, 11, 11)),
      DateTime.utc(2027, 5, 11),
    );
  });

  test('retired seasonal presets cannot become local suggestions', () async {
    final repo = LocalCropsRepository(
      accountId: 'owner',
      now: () => DateTime.utc(2026, 11, 11),
    );
    for (final name in [
      'summer crop 2026',
      'Winter Crop 2026',
      'Rainy Crop 2026',
    ]) {
      await expectLater(repo.add(name), throwsFormatException);
    }
    expect(await repo.entries(), isEmpty);
    expect(CropName.defaultsFor(DateTime(2026, 11, 11)), isEmpty);
  });

  test('accounts including demo phones have separate suggestions', () async {
    final a = LocalCropsRepository(accountId: 'a');
    final b = LocalCropsRepository(accountId: 'b');
    await a.add('Private Crop');
    expect(await b.entries(), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('aqualedger.demo.account-phone.v1', '1111111111');
    await LocalCropsRepository().add('Demo crop');
    await prefs.setString('aqualedger.demo.account-phone.v1', '2222222222');
    expect(await LocalCropsRepository().entries(), isEmpty);
  });

  test(
    'current and previous-year seasonal names stay retired across March',
    () async {
      var now = DateTime.utc(2027, 2, 28, 12);
      final repo = LocalCropsRepository(accountId: 'owner', now: () => now);
      await expectLater(repo.add('summer crop 2026'), throwsFormatException);
      expect(await repo.entries(), isEmpty);
      now = DateTime.utc(2027, 3, 1);
      await expectLater(repo.add('summer crop 2026'), throwsFormatException);
      await expectLater(repo.add('winter crop 2027'), throwsFormatException);
      expect(await repo.entries(), isEmpty);
    },
  );

  test(
    'concurrent repositories retain both names and only one copy of duplicates',
    () async {
      final a = LocalCropsRepository(accountId: 'owner');
      final b = LocalCropsRepository(accountId: 'owner');
      await Future.wait([
        a.add('Crop A'),
        b.add('Crop B'),
        b.add('crop a'),
        a.entries(),
      ]);
      expect((await a.entries()).map((e) => e.name), ['Crop A', 'Crop B']);
    },
  );

  test('invalid and reserved names are rejected without saving', () async {
    final repo = LocalCropsRepository(accountId: 'owner');
    for (final name in [
      '',
      '  ',
      'Enter Manually',
      CropName.manualOption,
      '__MANUAL_CROP__',
      'x' * 121,
      'Crop\u0000',
    ]) {
      await expectLater(repo.add(name), throwsFormatException);
    }
    expect(await repo.entries(), isEmpty);
  });

  test(
    'corrupt and expired suggestions are pruned without touching cycles',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('aqualedger.crops.local.v1:owner', [
        'broken',
        '{}',
        jsonEncode({'name': 5}),
        jsonEncode({'name': 'Old crop', 'expires_at': '2026-11-11T00:00:00Z'}),
        jsonEncode({
          'name': 'Winter Crop 2026',
          'expires_at': '2027-01-01T00:00:00Z',
        }),
        jsonEncode({
          'name': 'Future crop',
          'expires_at': '2027-01-01T00:00:00Z',
        }),
      ]);
      await prefs.setStringList('aqualedger.demo.pond_crop_cycles.v1', [
        'saved crop record',
      ]);
      final repo = LocalCropsRepository(
        accountId: 'owner',
        now: () => DateTime.utc(2026, 11, 11),
      );
      expect((await repo.entries()).map((e) => e.name), ['Future crop']);
      expect(prefs.getStringList('aqualedger.demo.pond_crop_cycles.v1'), [
        'saved crop record',
      ]);
    },
  );
}
