import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/core/data/community_repository.dart';
import 'package:aqualedger_mobile/features/support/community_screens.dart';
import 'package:aqualedger_mobile/features/support/expert_screens.dart';
import 'package:aqualedger_mobile/features/support/support_page_design.dart';
import 'package:aqualedger_mobile/features/support/discussion_page_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support_redesign_test_support.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _open(
  WidgetTester tester,
  Widget screen,
  String path, {
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    supportTestApp(screen: screen, path: path, textScale: textScale),
  );
  await tester.pumpAndSettle();
}

Future<void> _filter(WidgetTester tester, String label) async {
  final chip = find
      .ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate(
          (w) => w is SupportFilterChip || w is DiscussionFilter,
        ),
      )
      .first;
  await tester.ensureVisible(chip);
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

Future<void> _category(WidgetTester tester, String label) async {
  final dropdown = find.byType(AquaDropdownFormField<String>);
  await tester.scrollUntilVisible(
    dropdown.hitTestable(),
    -250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'Farm Guide topics and search retain the matching sourced guide',
    (tester) async {
      _phone(tester);
      await _open(tester, const SafetyEventsScreen(), '/farmer/events-safety');
      expect(find.text('Prepare the pond before stocking'), findsOneWidget);
      expect(find.text('Read the feeding trays'), findsOneWidget);
      await _filter(tester, 'Feed');
      expect(find.text('Read the feeding trays'), findsOneWidget);
      expect(find.text('Prepare the pond before stocking'), findsNothing);
      await _filter(tester, 'All');
      await tester.enterText(find.byType(TextField), 'daily water');
      await tester.pumpAndSettle();
      expect(find.text('Make daily water checks useful'), findsOneWidget);
      expect(find.text('Prepare the pond before stocking'), findsNothing);
      await tester.scrollUntilVisible(
        find.text(supportChecklist.title),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(supportChecklist.title), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Ask Expert combines search, category and answer-state filters', (
    tester,
  ) async {
    _phone(tester);
    await seedSupportDiscussions();
    await _open(tester, const CommunityFeedScreen(), '/farmer/ask-expert');
    expect(find.textContaining(supportWaterQuestion), findsOneWidget);
    await _filter(tester, 'Answered');
    expect(find.textContaining(supportWaterQuestion), findsOneWidget);
    expect(find.textContaining(supportFeedQuestion), findsNothing);
    await _filter(tester, 'Unanswered');
    expect(find.textContaining(supportWaterQuestion), findsNothing);
    expect(find.textContaining(supportFeedQuestion), findsOneWidget);
    await _filter(tester, 'All');
    await _category(tester, 'Water quality');
    expect(find.textContaining(supportWaterQuestion), findsOneWidget);
    expect(find.textContaining(supportFeedQuestion), findsNothing);
    await tester.enterText(find.byType(TextField), 'does not match');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.textContaining(supportWaterQuestion), findsNothing);
    expect(find.text('No discussions match these filters.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'morning water');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.textContaining(supportWaterQuestion), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('My posts shows only the signed-in farmer’s questions', (
    tester,
  ) async {
    await seedSupportDiscussions();
    await _open(tester, const CommunityFeedScreen(), '/farmer/ask-expert');
    await _filter(tester, 'My posts');
    expect(find.textContaining(supportOwnQuestion), findsOneWidget);
    expect(find.textContaining(supportWaterQuestion), findsNothing);
    expect(find.textContaining(supportFeedQuestion), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('card heart toggles its like without opening the question', (
    tester,
  ) async {
    _phone(tester);
    await seedSupportDiscussions();
    final repo = CommunityRepository(demo: true);
    await _open(tester, const CommunityFeedScreen(), '/farmer/ask-expert');
    final initial = (await repo.question('water-question'))!;
    expect(initial.likeCount, 3);
    expect(initial.liked, isFalse);
    final unlikedIcon = find.byIcon(Icons.favorite_border).first;
    await tester.scrollUntilVisible(
      unlikedIcon.hitTestable(),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(unlikedIcon);
    await tester.pumpAndSettle();
    final liked = (await repo.question('water-question'))!;
    expect(liked.likeCount, 4);
    expect(liked.liked, isTrue);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(Icons.favorite));
    await tester.pumpAndSettle();
    final restored = (await repo.question('water-question'))!;
    expect(restored.likeCount, 3);
    expect(restored.liked, isFalse);
    expect(find.byType(CommunityFeedScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('blocked account can read discussions but cannot start a post', (
    tester,
  ) async {
    _phone(tester);
    await seedSupportDiscussions(blocked: true);
    await _open(tester, const CommunityFeedScreen(), '/farmer/ask-expert');
    expect(find.textContaining('Posting paused by your team.'), findsOneWidget);
    expect(find.textContaining(supportWaterQuestion), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Ask a question'),
    );
    expect(button.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('technician discussion feed has no farmer bottom navigation', (
    tester,
  ) async {
    _phone(tester);
    await seedSupportDiscussions(technician: true, longContent: true);
    await _open(
      tester,
      const CommunityFeedScreen(technician: true),
      '/technician/questions',
      textScale: 1.5,
    );
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text(supportLongAuthor), findsOneWidget);
    expect(find.textContaining(supportLongQuestion), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('question submit remains reachable while the keyboard is open', (
    tester,
  ) async {
    _phone(tester);
    await seedSupportDiscussions();
    await _open(
      tester,
      const CommunityComposeScreen(),
      '/farmer/ask-expert/new',
      textScale: 1.5,
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.showKeyboard(find.byType(TextFormField));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Post question'));
    await tester.pumpAndSettle();
    final submitRect = tester.getRect(find.text('Post question'));
    expect(submitRect.bottom, lessThanOrEqualTo(500));
    expect(tester.takeException(), isNull);
  });

  for (final page in ['guide', 'discussions', 'compose']) {
    testWidgets('$page fits 360px with enlarged text and remains scrollable', (
      tester,
    ) async {
      _phone(tester);
      await seedSupportDiscussions(longContent: true);
      final screen = switch (page) {
        'guide' => const SafetyEventsScreen(),
        'discussions' => const CommunityFeedScreen(),
        _ => const CommunityComposeScreen(),
      };
      final path = switch (page) {
        'guide' => '/farmer/events-safety',
        'discussions' => '/farmer/ask-expert',
        _ => '/farmer/ask-expert/new',
      };
      await _open(tester, screen, path, textScale: 1.5);
      expect(tester.takeException(), isNull);
      if (page == 'discussions') {
        expect(find.text(supportLongAuthor), findsOneWidget);
        expect(find.textContaining(supportLongQuestion), findsOneWidget);
      }
      final scrollable = find.byType(ListView).first;
      for (var i = 0; i < 4; i++) {
        await tester.drag(scrollable, const Offset(0, -400));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      if (page == 'compose') {
        expect(find.text('Post question'), findsOneWidget);
        final submitRect = tester.getRect(find.text('Post question'));
        expect(submitRect.bottom, lessThanOrEqualTo(800));
      }
    });
  }
}
