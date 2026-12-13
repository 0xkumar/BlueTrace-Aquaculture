import 'dart:convert';

import 'package:aqualedger_mobile/core/data/daily_record_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/cycle_overview_summary.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'sampling_observation_controls_test.dart'
    show seedProtocol, protocolPond, today;
import 'compact_sampling_harvest_test.dart' show pumpCompact;
import 'record_form_test_support.dart';
import 'daily_record_retention_test.dart' as retention show chooseDay, fill;

Future<Map<String, dynamic>> addHarvest(
  QuickInputRepository repo,
  String id, {
  double weight = 100,
  double count = 40,
  double? price = 200,
  bool partial = true,
  DateTime? date,
  Map<String, dynamic>? original,
  String? buyer = 'Buyer',
}) => repo.saveHarvest(
  id: id,
  pond: protocolPond(),
  date: date ?? today,
  partial: partial,
  weight: weight,
  count: count,
  pricePerKg: price,
  buyer: buyer,
  notes: 'Recorded harvest',
  original: original,
);

Future<List<Map<String, dynamic>>> savedHarvests() async =>
    ((await SharedPreferences.getInstance()).getStringList(
              QuickInputRepository.harvestKey,
            ) ??
            [])
        .map((s) => Map<String, dynamic>.from(jsonDecode(s) as Map))
        .where((r) => r['deleted'] != true)
        .toList();

void main() {
  setUp(() => seedProtocol());
  test(
    'edit/delete recomputes exact harvest revenue, weight, dates and recorded survival',
    () async {
      final repo = QuickInputRepository(demo: true);
      final one = await addHarvest(
        repo,
        'one',
        date: today.subtract(const Duration(days: 2)),
      );
      final two = await addHarvest(
        repo,
        'two',
        weight: 50,
        count: 50,
        price: 300,
        partial: false,
      );
      await addHarvest(
        repo,
        'two',
        weight: 50,
        count: 50,
        price: 300,
        partial: false,
      );
      expect(await savedHarvests(), hasLength(2));
      final historyRepo = PondCycleHistoryRepository(demo: true);
      Future<PondCycleArchive> archive() =>
          historyRepo.load('pond', 'legacy-pond');
      final initial = await archive();
      expect(initial.history.financials!.realizedHarvestRevenueRupees, 35000);
      expect(initial.totalHarvestKg, 150);
      expect(CycleOverviewSummary.fromArchive(initial).totalSurvival, 6500);
      final corrected = await addHarvest(
        repo,
        'one',
        weight: 120,
        count: 60,
        price: 250,
        partial: false,
        date: today.subtract(const Duration(days: 1)),
        original: one,
      );
      final updated = await archive();
      expect(updated.totalHarvestKg, 170);
      expect(updated.history.financials!.realizedHarvestRevenueRupees, 45000);
      expect(updated.totalFeedUsed, initial.totalFeedUsed);
      expect(updated.totalExpenditure, initial.totalExpenditure);
      expect(CycleOverviewSummary.fromArchive(updated).totalSurvival, 9700);
      final dayRows = await DailyRecordRepository(
        demo: true,
      ).recordsForDate(protocolPond(), DailyRecordKind.harvest, today);
      expect(dayRows.map((r) => r['id']), ['two']);
      await repo.deleteHarvest(protocolPond(), two);
      final after = await archive();
      expect(after.totalHarvestKg, 120);
      expect(after.history.financials!.realizedHarvestRevenueRupees, 30000);
      expect(
        (await PondOverviewRepository(
          demo: true,
        ).cycles('pond')).single.harvestDate,
        today.subtract(const Duration(days: 1)),
      );
      await repo.deleteHarvest(protocolPond(), corrected);
      final empty = await archive();
      expect(empty.totalHarvestKg, 0);
      expect(empty.history.financials!.realizedHarvestRevenueRupees, 0);
      expect(empty.cycle.harvestDate, isNull);
      expect(CycleOverviewSummary.fromArchive(empty).totalSurvival, isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(
          prefs.getStringList(QuickInputRepository.pondsKey)!.single,
        )['status'],
        'ACTIVE',
      );
      await addHarvest(repo, 'fresh', weight: 10.125, price: 230.55);
      expect((await savedHarvests()).single['total_price'], 2334.32);
    },
  );
  test(
    'currency rounding matches numeric SQL and corrected harvests drive final cycle FCR',
    () async {
      final repo = QuickInputRepository(demo: true);
      final first = await addHarvest(
        repo,
        'first',
        date: today.subtract(const Duration(days: 2)),
      );
      final second = await addHarvest(repo, 'second', weight: 50);
      await addHarvest(
        repo,
        'first',
        weight: 120,
        original: first,
        date: today.subtract(const Duration(days: 1)),
      );
      await repo.deleteHarvest(protocolPond(), second);
      final tiny = await addHarvest(repo, 'tiny', weight: .015, price: 1);
      expect(tiny['total_price'], .02);
      await repo.deleteHarvest(protocolPond(), tiny);
      await repo.closeCycle('pond');
      final archive = await PondCycleHistoryRepository(
        demo: true,
      ).load('pond', 'legacy-pond');
      final summary = CycleOverviewSummary.fromArchive(archive);
      expect(summary.fcr, closeTo(archive.totalFeedUsed / 120, .0000001));
      expect(summary.totalSurvival, 4800);
    },
  );
  test(
    'one harvest per pond per day rejects additions and conflicting date edits',
    () async {
      final repo = QuickInputRepository(demo: true);
      final yesterday = today.subtract(const Duration(days: 1));
      final first = await addHarvest(repo, 'first', date: yesterday);
      final second = await addHarvest(repo, 'second');
      await expectLater(addHarvest(repo, 'duplicate'), throwsFormatException);
      await expectLater(
        addHarvest(repo, 'first', date: today, original: first),
        throwsFormatException,
      );
      expect(await savedHarvests(), hasLength(2));
      expect(
        (await savedHarvests()).first['harvest_date'],
        seedDate(yesterday),
      );
      final corrected = await addHarvest(
        repo,
        'second',
        weight: 120,
        original: second,
      );
      expect(corrected['weight_kg'], 120);
      await repo.deleteHarvest(protocolPond(), corrected);
      await addHarvest(repo, 'replacement');
      expect(await savedHarvests(), hasLength(2));
    },
  );
  test('concurrent new IDs cannot add a second harvest for a day', () async {
    final repo = QuickInputRepository(demo: true);
    final results = await Future.wait(
      ['one', 'two'].map((id) async {
        try {
          await addHarvest(repo, id);
          return true;
        } on FormatException {
          return false;
        }
      }),
    );
    expect(results.where((v) => v), hasLength(1));
    expect(await savedHarvests(), hasLength(1));
  });
  test(
    'legacy missing prices remain unknown after a quantity correction',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final legacy = <String, dynamic>{
        'id': 'legacy-harvest',
        'pond_id': 'pond',
        'crop_id': 'legacy-pond',
        'harvest_date': seedDate(today),
        'is_partial': true,
        'weight_kg': 100,
        'count_per_kg': 40,
        'price_per_kg': null,
        'total_price': null,
        'buyer_name': '',
        'notes': '',
        'updated_at': 'legacy-revision',
      };
      await prefs.setStringList(QuickInputRepository.harvestKey, [
        jsonEncode(legacy),
      ]);
      final repo = QuickInputRepository(demo: true);
      final corrected = await addHarvest(
        repo,
        'legacy-harvest',
        weight: 120,
        price: null,
        original: legacy,
      );
      expect(corrected['total_price'], isNull);
      final archive = await PondCycleHistoryRepository(
        demo: true,
      ).load('pond', 'legacy-pond');
      expect(archive.revenueComplete, isFalse);
      expect(CycleOverviewSummary.fromArchive(archive).profitLoss, isNull);
    },
  );
  test(
    'stale revisions and deleted IDs cannot overwrite or restore harvests',
    () async {
      final repo = QuickInputRepository(demo: true);
      final original = await addHarvest(repo, 'entry');
      final corrected = await addHarvest(
        repo,
        'entry',
        weight: 120,
        original: original,
      );
      await expectLater(
        repo.deleteHarvest(protocolPond(), original),
        throwsFormatException,
      );
      await expectLater(
        addHarvest(repo, 'entry', weight: 150, original: original),
        throwsFormatException,
      );
      expect((await savedHarvests()).single['weight_kg'], 120);
      await repo.deleteHarvest(protocolPond(), corrected);
      await repo.deleteHarvest(protocolPond(), corrected);
      await expectLater(
        addHarvest(repo, 'entry', original: original),
        throwsFormatException,
      );
      await expectLater(addHarvest(repo, 'entry'), throwsFormatException);
      await addHarvest(repo, 'replacement');
      await repo.deleteHarvest(protocolPond(), corrected);
      expect((await savedHarvests()).single['id'], 'replacement');
    },
  );
  test('quantity correction preserves hidden saved price and buyer', () async {
    final repo = QuickInputRepository(demo: true);
    final original = await addHarvest(repo, 'entry');
    final hidden = {...original, '_can_view_financials': false}
      ..remove('price_per_kg')
      ..remove('total_price')
      ..remove('buyer_name');
    final result = await addHarvest(
      repo,
      'entry',
      weight: 120,
      price: null,
      buyer: null,
      original: hidden,
    );
    expect(result.containsKey('price_per_kg'), isFalse);
    expect(result.containsKey('total_price'), isFalse);
    expect(result.containsKey('buyer_name'), isFalse);
    final persisted = (await savedHarvests()).single;
    expect(persisted['price_per_kg'], 200);
    expect(persisted['total_price'], 24000);
    expect(persisted['buyer_name'], 'Buyer');
  });
  test(
    'closed cycles and invalid measurements reject writes without changing records',
    () async {
      final repo = QuickInputRepository(demo: true);
      final original = await addHarvest(repo, 'entry');
      await expectLater(
        addHarvest(repo, 'entry', weight: -1, original: original),
        throwsFormatException,
      );
      await repo.closeCycle('pond');
      await expectLater(
        addHarvest(repo, 'entry', weight: 150, original: original),
        throwsFormatException,
      );
      await expectLater(
        repo.deleteHarvest(protocolPond(), original),
        throwsFormatException,
      );
      expect((await savedHarvests()).single['weight_kg'], 100);
    },
  );
  test(
    'live edits and deletion use exact IDs, revisions and server-computed totals',
    () async {
      final original = <String, dynamic>{
        'id': 'entry',
        'pond_id': 'pond',
        'harvest_date': seedDate(today),
        'weight_kg': 100,
        'count_per_kg': 40,
        'is_partial': true,
        'updated_at': '2026-10-01T10:00:00Z',
      };
      final updated = {
        ...original,
        'weight_kg': 120,
        'total_price': 24000,
        'updated_at': '2026-10-01T11:00:00Z',
      };
      final paths = <String>[];
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          paths.add(request.url.pathSegments.last);
          final body = jsonDecode(request.body) as Map;
          expect(body['p_pond'], 'pond');
          if (request.url.pathSegments.last == 'save_harvest_observation') {
            final entry = body['p_entry'] as Map;
            expect(entry['id'], 'entry');
            expect(entry['expected_revision'], original['updated_at']);
            expect(entry['weight_kg'], 120);
            expect(entry.containsKey('total_price'), isFalse);
            return http.Response(
              jsonEncode(updated),
              200,
              request: request,
              headers: {'content-type': 'application/json'},
            );
          }
          expect(body['p_entry'], 'entry');
          expect(body['p_expected_revision'], updated['updated_at']);
          return http.Response(
            'null',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = QuickInputRepository(demo: false, client: client);
      final saved = await addHarvest(
        repo,
        'entry',
        weight: 120,
        original: original,
      );
      await repo.deleteHarvest(protocolPond(), saved);
      expect(paths, ['save_harvest_observation', 'delete_harvest_observation']);
    },
  );
  testWidgets(
    'saved harvest can be edited, cancelled and deleted without adding duplicates',
    (tester) async {
      seedRecordPond();
      final repo = QuickInputRepository(demo: true);
      await repo.saveHarvest(
        id: 'saved',
        pond: testRecordPond(),
        date: today,
        partial: true,
        weight: 100,
        count: 40,
        pricePerKg: 200,
        buyer: 'Buyer',
        notes: 'Measured',
      );
      await pumpCompact(tester, QuickInputKind.harvest);
      expect(find.text('Add another harvest'), findsNothing);
      expect(find.text('One harvest per pond per day.'), findsOneWidget);
      final weight = find.byKey(const ValueKey('quick-record-harvest weight'));
      await tester.ensureVisible(
        find.byKey(const ValueKey('save-daily-harvest')),
      );
      await tester.tap(find.byKey(const ValueKey('save-daily-harvest')));
      await tester.pumpAndSettle();
      await tester.enterText(weight, '120');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(weight).controller!.text, '100');
      await tester.ensureVisible(
        find.byKey(const ValueKey('save-daily-harvest')),
      );
      await tester.tap(find.byKey(const ValueKey('save-daily-harvest')));
      await tester.pumpAndSettle();
      await tester.enterText(weight, '120');
      await tester.tap(find.byKey(const ValueKey('save-daily-harvest')));
      await tester.pumpAndSettle();
      expect((await savedHarvests()).single['weight_kg'], 120);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      final delete = find.byKey(const ValueKey('delete-harvest-observation'));
      await tester.ensureVisible(delete);
      await tester.pumpAndSettle();
      expect(
        find.ancestor(of: delete, matching: find.byType(ListView)),
        findsOneWidget,
      );
      expect(tester.getRect(delete).right, greaterThan(300));
      await tester.tap(delete);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await savedHarvests(), hasLength(1));
      await tester.tap(delete);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-delete-harvest')));
      await tester.pumpAndSettle();
      expect(await savedHarvests(), isEmpty);
      expect(tester.widget<TextField>(weight).controller!.text, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'backdated Save reloads an existing harvest for today instead of allowing another',
    (tester) async {
      seedRecordPond();
      final repo = QuickInputRepository(demo: true);
      await repo.saveHarvest(
        id: 'today',
        pond: testRecordPond(),
        date: today,
        partial: true,
        weight: 100,
        count: 40,
        pricePerKg: 200,
        buyer: 'Buyer',
        notes: 'Measured',
      );
      await pumpCompact(tester, QuickInputKind.harvest);
      await retention.chooseDay(
        tester,
        QuickInputKind.harvest,
        today.subtract(const Duration(days: 1)),
      );
      await retention.fill(tester, QuickInputKind.harvest);
      await tester.tap(find.byKey(const ValueKey('save-daily-harvest')));
      await tester.pumpAndSettle();
      expect(await savedHarvests(), hasLength(2));
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('quick-record-harvest weight')),
      );
      expect(field.controller!.text, '100');
      expect(field.enabled, isFalse);
      expect(find.text('Add another harvest'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'conflicting date edit keeps both harvests unchanged and Cancel restores original',
    (tester) async {
      seedRecordPond();
      final repo = QuickInputRepository(demo: true);
      final yesterday = today.subtract(const Duration(days: 1));
      for (final (id, day, kg) in [
        ('yesterday', yesterday, 50.0),
        ('today', today, 100.0),
      ]) {
        await repo.saveHarvest(
          id: id,
          pond: testRecordPond(),
          date: day,
          partial: true,
          weight: kg,
          count: 40,
          pricePerKg: 200,
          buyer: 'Buyer',
          notes: 'Measured',
        );
      }
      await pumpCompact(tester, QuickInputKind.harvest);
      await tester.tap(find.byKey(const ValueKey('save-daily-harvest')));
      await tester.pumpAndSettle();
      await retention.chooseDay(tester, QuickInputKind.harvest, yesterday);
      await tester.ensureVisible(
        find.byKey(const ValueKey('save-daily-harvest')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-daily-harvest')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Only one harvest per pond per day.'),
        findsOneWidget,
      );
      expect((await savedHarvests()).map((r) => r['weight_kg']).toList(), [
        50,
        100,
      ]);
      await tester.ensureVisible(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('quick-record-harvest weight')),
            )
            .controller!
            .text,
        '100',
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'legacy duplicate selector allows cleanup without silently removing saved data',
    (tester) async {
      seedRecordPond();
      final repo = QuickInputRepository(demo: true);
      final original = await repo.saveHarvest(
        id: 'older',
        pond: testRecordPond(),
        date: today,
        partial: true,
        weight: 100,
        count: 40,
        pricePerKg: 200,
        buyer: 'Buyer',
        notes: 'Measured',
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.harvestKey, [
        jsonEncode(original),
        jsonEncode({
          ...original,
          'id': 'latest',
          'weight_kg': 50,
          'total_price': 10000,
          'created_at': DateTime.now()
              .toUtc()
              .add(const Duration(seconds: 1))
              .toIso8601String(),
          'updated_at': DateTime.now()
              .toUtc()
              .add(const Duration(seconds: 1))
              .toIso8601String(),
        }),
      ]);
      await pumpCompact(tester, QuickInputKind.harvest);
      final selector = find.byType(AquaDropdownFormField<String>);
      await tester.ensureVisible(selector);
      await tester.pumpAndSettle();
      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('100 kg').last);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('quick-record-harvest weight')),
            )
            .controller!
            .text,
        '100',
      );
      final delete = find.byKey(const ValueKey('delete-harvest-observation'));
      await tester.ensureVisible(delete);
      await tester.pumpAndSettle();
      await tester.tap(delete);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-delete-harvest')));
      await tester.pumpAndSettle();
      expect((await savedHarvests()).single['id'], 'latest');
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('quick-record-harvest weight')),
            )
            .controller!
            .text,
        '50',
      );
      expect(tester.takeException(), isNull);
    },
  );
}
