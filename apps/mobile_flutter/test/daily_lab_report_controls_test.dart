import 'dart:convert';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'add_water_report_test.dart' show waterPanel;
import 'record_form_test_support.dart';

Future<Map<String, dynamic>> repoReport(String key, String id) async =>
    (await SharedPreferences.getInstance())
        .getStringList(key)!
        .map((raw) => Map<String, dynamic>.from(jsonDecode(raw)))
        .firstWhere((row) => row['id'] == id);

void main() {
  setUp(seedRecordPond);
  final yesterday = DateTime.now().subtract(const Duration(days: 1));

  test(
    'Water allows one report per pond/day and edit/delete refresh history',
    () async {
      final repo = QuickInputRepository(demo: true), pond = testRecordPond();
      final today = DateTime.now();
      await repo.saveWater(
        id: 'today',
        pond: pond,
        date: today,
        readings: waterPanel,
        notes: 'Lab note',
        contextReadings: const {'chloride': 500},
      );
      await expectLater(
        repo.saveWater(
          id: 'duplicate',
          pond: pond,
          date: today,
          readings: waterPanel,
          notes: '',
        ),
        throwsFormatException,
      );
      await repo.saveWater(
        id: 'yesterday',
        pond: pond,
        date: yesterday,
        readings: waterPanel,
        notes: '',
      );
      final prefs = await SharedPreferences.getInstance();
      final rows =
          (prefs.getStringList('aqualedger.demo.pond_water_reports.v1') ?? []);
      expect(rows, hasLength(2));
      final original = await repoReport(
        'aqualedger.demo.pond_water_reports.v1',
        'today',
      );
      await expectLater(
        repo.saveWater(
          id: 'today',
          pond: pond,
          date: yesterday,
          readings: waterPanel,
          notes: '',
          original: original,
        ),
        throwsFormatException,
      );
      await repo.saveWater(
        id: 'today',
        pond: pond,
        date: today,
        readings: {...waterPanel, 'ph': 7.5},
        notes: 'Lab note',
        original: original,
      );
      final corrected = await repoReport(
        'aqualedger.demo.pond_water_reports.v1',
        'today',
      );
      expect(corrected['ph'], 7.5);
      expect(corrected['chloride'], 500);
      expect(corrected['notes'], 'Lab note');
      await expectLater(
        repo.deleteDailyLabReport(pond, 'water', original),
        throwsFormatException,
      );
      await repo.deleteDailyLabReport(pond, 'water', corrected);
      expect(
        (await DemoAppRepository().pondHistory('pond')).waterReports,
        hasLength(1),
      );
      await repo.saveWater(
        id: 'replacement',
        pond: pond,
        date: today,
        readings: waterPanel,
        notes: '',
      );
      expect(
        (await DemoAppRepository().pondHistory('pond')).waterReports,
        hasLength(2),
      );
    },
  );

  test(
    'Microbiology correction retains old plate count; deletion clears history',
    () async {
      final repo = QuickInputRepository(demo: true), pond = testRecordPond();
      final today = DateTime.now();
      await repo.saveVibrio(
        id: 'today',
        pond: pond,
        date: today,
        yellowColonies: 20,
        greenColonies: 5,
        totalBacteriaCount: 100,
        notes: 'Lab note',
      );
      await expectLater(
        repo.saveVibrio(
          id: 'duplicate',
          pond: pond,
          date: today,
          yellowColonies: 10,
          greenColonies: 5,
          notes: '',
        ),
        throwsFormatException,
      );
      await repo.saveVibrio(
        id: 'yesterday',
        pond: pond,
        date: yesterday,
        yellowColonies: 2,
        greenColonies: 3,
        notes: '',
      );
      final original = await repoReport(
        'aqualedger.demo.pond_vibrio_reports.v1',
        'today',
      );
      await expectLater(
        repo.saveVibrio(
          id: 'today',
          pond: pond,
          date: yesterday,
          yellowColonies: 25,
          greenColonies: 5,
          notes: '',
          original: original,
        ),
        throwsFormatException,
      );
      await repo.saveVibrio(
        id: 'today',
        pond: pond,
        date: today,
        yellowColonies: 25,
        greenColonies: 5,
        notes: '',
        original: original,
      );
      final corrected = await repoReport(
        'aqualedger.demo.pond_vibrio_reports.v1',
        'today',
      );
      expect(corrected['total_vibrio_count'], 30);
      expect(corrected['total_bacteria_count'], 100);
      expect(corrected['notes'], 'Lab note');
      await repo.deleteDailyLabReport(pond, 'microbiology', corrected);
      expect(
        (await DemoAppRepository().pondHistory('pond')).vibrioReports,
        hasLength(1),
      );
    },
  );
}
