import 'package:aqualedger_mobile/core/data/feeding_tray_repository.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'feeding_tray_form_test.dart'
    show pumpTray, trayAction, trayTime, trayChoices;
import 'record_form_test_support.dart';
import 'tray_feed_selection_test.dart' show observation, trayDay;

Future<void> tapDelete(WidgetTester tester, String id) async {
  final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
  final feed = (await repo.observations(
    testRecordPond(),
    trayDay,
  )).firstWhere((row) => row.id == id).feedNumber;
  await selectTrayFeed(tester, feed);
  await trayAction(tester, id, 'delete');
}

void main() {
  setUp(() async {
    seedRecordPond();
    await seedTrayDayFeeds();
  });
  testWidgets(
    'saved trays show Edit and Delete in the card menu and preserve readings',
    (tester) async {
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      await repo.saveAll(testRecordPond(), [observation('one', 1, 75)]);
      await pumpTray(tester);
      expect(find.text('Feed 1 Check Tray Observation'), findsOneWidget);
      final menu = find.byKey(const ValueKey('tray-menu-one'));
      expect(menu, findsOneWidget);
      expect(find.text('Edit observation'), findsNothing);
      expect(find.text('Delete observation'), findsNothing);
      expect(find.byKey(const ValueKey('edit-tray-one')), findsNothing);
      await tester.ensureVisible(menu);
      expect(tester.getRect(menu).right, greaterThan(300));
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.text('Edit observation'), findsOneWidget);
      expect(find.text('Delete observation'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('edit-tray-one')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tray-menu-one')), findsNothing);
      expect(find.text('Save changes'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('save-tray')))
            .onPressed,
        isNull,
      );
      expect(find.text('Feed 1 Check Tray Observation'), findsOneWidget);
      final time = tester.widget<AquaDropdownFormField<int>>(trayTimeField(1));
      expect(time.onChanged, isNotNull);
      expect(time.initialValue, 75);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'complete days use only card menus at narrow width and enlarged text',
    (tester) async {
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      await repo.saveAll(testRecordPond(), [
        observation('one', 1, 75),
        observation('two', 2, 90),
        observation('three', 3, 105),
      ]);
      await pumpTray(tester, scale: 1.4);
      tester.view.physicalSize = const Size(320, 844);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('save-tray')), findsNothing);
      await selectTrayFeed(tester, 2);
      await trayAction(tester, 'two', 'edit');
      expect(find.text('Save changes'), findsOneWidget);
      expect(
        tester
            .widget<AquaDropdownFormField<int>>(trayTimeField(2))
            .initialValue,
        90,
      );
      await trayTime(tester, '2.00 hr', feed: 2);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await selectTrayFeed(tester, 2);
      expect(
        tester
            .widget<AquaDropdownFormField<int>>(trayTimeField(2))
            .initialValue,
        90,
      );
      expect(find.byKey(const ValueKey('save-tray')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'deleting a saved observation preserves another feed draft for direct saving',
    (tester) async {
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      await repo.saveAll(testRecordPond(), [observation('one', 1, 75)]);
      await pumpTray(tester);
      await selectTrayFeed(tester, 2);
      await trayTime(tester, '1.30 hr', feed: 2);
      final reading = find.byKey(const ValueKey('feed-2-tray-1-EMPTY'));
      await tester.ensureVisible(reading);
      await tester.pumpAndSettle();
      await tester.tap(reading);
      await tester.pumpAndSettle();
      await tapDelete(tester, 'one');
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Cancel'),
        ),
      );
      await tester.pumpAndSettle();
      await selectTrayFeed(tester, 2);
      expect(
        tester
            .widget<AquaDropdownFormField<int>>(trayTimeField(2))
            .initialValue,
        90,
      );
      await tapDelete(tester, 'one');
      await tester.tap(find.byKey(const ValueKey('confirm-delete-tray')));
      await tester.pumpAndSettle();
      await selectTrayFeed(tester, 2);
      expect(
        tester
            .widget<AquaDropdownFormField<int>>(trayTimeField(2))
            .initialValue,
        90,
      );
      expect(
        find.descendant(of: reading, matching: find.byIcon(Icons.check_circle)),
        findsOneWidget,
      );
      await trayChoices(tester, feed: 2);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-tray')));
      await tester.pumpAndSettle();
      final saved = await repo.observations(testRecordPond(), trayDay);
      expect(saved.single.feedNumber, 2);
      expect(saved.single.minutes, 90);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'deletion restores the matching blank section and saved observations stay editable',
    (tester) async {
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      await repo.saveAll(testRecordPond(), [
        observation('one', 1, 75),
        observation('two', 2, 90),
        observation('three', 3, 105),
      ]);
      await pumpTray(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -4000));
      await tester.pumpAndSettle();
      expect(
        find.text('All feeds for this date have observations.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('add-tray-observation')), findsNothing);
      await tapDelete(tester, 'three');
      await tester.tap(find.byKey(const ValueKey('confirm-delete-tray')));
      await tester.pumpAndSettle();
      await selectTrayFeed(tester, 3);
      expect(find.text('Feed 3 Check Tray Observation'), findsOneWidget);
      expect(find.byKey(const ValueKey('add-tray-observation')), findsNothing);
      expect(
        tester
            .widget<AquaDropdownFormField<int>>(trayTimeField(3))
            .initialValue,
        isNull,
      );
      await selectTrayFeed(tester, 1);
      await trayAction(tester, 'one', 'edit');
      expect(find.text('Feed 1 Check Tray Observation'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await selectTrayFeed(tester, 3);
      expect(find.text('Feed 3 Check Tray Observation'), findsOneWidget);
      expect(
        (await repo.observations(
          testRecordPond(),
          trayDay,
        )).map((row) => row.feedNumber),
        [1, 2],
      );
    },
  );
  testWidgets(
    'adding another feed automatically opens its tray section after the date was complete',
    (tester) async {
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      await repo.saveAll(testRecordPond(), [
        observation('one', 1, 75),
        observation('two', 2, 90),
        observation('three', 3, 105),
      ]);
      await pumpTray(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -4000));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('add-tray-observation')), findsNothing);
      await seedTrayDayFeeds(numbers: [1, 2, 3, 4]);
      ProviderScope.containerOf(
        tester.element(find.byType(Scaffold)),
      ).invalidate(trayFeedChoicesProvider);
      await tester.pumpAndSettle();
      await selectTrayFeed(tester, 4);
      expect(find.text('Feed 4 Check Tray Observation'), findsOneWidget);
      expect(
        tester.widget<AquaDropdownFormField<int>>(trayTimeField(4)).onChanged,
        isNotNull,
      );
      await selectTrayFeed(tester, 1);
      expect(find.byKey(const ValueKey('tray-menu-one')), findsOneWidget);
    },
  );
  test(
    'deletion rejects stale/foreign requests, retries safely and prevents stale saves',
    () async {
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      final pond = testRecordPond();
      final saved = await repo.saveAll(pond, [
        observation('one', 1, 75),
        observation('two', 2, 90),
      ]);
      await expectLater(
        repo.delete(pond, observation('one', 1, 75, revision: 'stale')),
        throwsFormatException,
      );
      await expectLater(
        repo.delete(pond, observation('one', 1, 75)),
        throwsFormatException,
      );
      await expectLater(
        repo.delete(QuickPond({...pond.data, 'id': 'other'}), saved.first),
        throwsFormatException,
      );
      await repo.delete(pond, saved.first);
      await repo.delete(pond, saved.first);
      expect((await repo.observations(pond, trayDay)).map((v) => v.id), [
        'two',
      ]);
      expect(
        (await DemoAppRepository().pondHistory(
          pond.id,
        )).trayChecks.map((r) => r.feedNumber),
        [2],
      );
      await expectLater(repo.save(pond, saved.first), throwsFormatException);
      await expectLater(
        repo.saveAll(pond, [
          observation('two', 2, 120, revision: saved.last.revision),
          saved.first,
        ]),
        throwsFormatException,
      );
      expect((await repo.observations(pond, trayDay)).single.minutes, 90);
      await repo.saveAll(pond, [observation('new-one', 1, 105)]);
      expect((await repo.observations(pond, trayDay)).length, 2);
      expect((await repo.feedChoices(pond, trayDay)).map((f) => f.number), [
        1,
        2,
        3,
      ]);
    },
  );
  test(
    'deleting a legacy observation preserves the remaining implicit feed numbers',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(FeedingTrayRepository.demoKey, [
        for (final n in [1, 2])
          jsonEncode({
            'id': 'legacy-$n',
            'pond_id': 'pond',
            'feeding_at': trayDay
                .add(Duration(hours: n))
                .toUtc()
                .toIso8601String(),
            'checking_at': trayDay
                .add(Duration(hours: n + 1))
                .toUtc()
                .toIso8601String(),
            'readings': ['EMPTY', 'EMPTY', 'EMPTY', 'EMPTY'],
            'created_at': trayDay
                .add(Duration(hours: n))
                .toUtc()
                .toIso8601String(),
          }),
      ]);
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      final before = await repo.observations(testRecordPond(), trayDay);
      expect(before.map((r) => r.feedNumber), [1, 2]);
      await repo.delete(testRecordPond(), before.first);
      final after = await repo.observations(testRecordPond(), trayDay);
      expect(after.single.id, 'legacy-2');
      expect(after.single.feedNumber, 2);
    },
  );
  testWidgets(
    'delete confirmation can be cancelled, removes one row and makes its feed available',
    (tester) async {
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      await repo.saveAll(testRecordPond(), [
        observation('one', 1, 75),
        observation('two', 2, 90),
      ]);
      await pumpTray(tester);
      await tapDelete(tester, 'two');
      expect(find.text('Delete Feed 2 observation?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect((await repo.observations(testRecordPond(), trayDay)).length, 2);
      await tapDelete(tester, 'two');
      await tester.tap(find.byKey(const ValueKey('confirm-delete-tray')));
      await tester.pumpAndSettle();
      expect(
        (await repo.observations(testRecordPond(), trayDay)).single.id,
        'one',
      );
      await selectTrayFeed(tester, 2);
      expect(find.text('Feed 2 Check Tray Observation'), findsOneWidget);
      expect(
        tester
            .widget<AquaDropdownFormField<int>>(trayTimeField(2))
            .initialValue,
        isNull,
      );
      expect(find.byKey(const ValueKey('tray-menu-two')), findsNothing);
      await selectTrayFeed(tester, 1);
      expect(find.byKey(const ValueKey('tray-menu-one')), findsOneWidget);
      expect(
        tester.widget<AquaDropdownFormField<int>>(trayTimeField(1)).onChanged,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'deleting the last observation returns to a new blank observation',
    (tester) async {
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      await repo.saveAll(testRecordPond(), [observation('two', 2, 90)]);
      await pumpTray(tester);
      await tapDelete(tester, 'two');
      await tester.tap(find.byKey(const ValueKey('confirm-delete-tray')));
      await tester.pumpAndSettle();
      expect(await repo.observations(testRecordPond(), trayDay), isEmpty);
      await selectTrayFeed(tester, 1);
      expect(find.text('Feed 1 Check Tray Observation'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(find.text('Delete observation'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
