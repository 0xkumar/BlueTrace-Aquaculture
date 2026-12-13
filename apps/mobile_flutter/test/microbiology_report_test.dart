import 'dart:convert';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'compact_sampling_harvest_test.dart' show pumpCompact;
import 'record_form_test_support.dart';

Finder colony(String name) =>
    find.byKey(ValueKey('quick-record-$name colonies'));
Future<List<Map<String, dynamic>>> savedMicrobiology() async =>
    ((await SharedPreferences.getInstance()).getStringList(
              'aqualedger.demo.pond_vibrio_reports.v1',
            ) ??
            [])
        .map((s) => Map<String, dynamic>.from(jsonDecode(s)))
        .toList();
void main() {
  setUp(seedRecordPond);
  testWidgets(
    'saved microbiology report edits and deletes its original record',
    (tester) async {
      final repo = QuickInputRepository(demo: true);
      await repo.saveVibrio(
        id: 'saved',
        pond: testRecordPond(),
        date: DateTime.now(),
        yellowColonies: 20,
        greenColonies: 5,
        totalBacteriaCount: 100,
        notes: 'Lab note',
      );
      await pumpCompact(tester, QuickInputKind.vibrio);
      expect(find.text('Add another report'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('save-daily-vibrio')));
      await tester.pumpAndSettle();
      await tester.enterText(colony('yellow'), '30');
      await tester.tap(find.byKey(const ValueKey('save-daily-vibrio')));
      await tester.pumpAndSettle();
      final corrected = (await savedMicrobiology()).single;
      expect(corrected['id'], 'saved');
      expect(corrected['total_vibrio_count'], 35);
      expect(corrected['total_bacteria_count'], 100);
      expect(corrected['notes'], 'Lab note');
      await tester.ensureVisible(
        find.byKey(const ValueKey('delete-microbiology-report')),
      );
      final delete = find.byKey(const ValueKey('delete-microbiology-report'));
      expect(
        find.ancestor(of: delete, matching: find.byType(ListView)),
        findsOneWidget,
      );
      expect(tester.getRect(delete).right, greaterThan(300));
      await tester.tap(
        find.byKey(const ValueKey('delete-microbiology-report')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('confirm-delete-microbiology')),
      );
      await tester.pumpAndSettle();
      expect((await savedMicrobiology()).single['deleted'], isTrue);
      expect(
        (await DemoAppRepository().pondHistory('pond')).vibrioReports,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'four controls save zero colonies with no invented plate count or notes',
    (tester) async {
      await pumpCompact(tester, QuickInputKind.vibrio);
      expect(QuickInputKind.vibrio.title, 'Add Microbiology Report');
      expect(find.text('Date'), findsOneWidget);
      expect(find.text('Total Count'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(2));
      expect(find.textContaining('Notes'), findsNothing);
      await tester.enterText(colony('yellow'), '0');
      await tester.pump();
      expect(find.text('0.00'), findsNothing);
      await tester.enterText(colony('green'), '0');
      await tester.pump();
      expect(find.text('0.00'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final row = (await savedMicrobiology()).single;
      expect(row['yellow_colonies'], 0);
      expect(row['green_colonies'], 0);
      expect(row['total_bacteria_count'], isNull);
      expect(row['notes'], '');
      final history = await DemoAppRepository().pondHistory('pond');
      expect(history.vibrioReports.single.totalVibrioCount, 0);
      expect(history.vibrioReports.single.totalBacteriaCount, isNull);
      expect(tester.widget<TextField>(colony('yellow')).controller!.text, '0');
    },
  );
  testWidgets(
    'changing a colony recalculates the total and invalid values retain the draft',
    (tester) async {
      await pumpCompact(tester, QuickInputKind.vibrio, width: 320, scale: 1.4);
      await tester.enterText(colony('yellow'), '0.1');
      await tester.enterText(colony('green'), '0.2');
      await tester.pump();
      expect(find.text('0.30'), findsOneWidget);
      await tester.enterText(colony('green'), '-1');
      await tester.pump();
      expect(find.text('-0.90'), findsNothing);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(await savedMicrobiology(), isEmpty);
      expect(
        tester.widget<TextField>(colony('yellow')).controller!.text,
        '0.1',
      );
      await tester.enterText(colony('green'), '1.2');
      await tester.pump();
      expect(find.text('1.30'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final row = (await savedMicrobiology()).single;
      expect(row['yellow_colonies'], 0.1);
      expect(row['green_colonies'], 1.2);
      expect(tester.takeException(), isNull);
    },
  );
  test(
    'counts fit stored precision and legacy plate-count reports remain intact',
    () async {
      final repo = QuickInputRepository(demo: true), pond = testRecordPond();
      for (final value in [
        double.nan,
        double.infinity,
        -1.0,
        0.001,
        1000000000000.0,
      ]) {
        await expectLater(
          repo.saveVibrio(
            id: 'bad',
            pond: pond,
            date: DateTime.now(),
            yellowColonies: value,
            greenColonies: 0,
            notes: '',
          ),
          throwsFormatException,
        );
      }
      await repo.saveVibrio(
        id: 'old',
        pond: pond,
        date: DateTime.now(),
        yellowColonies: 20,
        greenColonies: 5,
        totalBacteriaCount: 100,
        notes: 'Old note',
      );
      await repo.saveVibrio(
        id: 'new',
        pond: pond,
        date: DateTime.now().subtract(const Duration(days: 1)),
        yellowColonies: 3,
        greenColonies: 2,
        notes: '',
      );
      final reports = (await DemoAppRepository().pondHistory(
        'pond',
      )).vibrioReports;
      expect(reports.map((r) => r.totalVibrioCount), [25, 5]);
      expect(reports.map((r) => r.totalBacteriaCount), [100, null]);
      expect(reports.first.notes, 'Old note');
    },
  );
}
