import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'dart:convert';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/feeding_tray_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/quick_input.dart';
import 'package:aqualedger_mobile/core/domain/tray_observation.dart';
import 'package:aqualedger_mobile/features/farmer/feeding_tray_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'record_form_test_support.dart';

Future<void> pumpTray(
  WidgetTester tester, {
  double scale = 1,
  QuickPond? pond,
  bool withFeeds = true,
}) async {
  if (withFeeds) await seedTrayDayFeeds(pondId: pond?.id ?? 'pond');
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        quickInputRepositoryProvider.overrideWithValue(
          QuickInputRepository(demo: true),
        ),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(body: FeedingTrayForm(pond: pond ?? testRecordPond())),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> trayTime(WidgetTester tester, String label, {int feed = 1}) async {
  final field = trayTimeField(feed);
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(label).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> trayChoices(WidgetTester tester, {int feed = 1}) async {
  for (var i = 1; i <= testRecordPond().trayCount; i++) {
    final choice = find.byKey(
      ValueKey(feed == 1 ? 'tray-$i-EMPTY' : 'feed-$feed-tray-$i-EMPTY'),
    );
    await tester.ensureVisible(choice);
    await tester.pumpAndSettle();
    await tester.tap(choice);
    await tester.pumpAndSettle();
  }
}

Future<void> trayAction(WidgetTester tester, String id, String action) async {
  final menu = find.byKey(ValueKey('tray-menu-$id'));
  if (menu.evaluate().isEmpty) {
    final list = find
        .byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        )
        .last;
    await tester.drag(list, const Offset(0, 4000));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(menu, 200, scrollable: list);
  }
  await tester.ensureVisible(menu);
  await tester.pumpAndSettle();
  await tester.tap(menu);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('$action-tray-$id')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(seedRecordPond);
  testWidgets(
    'recorded feeds create numbered sections with matching form controls',
    (tester) async {
      await pumpRecordForm(tester);
      final date = tester.getSize(find.byKey(const ValueKey('feed-date')));
      final save = tester.getSize(find.byKey(const ValueKey('save-feed')));
      final product = tester.getSize(
        find.byType(AquaDropdownFormField<String>),
      );
      await tester.pumpWidget(const SizedBox());
      await pumpTray(tester);
      expect(tester.getSize(find.byKey(const ValueKey('tray-date'))), date);
      expect(tester.getSize(find.byKey(const ValueKey('save-tray'))), save);
      expect(
        tester.getSize(find.byType(AquaDropdownFormField<int>).first).height,
        product.height,
      );
      expect(find.text('Feed 1 Check Tray'), findsOneWidget);
      expect(find.text('Feed 1 Check Tray Observation'), findsOneWidget);
      expect(find.text('Select Feed'), findsNothing);
      expect(find.textContaining('Morning'), findsNothing);
      expect(find.byType(Card), findsNothing);
      await selectTrayFeed(tester, 2);
      expect(find.text('Feed 2 Check Tray Observation'), findsOneWidget);
      await trayTime(tester, '2.30 hr', feed: 2);
      expect(
        tester
            .widget<AquaDropdownFormField<int>>(trayTimeField(2))
            .initialValue,
        150,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'save one feed at a time, open next feed automatically and edit saved readings',
    (tester) async {
      await pumpTray(tester);
      await tester.tap(find.byKey(const ValueKey('save-tray')));
      await tester.pumpAndSettle();
      expect(find.text('Choose a Check Tray Time for Feed 1.'), findsOneWidget);
      await selectTrayFeed(tester, 2);
      await trayTime(tester, '1.15 hr', feed: 2);
      await trayChoices(tester, feed: 2);
      await tester.tap(find.byKey(const ValueKey('save-tray')));
      await tester.pumpAndSettle();
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      var saved = await repo.observations(
        testRecordPond(),
        DateUtils.dateOnly(DateTime.now()),
      );
      expect(saved.map((row) => row.feedNumber), [2]);
      expect(saved.single.minutes, 75);
      await selectTrayFeed(tester, 1);
      expect(find.text('Feed 1 Check Tray Observation'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      await selectTrayFeed(tester, 1);
      await trayTime(tester, '2.30 hr');
      await trayChoices(tester);
      await tester.tap(find.byKey(const ValueKey('save-tray')));
      await tester.pumpAndSettle();
      saved = await repo.observations(
        testRecordPond(),
        DateUtils.dateOnly(DateTime.now()),
      );
      expect(saved.map((row) => row.feedNumber), [1, 2]);
      expect(saved.map((row) => row.minutes), [150, 75]);
      await selectTrayFeed(tester, 3);
      expect(find.text('Feed 3 Check Tray Observation'), findsOneWidget);
      await selectTrayFeed(tester, 1);
      await trayAction(tester, saved.first.id, 'edit');
      await trayTime(tester, '1.30 hr');
      await tester.tap(find.byKey(const ValueKey('save-tray')));
      await tester.pumpAndSettle();
      saved = await repo.observations(
        testRecordPond(),
        DateUtils.dateOnly(DateTime.now()),
      );
      expect(saved.map((row) => row.minutes), [90, 75]);
      final raw = (await SharedPreferences.getInstance())
          .getStringList(FeedingTrayRepository.demoKey)!
          .map((s) => jsonDecode(s) as Map);
      expect(
        raw.every(
          (row) => row['feeding_at'] == null && row['checking_at'] == null,
        ),
        isTrue,
      );
      expect(find.byKey(const ValueKey('add-tray-observation')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  test(
    'repository rejects missing trays, bad durations, stale changes and duplicate feed numbers',
    () async {
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      final date = DateUtils.dateOnly(DateTime.now());
      TrayObservation value({
        String id = 'tray-one',
        int minutes = 75,
        List<TrayReading>? readings,
        String? revision,
        DateTime? day,
      }) => TrayObservation(
        id: id,
        date: day ?? date,
        feedNumber: 1,
        minutes: minutes,
        readings: readings ?? List.filled(4, TrayReading.empty),
        revision: revision,
      );
      await repo.save(testRecordPond(), value());
      await repo.save(testRecordPond(), value());
      for (final bad in [
        value(minutes: 74),
        value(readings: [TrayReading.empty]),
        value(minutes: 90, revision: 'stale'),
        value(id: 'another'),
        value(day: date.add(const Duration(days: 1))),
      ]) {
        await expectLater(
          repo.save(testRecordPond(), bad),
          throwsFormatException,
        );
      }
      await repo.save(
        testRecordPond(),
        value(
          minutes: 90,
          revision: (await repo.observations(
            testRecordPond(),
            date,
          )).single.revision,
        ),
      );
      expect(
        (await repo.observations(testRecordPond(), date)).single.minutes,
        90,
      );
      expect(
        (await DemoAppRepository().pondHistory(
          'pond',
        )).trayChecks.single.checkAfterMinutes,
        90,
      );
    },
  );
  testWidgets(
    'narrow screens and larger text keep choices tappable without overflow',
    (tester) async {
      await pumpTray(tester, scale: 1.4);
      for (final width in [320.0, 360.0, 390.0]) {
        tester.view.physicalSize = Size(width, 844);
        await tester.pumpAndSettle();
        await selectTrayFeed(tester, 2);
        await tester.ensureVisible(
          find.byKey(const ValueKey('feed-2-tray-4-LOT')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('feed-2-tray-4-LOT')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final button = tester.getRect(find.byKey(const ValueKey('save-tray')));
        expect(button.bottom, lessThanOrEqualTo(844));
      }
    },
  );
}
