import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/core/data/feeding_tray_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/quick_input.dart';
import 'package:aqualedger_mobile/core/domain/tray_observation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'record_form_test_support.dart';
import 'feeding_tray_form_test.dart' show pumpTray, trayAction;

DateTime get trayDay {
  final d = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
  return DateTime(d.year, d.month, d.day);
}

TrayObservation observation(
  String id,
  int feed,
  int minutes, {
  String? revision,
}) => TrayObservation(
  id: id,
  date: trayDay,
  feedNumber: feed,
  minutes: minutes,
  readings: List.filled(4, TrayReading.empty),
  revision: revision,
);
Future<void> changeTime(WidgetTester tester, String id, String value) async {
  final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
  final feed = (await repo.observations(
    testRecordPond(),
    trayDay,
  )).firstWhere((row) => row.id == id).feedNumber;
  await selectTrayFeed(tester, feed);
  final finder = find.byWidgetPredicate(
    (w) =>
        w is AquaDropdownFormField<int> &&
        (w.key as ValueKey?)?.value.toString().startsWith('tray-time-$id-') ==
            true,
  );
  await tester.scrollUntilVisible(
    finder,
    id == 'one' ? -200 : 200,
    scrollable: find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .last,
  );
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
  await tester.tap(find.text(value).last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() async {
    seedRecordPond();
    await seedTrayDayFeeds();
  });
  test(
    'feed choices come from the selected pond and date, including nonconsecutive feeds',
    () async {
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      await seedTrayDayFeeds(numbers: [2, 7]);
      await seedTrayDayFeeds(pondId: 'other', numbers: [4]);
      await seedTrayDayFeeds(
        date: trayDay.subtract(const Duration(days: 1)),
        numbers: [1, 3],
      );
      final choices = await repo.feedChoices(testRecordPond(), trayDay);
      expect(choices.map((f) => f.number), [2, 7]);
      expect(choices.first.quantity, 8);
      expect(choices.first.period, isEmpty);
      expect(choices.last.period, isEmpty);
      expect(
        (await repo.feedChoices(
          testRecordPond(),
          trayDay.subtract(const Duration(days: 1)),
        )).map((f) => f.number),
        [1, 3],
      );
    },
  );
  test(
    'shared batch save is atomic on stale rows and supports feed corrections',
    () async {
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      final initial = [observation('one', 1, 75), observation('two', 2, 90)];
      await repo.saveAll(testRecordPond(), initial);
      await repo.saveAll(testRecordPond(), initial);
      var saved = await repo.observations(testRecordPond(), trayDay);
      await expectLater(
        repo.saveAll(testRecordPond(), [
          observation('one', 1, 105, revision: saved.first.revision),
          observation('two', 2, 120, revision: 'stale'),
        ]),
        throwsFormatException,
      );
      saved = await repo.observations(testRecordPond(), trayDay);
      expect(saved.map((r) => r.minutes), [75, 90]);
      await repo.saveAll(testRecordPond(), [
        observation('one', 2, 105, revision: saved.first.revision),
        observation('two', 1, 120, revision: saved.last.revision),
      ]);
      saved = await repo.observations(testRecordPond(), trayDay);
      expect(saved.map((r) => r.id), ['two', 'one']);
      expect(saved.map((r) => r.minutes), [120, 105]);
      expect(
        (await QuickInputRepository(demo: true).feedDay('pond', trayDay)).total,
        26.5,
      );
      await expectLater(
        repo.saveAll(testRecordPond(), [
          observation('new-one', 3, 75),
          observation('new-two', 4, 75),
        ]),
        throwsFormatException,
      );
      expect((await repo.observations(testRecordPond(), trayDay)).length, 2);
    },
  );
  test(
    'new observations require recorded feeds while historic observations remain editable',
    () async {
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      final historic = await repo.save(
        testRecordPond(),
        observation('historic', 9, 75),
      );
      await repo.saveAll(testRecordPond(), [
        observation('historic', 9, 90, revision: historic.revision),
      ]);
      expect(
        (await repo.observations(testRecordPond(), trayDay)).single.minutes,
        90,
      );
      await expectLater(
        repo.saveAll(testRecordPond(), [observation('unrecorded', 8, 75)]),
        throwsFormatException,
      );
    },
  );
  testWidgets(
    'card menu Edit and Cancel restore observations, and Save commits both edits',
    (tester) async {
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      await repo.saveAll(testRecordPond(), [
        observation('one', 1, 75),
        observation('two', 2, 90),
      ]);
      await pumpTray(tester, withFeeds: false);
      await trayAction(tester, 'one', 'edit');
      expect(find.text('Save changes'), findsOneWidget);
      await changeTime(tester, 'one', '1.45 hr');
      await changeTime(tester, 'two', '2.00 hr');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        (await repo.observations(
          testRecordPond(),
          trayDay,
        )).map((r) => r.minutes),
        [75, 90],
      );
      await trayAction(tester, 'one', 'edit');
      await changeTime(tester, 'one', '1.45 hr');
      await changeTime(tester, 'two', '2.00 hr');
      await tester.tap(find.byKey(const ValueKey('save-tray')));
      await tester.pumpAndSettle();
      expect(
        (await repo.observations(
          testRecordPond(),
          trayDay,
        )).map((r) => r.minutes),
        [105, 120],
      );
      await selectTrayFeed(tester, 1);
      expect(find.byKey(const ValueKey('tray-menu-one')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'changing feeding date refreshes choices and confirms discarding a draft',
    (tester) async {
      final yesterday = trayDay.subtract(const Duration(days: 1));
      await seedTrayDayFeeds(date: yesterday, numbers: [7]);
      await pumpTray(tester, withFeeds: false);
      await selectTrayFeed(tester, 2);
      await tester.tap(find.byKey(const ValueKey('feed-2-tray-1-EMPTY')));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).last, const Offset(0, 4000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tray-date')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).last,
        '${yesterday.month}/${yesterday.day}/${yesterday.year}',
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(
        find.text('Your unsaved observations will be discarded.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Feed 7 Check Tray'), findsOneWidget);
      expect(find.text('Feed 7 Check Tray Observation'), findsOneWidget);
      expect(find.text('Feed 2 Check Tray'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('no feeds offers guidance and disables saving until feeds exist', (
    tester,
  ) async {
    await seedTrayDayFeeds(numbers: []);
    await pumpTray(tester, withFeeds: false);
    expect(
      find.text(
        'Add feed data for this date. A check tray section will appear for each feed.',
      ),
      findsOneWidget,
    );
    expect(find.text('Select Feed'), findsNothing);
    expect(find.byType(AquaDropdownFormField<int>), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('save-tray')))
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });
}
