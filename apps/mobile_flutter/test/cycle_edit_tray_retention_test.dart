import 'package:aqualedger_mobile/core/data/feeding_tray_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/quick_input.dart';
import 'package:aqualedger_mobile/core/domain/tray_observation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'record_form_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'changing to two trays keeps four-tray corrections and requires two for new observations',
    () async {
      seedRecordPond();
      final repository = FeedingTrayRepository(
        QuickInputRepository(demo: true),
      );
      final originalPond = testRecordPond();
      final day = DateTime.now().subtract(const Duration(days: 2));
      final date = DateTime(day.year, day.month, day.day);
      final saved = await repository.save(
        originalPond,
        TrayObservation(
          id: 'original',
          date: date,
          feedNumber: 1,
          minutes: 60,
          readings: List.filled(4, TrayReading.empty),
        ),
      );
      final editedPond = QuickPond({
        ...originalPond.data,
        'check_tray_count': 2,
      });
      final corrected = await repository.save(
        editedPond,
        TrayObservation(
          id: saved.id,
          date: date,
          feedNumber: 1,
          minutes: 75,
          revision: saved.revision,
          readings: List.filled(4, TrayReading.few),
        ),
      );
      expect(corrected.readings.length, 4);
      await expectLater(
        repository.save(
          editedPond,
          TrayObservation(
            id: 'new-invalid',
            date: date,
            feedNumber: 2,
            minutes: 60,
            readings: List.filled(4, TrayReading.empty),
          ),
        ),
        throwsA(isA<FormatException>()),
      );
      await repository.save(
        editedPond,
        TrayObservation(
          id: 'new',
          date: date,
          feedNumber: 2,
          minutes: 60,
          readings: List.filled(2, TrayReading.empty),
        ),
      );
      expect(
        (await repository.observations(
          editedPond,
          date,
        )).map((row) => row.readings.length),
        [4, 2],
      );
    },
  );
}
