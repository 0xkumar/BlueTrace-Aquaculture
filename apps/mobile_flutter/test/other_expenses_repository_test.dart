import 'dart:convert';
import 'package:aqualedger_mobile/core/data/other_expenses_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late QuickPond pond;
  late OtherExpensesRepository repo;
  setUp(() {
    pond = QuickPond({
      'id': 'expense-pond',
      'name': 'Pond 01',
      'farm_id': 'farm',
      'species': 'VANNAMEI',
      'stocking_date': seedDate(
        storePlToday().subtract(const Duration(days: 10)),
      ),
      'purchased_pl': 100,
      'bonus_pl': 0,
      'check_tray_count': 4,
      'status': 'ACTIVE',
    });
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [jsonEncode(pond.data)],
    });
    repo = OtherExpensesRepository(QuickInputRepository(demo: true));
  });
  Map<String, dynamic> entry(
    String id, {
    String type = 'Labour',
    double amount = 1500,
    String note = '',
    String? revision,
  }) => {
    'id': id,
    'type': type,
    'amount': amount,
    'note': note,
    'revision': revision,
  };

  test(
    'atomic multi-entry save, persisted reload, retry and history economics',
    () async {
      final context = await repo.load(pond);
      final inputs = [
        entry('one'),
        entry('two', type: 'Generator costs', amount: 850),
      ];
      await repo.save(
        pond: pond,
        cycleId: context.cycleId,
        date: storePlToday(),
        entries: inputs,
      );
      await repo.save(
        pond: pond,
        cycleId: context.cycleId,
        date: storePlToday(),
        entries: inputs,
      );
      expect((await repo.load(pond)).rows, hasLength(2));
      final archive = await PondCycleHistoryRepository(
        demo: true,
      ).load(pond.id, context.cycleId!);
      expect(archive.history.financials!.otherManualExpensesRupees, 2350);
      expect(
        archive.history.financials!.expenses.where(
          (e) => e.dailyInputType != null,
        ),
        hasLength(2),
      );
    },
  );
  test(
    'revision edits update one entry, stale edits and deletes preserve money',
    () async {
      final context = await repo.load(pond);
      final first = (await repo.save(
        pond: pond,
        cycleId: context.cycleId,
        date: storePlToday(),
        entries: [entry('one')],
      )).single;
      final updated = (await repo.save(
        pond: pond,
        cycleId: context.cycleId,
        date: storePlToday(),
        entries: [
          entry(
            'one',
            amount: 2000.50,
            revision: first['updated_at'] as String,
          ),
        ],
      )).single;
      expect(updated['amount'], 2000.50);
      expect((await repo.load(pond)).rows, hasLength(1));
      await expectLater(
        repo.save(
          pond: pond,
          cycleId: context.cycleId,
          date: storePlToday(),
          entries: [
            entry('one', amount: 1900, revision: first['updated_at'] as String),
          ],
        ),
        throwsFormatException,
      );
      await expectLater(
        repo.delete(pond, context.cycleId, first),
        throwsFormatException,
      );
      await repo.delete(pond, context.cycleId, updated);
      await repo.delete(pond, context.cycleId, updated);
      expect((await repo.load(pond)).rows, isEmpty);
      await expectLater(
        repo.save(
          pond: pond,
          cycleId: context.cycleId,
          date: storePlToday(),
          entries: [entry('one')],
        ),
        throwsFormatException,
      );
    },
  );
  test(
    'invalid batch does not partially persist and rejects invalid money',
    () async {
      final context = await repo.load(pond);
      for (final amount in [0.0, -1.0, 10.999, double.nan, double.infinity]) {
        await expectLater(
          repo.save(
            pond: pond,
            cycleId: context.cycleId,
            date: storePlToday(),
            entries: [
              entry('one'),
              entry('bad', amount: amount),
            ],
          ),
          throwsFormatException,
        );
        expect((await repo.load(pond)).rows, isEmpty);
      }
    },
  );
  test(
    'future dates, wrong cycle, empty custom name and oversized note are rejected',
    () async {
      final context = await repo.load(pond);
      await expectLater(
        repo.save(
          pond: pond,
          cycleId: context.cycleId,
          date: storePlToday().add(const Duration(days: 1)),
          entries: [entry('one')],
        ),
        throwsFormatException,
      );
      await expectLater(
        repo.save(
          pond: pond,
          cycleId: 'previous',
          date: storePlToday(),
          entries: [entry('one')],
        ),
        throwsFormatException,
      );
      await expectLater(
        repo.save(
          pond: pond,
          cycleId: context.cycleId,
          date: storePlToday(),
          entries: [entry('one', type: ' ')],
        ),
        throwsFormatException,
      );
      await expectLater(
        repo.save(
          pond: pond,
          cycleId: context.cycleId,
          date: storePlToday(),
          entries: [entry('one', note: 'x' * 301)],
        ),
        throwsFormatException,
      );
    },
  );
  test(
    'custom categories preserve names and optional notes across reload',
    () async {
      final context = await repo.load(pond);
      await repo.save(
        pond: pond,
        cycleId: context.cycleId,
        date: storePlToday(),
        entries: [
          entry('custom', type: ' Pond bund repair ', note: '  Inlet work  '),
        ],
      );
      final row = (await repo.load(pond)).rows.single;
      expect(row['daily_input_type'], 'Pond bund repair');
      expect(row['description'], 'Inlet work');
      expect(row['category'], 'Other expenses');
    },
  );
}
