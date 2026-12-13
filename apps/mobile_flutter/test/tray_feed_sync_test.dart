import 'dart:async';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/feeding_tray_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/quick_input.dart';
import 'package:aqualedger_mobile/core/domain/tray_observation.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/feeding_tray_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'feeding_tray_form_test.dart' show pumpTray, trayTime, trayChoices;
import 'record_form_test_support.dart';

DateTime get _today {
  final india = DateTime.now().toUtc().add(
    const Duration(hours: 5, minutes: 30),
  );
  return DateTime(india.year, india.month, india.day);
}

void _invalidateFeeds(WidgetTester tester) {
  ProviderScope.containerOf(
    tester.element(find.byType(FeedingTrayForm)),
  ).invalidate(trayFeedChoicesProvider);
}

AquaDropdownFormField<int> _timeField(WidgetTester tester, int feed) =>
    tester.widget<AquaDropdownFormField<int>>(trayTimeField(feed));

class _DelayedSaveRepository extends FeedingTrayRepository {
  _DelayedSaveRepository() : super(QuickInputRepository(demo: true));

  final result = Completer<List<TrayObservation>>();
  List<TrayObservation>? submitted;

  @override
  Future<List<TrayObservation>> saveAll(
    QuickPond pond,
    List<TrayObservation> values,
  ) {
    submitted = values;
    return result.future;
  }
}

void main() {
  setUp(seedRecordPond);

  testWidgets(
    'feed refresh adds sections while retaining an unfinished draft',
    (tester) async {
      await seedTrayDayFeeds(numbers: [1, 2]);
      await pumpTray(tester, withFeeds: false);
      await selectTrayFeed(tester, 2);
      await trayTime(tester, '1.30 hr', feed: 2);
      final firstReading = find.byKey(const ValueKey('feed-2-tray-1-EMPTY'));
      await tester.ensureVisible(firstReading);
      await tester.pumpAndSettle();
      await tester.tap(firstReading);
      await tester.pumpAndSettle();
      final draftKey = _timeField(tester, 2).key;

      await seedTrayDayFeeds(numbers: [1, 2, 3]);
      _invalidateFeeds(tester);
      await tester.pumpAndSettle();
      await selectTrayFeed(tester, 2);
      expect(_timeField(tester, 2).key, draftKey);
      expect(_timeField(tester, 2).initialValue, 90);
      expect(
        find.descendant(
          of: firstReading,
          matching: find.byIcon(Icons.check_circle),
        ),
        findsOneWidget,
      );
      await selectTrayFeed(tester, 3);
      expect(_timeField(tester, 3).initialValue, isNull);
      await selectTrayFeed(tester, 2);
      expect(_timeField(tester, 2).initialValue, 90);
      await trayChoices(tester, feed: 2);
      await tester.tap(find.byKey(const ValueKey('save-tray')));
      await tester.pumpAndSettle();
      final saved = await FeedingTrayRepository(
        QuickInputRepository(demo: true),
      ).observations(testRecordPond(), _today);
      expect(saved.single.feedNumber, 2);
      expect(saved.single.minutes, 90);
      expect(saved.single.readings, List.filled(4, TrayReading.empty));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('removing a feed removes its untouched tray section', (
    tester,
  ) async {
    await seedTrayDayFeeds(numbers: [1, 2, 3]);
    await pumpTray(tester, withFeeds: false);
    await selectTrayFeed(tester, 2);
    expect(find.text('Feed 2 Check Tray Observation'), findsOneWidget);

    await seedTrayDayFeeds(numbers: [1, 3]);
    _invalidateFeeds(tester);
    await tester.pumpAndSettle();
    expect(find.text('Feed 2 Check Tray Observation'), findsNothing);
    expect(find.text('Feed 2 Check Tray'), findsNothing);
    await selectTrayFeed(tester, 3);
    expect(_timeField(tester, 3).initialValue, isNull);
    expect(
      await FeedingTrayRepository(
        QuickInputRepository(demo: true),
      ).observations(testRecordPond(), _today),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'saved observations stay visible and editable after feed removal',
    (tester) async {
      await seedTrayDayFeeds(numbers: [1, 2]);
      final repo = FeedingTrayRepository(QuickInputRepository(demo: true));
      await repo.saveAll(testRecordPond(), [
        TrayObservation(
          id: 'saved-two',
          date: _today,
          feedNumber: 2,
          minutes: 90,
          readings: List.filled(4, TrayReading.empty),
        ),
      ]);
      await pumpTray(tester, withFeeds: false);

      await seedTrayDayFeeds(numbers: []);
      _invalidateFeeds(tester);
      await tester.pumpAndSettle();
      expect(find.text('Feed 1 Check Tray'), findsNothing);
      expect(find.text('Feed 2 Check Tray'), findsOneWidget);
      await selectTrayFeed(tester, 2);
      expect(_timeField(tester, 2).initialValue, 90);
      expect(_timeField(tester, 2).onChanged, isNull);
      expect(find.byKey(const ValueKey('tray-menu-saved-two')), findsOneWidget);
      expect(find.byKey(const ValueKey('save-tray')), findsNothing);

      final menu = find.byKey(const ValueKey('tray-menu-saved-two'));
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('edit-tray-saved-two')));
      await tester.pumpAndSettle();
      await trayTime(tester, '1.45 hr', feed: 2);
      await tester.tap(find.byKey(const ValueKey('save-tray')));
      await tester.pumpAndSettle();
      final saved = await repo.observations(testRecordPond(), _today);
      expect(saved.single.id, 'saved-two');
      expect(saved.single.feedNumber, 2);
      expect(saved.single.minutes, 105);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a feed refresh during saving preserves the submitted observation',
    (tester) async {
      await seedTrayDayFeeds(numbers: [1]);
      final repo = _DelayedSaveRepository();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appRepositoryProvider.overrideWithValue(DemoAppRepository()),
            quickInputRepositoryProvider.overrideWithValue(repo.repo),
            feedingTrayRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: Scaffold(body: FeedingTrayForm(pond: testRecordPond())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await trayTime(tester, '1.15 hr');
      await trayChoices(tester);
      await tester.tap(find.byKey(const ValueKey('save-tray')));
      await tester.pump();
      expect(repo.submitted, hasLength(1));

      await seedTrayDayFeeds(numbers: []);
      _invalidateFeeds(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Feed 1 Check Tray'), findsOneWidget);

      repo.result.complete(repo.submitted!);
      await tester.pumpAndSettle();
      expect(find.text('Feed 1 Check Tray'), findsOneWidget);
      expect(
        find.byKey(ValueKey('tray-menu-${repo.submitted!.single.id}')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('save-tray')), findsNothing);
      expect(
        find.text(
          'Could not load or save observations. Check your connection and retry.',
        ),
        findsNothing,
      );
      await selectTrayFeed(tester, 1);
      expect(_timeField(tester, 1).initialValue, 75);
      expect(_timeField(tester, 1).onChanged, isNull);
      expect(tester.takeException(), isNull);
    },
  );
}
