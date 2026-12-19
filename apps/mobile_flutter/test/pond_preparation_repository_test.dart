import 'dart:convert';

import 'package:aqualedger_mobile/core/data/daily_record_repository.dart';
import 'package:aqualedger_mobile/core/data/nursery_shifting_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/other_expenses_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_preparation_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_preparation.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final today = storePlToday();
  late QuickInputRepository quick;
  late InventoryRepository inventory;
  late PondPreparationRepository preparation;
  setUp(() {
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode({
          'id': 'prep-pond',
          'name': 'Pond A1',
          'farm_id': 'farm',
          'status': 'ACTIVE',
          'species': 'VANNAMEI',
          'stocking_date': null,
          'purchased_pl': 0,
          'bonus_pl': 0,
        }),
      ],
    });
    quick = QuickInputRepository(demo: true);
    inventory = InventoryRepository(demo: true);
    preparation = PondPreparationRepository(demo: true);
  });
  Future<QuickPond> pond() async => (await quick.ponds()).single;
  Future<String> purchase() async {
    await inventory.purchase(
      InventoryPurchase(
        farmId: 'farm',
        category: 'Chemicals',
        name: 'Bleaching powder',
        quantity: 20,
        unit: 'kg',
        price: 200,
        recordDate: today.subtract(const Duration(days: 5)),
      ),
      'purchase',
    );
    return (await inventory.stock('farm')).single.id;
  }

  PondRecordEntry treatment(String product, {double quantity = 4}) =>
      PondRecordEntry(
        id: 'application',
        date: today.subtract(const Duration(days: 2)),
        name: 'Bleaching powder',
        quantity: quantity,
        inventoryProductId: product,
      );

  test('phase depends on saved records, not cost or DOC', () {
    expect(
      PondPhase.resolve(running: false, preparationRecords: 0),
      PondPhase.ready,
    );
    expect(
      PondPhase.resolve(running: false, preparationRecords: 1),
      PondPhase.preparation,
    );
    expect(
      PondPhase.resolve(running: true, preparationRecords: 4),
      PondPhase.running,
    );
    expect(
      isPondPreparationDate(
        DateTime(2026, 12, 5, 1),
        DateTime(2026, 12, 5, 12),
      ),
      isFalse,
    );
    expect(
      isPondPreparationDate(DateTime(2026, 12, 4), DateTime(2026, 12, 5)),
      isTrue,
    );
  });
  test(
    'opening and reading an empty pond creates neither preparation nor crop',
    () async {
      expect((await pond()).preparationRecordCount, 0);
      expect((await preparation.history('prep-pond'))['applications'], isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(PondPreparationRepository.demoKey), isNull);
      expect(prefs.getStringList(QuickInputRepository.cyclesKey), isNull);
    },
  );
  test(
    'preparation treatment deducts once, retries and deletion restore stock',
    () async {
      final product = await purchase();
      final value = treatment(product);
      await inventory.saveRecordEntries(await pond(), [value], feed: false);
      await inventory.saveRecordEntries(await pond(), [value], feed: false);
      expect((await inventory.stock('farm')).single.remaining, 16);
      expect((await pond()).preparationRecordCount, 1);
      expect(
        (await preparation.history('prep-pond'))['preparation_cost_rupees'],
        40,
      );
      final saved = (await inventory.recordEntries(
        await pond(),
        feed: false,
      )).single;
      await inventory.deleteRecordEntry(await pond(), saved, feed: false);
      expect((await inventory.stock('farm')).single.remaining, 20);
      expect((await pond()).preparationRecordCount, 0);
    },
  );
  test('feeding stays locked before stocking', () async {
    final product = await purchase();
    await expectLater(
      inventory.saveRecordEntries(await pond(), [
        PondRecordEntry(
          id: 'feed',
          date: today,
          name: 'Feed',
          quantity: 1,
          inventoryProductId: product,
          session: 1,
          feedProductId: 'feed',
        ),
      ], feed: true),
      throwsFormatException,
    );
  });
  test(
    'zero-cost microbiology report creates preparation without stocking',
    () async {
      await quick.saveVibrio(
        id: 'report',
        pond: await pond(),
        date: today,
        yellowColonies: 0,
        greenColonies: 0,
        notes: 'Before stocking',
      );
      final p = await pond();
      expect(p.active, isFalse);
      expect(p.preparationRecordCount, 1);
      expect((await preparation.history(p.id))['preparation_cost_rupees'], 0);
      expect(
        await DailyRecordRepository(
          demo: true,
        ).recordedDates(p, DailyRecordKind.microbiology),
        [today],
      );
    },
  );
  test(
    'preparation expenses survive reload and are linked once after stocking',
    () async {
      final expenses = OtherExpensesRepository(quick);
      final context = await expenses.load(await pond());
      expect(context.cycleId, isNull);
      await expenses.save(
        pond: await pond(),
        cycleId: null,
        date: today.subtract(const Duration(days: 2)),
        entries: [
          {
            'id': 'labour',
            'type': 'Labour',
            'amount': 150.0,
            'note': 'Bleaching work',
          },
        ],
      );
      await quick.createCycle(
        await pond(),
        requestId: 'new-crop',
        totalSeed: 100,
        stockingDate: today,
        batchMonth: DateTime(today.year, today.month),
        trays: 4,
        hatchery: 'Hatchery',
        species: Species.vannamei,
        fromStore: false,
      );
      final p = await pond();
      expect(p.active, isTrue);
      final rows = (await expenses.load(p)).rows;
      expect(rows, hasLength(1));
      expect(rows.single['crop_id'], 'new-crop');
      expect(
        rows.single['expense_date'],
        seedDate(today.subtract(const Duration(days: 2))),
      );
      await preparation.summaries();
      expect((await expenses.load(p)).rows, hasLength(1));
    },
  );
  test(
    'late preparation uses original date after stocking and retains stock history',
    () async {
      final product = await purchase();
      await quick.createCycle(
        await pond(),
        requestId: 'new-crop',
        totalSeed: 100,
        stockingDate: today,
        batchMonth: DateTime(today.year, today.month),
        trays: 4,
        hatchery: 'Hatchery',
        species: Species.vannamei,
        fromStore: false,
      );
      await inventory.saveRecordEntries(await pond(), [
        treatment(product),
      ], feed: false);
      final history = await preparation.history('prep-pond');
      expect((history['applications'] as List).single['crop_id'], 'new-crop');
      expect((await inventory.stock('farm')).single.remaining, 16);
    },
  );
  test(
    'incoming nursery stocking binds preparation to the same pond and new crop',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final destination = await pond();
      await OtherExpensesRepository(quick).save(
        pond: destination,
        cycleId: null,
        date: today.subtract(const Duration(days: 2)),
        entries: [
          {'id': 'preparation-labour', 'type': 'Labour', 'amount': 150},
        ],
      );
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(destination.data),
        jsonEncode({
          'id': 'source',
          'farm_id': 'farm',
          'name': 'Nursery',
          'status': 'ACTIVE',
          'species': 'VANNAMEI',
          'stocking_date': seedDate(today.subtract(const Duration(days: 3))),
          'purchased_pl': 1000,
          'bonus_pl': 0,
          'check_tray_count': 2,
        }),
      ]);
      final target = await NurseryShiftingRepository(demo: true).saveShift(
        NurseryShiftRequest(
          requestId: 'shift',
          sourcePondId: 'source',
          destinationPondId: 'prep-pond',
          shiftDate: today,
          shiftedPl: 100,
        ),
      );
      final history = await preparation.history(target);
      expect(history['preparation_record_count'], 1);
      expect(history['preparation_cost_rupees'], 150);
      expect((history['expenses'] as List).single['pond_id'], target);
      expect(target, 'prep-pond');
      expect((history['expenses'] as List).single['crop_id'], 'shift');
      expect(
        (await preparation.history('prep-pond'))['preparation_record_count'],
        1,
      );
    },
  );
}
