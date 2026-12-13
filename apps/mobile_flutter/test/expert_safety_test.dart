import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'dart:async';

import 'package:aqualedger_mobile/app/app.dart';
import 'package:aqualedger_mobile/app/router.dart';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/community_repository.dart';
import 'package:aqualedger_mobile/core/data/expert_repository.dart';
import 'package:aqualedger_mobile/features/support/expert_screens.dart';
import 'package:aqualedger_mobile/features/support/community_screens.dart';
import 'package:aqualedger_mobile/features/support/question_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

const farmer = '+919912744675';
const technician = '+919912345678';

Future<void> account(String phone, String role) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(ExpertRepository.accountKey, phone);
  await prefs.setString('aqualedger.demo.role.${phone.substring(1)}.v1', role);
}

Future<void> open(WidgetTester tester, String path) async {
  appRouter.go(path);
  await tester.pumpWidget(const ProviderScope(child: AquaLedgerApp()));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('one question box produces a valid short list heading', () {
    expect(
      questionTitleFromText('  Why is my pond water changing colour?  '),
      'Why is my pond water changing colour?',
    );
    final longQuestion = 'How should I respond when ' * 20;
    expect(questionTitleFromText(longQuestion).length, lessThanOrEqualTo(160));
    expect(questionTitleFromText(longQuestion), isNot(endsWith(' ')));
  });

  testWidgets(
    'farmer submits one question and sees it as one discussion post',
    (tester) async {
      await account(farmer, 'FARMER');
      await open(tester, '/farmer/ask-expert/new');
      await tester.scrollUntilVisible(
        find.text('Post question'),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Post question'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Category'),
        -350,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Write at least 10 characters.'), findsOneWidget);
      expect(find.byType(TextFormField), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Category')).dy,
        lessThan(tester.getTopLeft(find.text('Question')).dy),
      );
      await tester.tap(find.byType(AquaDropdownFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pond preparation').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField),
        'How should I prepare my pond?',
      );
      await tester.scrollUntilVisible(
        find.text('Post question'),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Post question'));
      await tester.pumpAndSettle();
      expect(appRouter.state.uri.path, startsWith('/farmer/ask-expert/'));
      await tester.scrollUntilVisible(
        find.text('How should I prepare my pond?').first,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('How should I prepare my pond?'), findsOneWidget);
      expect(find.text('0 replies'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('discussion-question-text')),
        findsOneWidget,
      );
      final posted = (await CommunityRepository(demo: true).questions()).single;
      expect(posted.topic, 'Pond preparation');
      expect(posted.body, 'How should I prepare my pond?');
      expect(find.text('Market'), findsNothing);
      expect(find.text('Activity'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'technician is confined to community Q&A and can publish a reply',
    (tester) async {
      final repo = CommunityRepository(demo: true);
      await account(farmer, 'FARMER');
      final id = await repo.createQuestion(
        title: 'Preparation question',
        body: 'What information should I collect for pond preparation?',
        topic: 'General',
        requestKey: 'technician-workflow',
      );
      await account(technician, 'TECHNICIAN');
      for (final destination in [
        '/farmer/home',
        '/farmer/events-safety',
        '/role',
        '/farmer/pond/private',
      ]) {
        await open(tester, destination);
        expect(appRouter.state.uri.path, '/technician/questions');
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.text('Earlier private questions'), findsNothing);
      }
      await open(tester, '/technician/questions/$id');
      await tester.enterText(
        find.byType(TextField),
        'Keep the observation time alongside each entry.',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Post reply'));
      await tester.pumpAndSettle();
      expect((await repo.answers(id)).single.authorRole, 'TECHNICIAN');
      expect(tester.takeException(), isNull);
      await open(tester, '/technician/questions');
      await tester.tap(find.byTooltip('Log out'));
      await tester.pumpAndSettle();
      expect(appRouter.state.uri.path, '/login');
    },
  );

  testWidgets('farmer cannot open the technician workspace directly', (
    tester,
  ) async {
    await account(farmer, 'FARMER');
    await open(tester, '/technician/questions');
    expect(appRouter.state.uri.path, '/role');
    expect(find.text('Expert inbox'), findsNothing);
  });

  testWidgets('Farm Guide opens sourced notes from the simple article list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await account(farmer, 'FARMER');
    await open(tester, '/farmer/events-safety');
    expect(find.text('Shrimp Farming Guide'), findsNothing);
    expect(
      find.text('Practical guides for every stage of your crop.'),
      findsOneWidget,
    );
    final title = tester.widget<Text>(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Farm Guide'),
      ),
    );
    expect(title.style!.fontSize, 20);
    expect(title.style!.fontWeight, FontWeight.w600);
    expect(find.text('4 articles'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('guide-search'))).height,
      48,
    );
    expect(
      tester
          .getSize(find.byKey(const ValueKey('guide-article-pond-preparation')))
          .height,
      lessThan(104),
    );
    expect(find.text('Prepare the pond before stocking'), findsOneWidget);
    await tester.tap(find.text('Prepare the pond before stocking'));
    await tester.pumpAndSettle();
    expect(appRouter.state.uri.path, '/farmer/guide/article/pond-preparation');
    expect(find.text('Start with the previous crop'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('FAO · Shrimp culture: Pond preparation'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('FAO · Shrimp culture: Pond preparation'), findsOneWidget);
    expect(
      find.text('FAO · Better shrimp management practices'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Farm Guide search filters the starter articles', (tester) async {
    await account(farmer, 'FARMER');
    await open(tester, '/farmer/events-safety');
    await tester.enterText(find.byType(TextField), 'feed');
    await tester.pumpAndSettle();
    expect(find.text('Read the feeding trays'), findsOneWidget);
    expect(find.text('Prepare the pond before stocking'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Farm Guide combines article topics and search', (tester) async {
    await account(farmer, 'FARMER');
    await open(tester, '/farmer/events-safety');
    await tester.tap(find.text('Water'));
    await tester.pumpAndSettle();
    expect(find.text('Make daily water checks useful'), findsOneWidget);
    expect(find.text('1 article'), findsOneWidget);
    expect(find.text('Read the feeding trays'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('guide-search')), 'trays');
    await tester.pumpAndSettle();
    expect(find.text('0 articles'), findsOneWidget);
    expect(find.text('No matching articles.'), findsOneWidget);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.text('Read the feeding trays'), findsOneWidget);
    expect(find.text('1 article'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('published checklists stay accessible across topics and search', (
    tester,
  ) async {
    await pumpGuide(
      tester,
      load: () async => const [
        SafetyEvent({
          'id': 'published-checklist',
          'title': 'Before stocking',
          'summary': 'Prepare the farm for a new crop',
          'dos': ['Clean and inspect the intake screens'],
          'donts': ['Do not skip the water tests'],
        }),
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Water'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('guide-checklist-published-checklist')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('guide-search')),
      'intake',
    );
    await tester.pumpAndSettle();
    expect(find.text('No matching articles.'), findsOneWidget);
    expect(find.text('Before stocking'), findsOneWidget);
    await tester.tap(find.text('Before stocking'));
    await tester.pumpAndSettle();
    expect(find.byType(SafetyEventScreen), findsOneWidget);
    expect(find.text('Clean and inspect the intake screens'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Farm Guide shows real checklist loading, retry and empty states',
    (tester) async {
      final pending = Completer<List<SafetyEvent>>();
      var attempts = 0;
      await pumpGuide(
        tester,
        load: () {
          attempts += 1;
          return attempts == 1 ? pending.future : Future.value([]);
        },
      );
      expect(find.text('Prepare the pond before stocking'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byType(LinearProgressIndicator),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      pending.completeError(Exception('offline'));
      await tester.pumpAndSettle();
      expect(
        find.text('Checklists are unavailable right now.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Retry'));
      await tester.pump();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(
        find.text('Published farm checklists will appear here.'),
        findsOneWidget,
      );
      expect(find.text('Before stocking'), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('guide-search')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.byKey(const ValueKey('guide-search')),
        'missing',
      );
      await tester.pumpAndSettle();
      expect(find.text('No matching checklists.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Farm Guide refresh reloads published checklists', (
    tester,
  ) async {
    var loads = 0;
    await pumpGuide(
      tester,
      load: () async {
        loads += 1;
        return loads == 1
            ? []
            : const [
                SafetyEvent({
                  'id': 'newly-published',
                  'title': 'New daily checklist',
                  'summary': 'Recently published by your farm team',
                  'dos': ['Record the pond observations'],
                  'donts': [],
                }),
              ];
      },
    );
    await tester.pumpAndSettle();
    expect(loads, 1);
    expect(find.text('New daily checklist'), findsNothing);
    await tester.fling(find.byType(ListView).first, const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(loads, 2);
    await tester.scrollUntilVisible(
      find.text('New daily checklist'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('New daily checklist'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Farm Guide remains usable at 360 pixels and enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpGuide(
      tester,
      textScale: 1.5,
      load: () async => const [
        SafetyEvent({
          'id': 'long-checklist',
          'title': 'Inspect every part of the pond before starting a new crop',
          'summary':
              'A published checklist with a longer farm-team description.',
          'dos': ['Record the completed checks'],
          'donts': [],
        }),
      ],
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('guide-topics')),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Health'));
    await tester.pumpAndSettle();
    expect(find.text('When shrimp look unwell'), findsOneWidget);
    expect(find.text('1 article'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('guide-checklist-long-checklist')),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('event renders separate Do and Don’t lists on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          safetyEventsProvider.overrideWith(
            (ref) async => const [
              SafetyEvent({
                'id': 'test',
                'title': 'Pond Preparation',
                'summary': 'Owner supplied checklist.',
                'dos': [
                  'First approved instruction',
                  'Second approved instruction',
                ],
                'donts': ['First approved precaution'],
              }),
            ],
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const SafetyEventScreen(id: 'test'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Do’s'), findsOneWidget);
    expect(find.text('Don’ts'), findsOneWidget);
    expect(find.text('Second approved instruction'), findsOneWidget);
    expect(find.text('First approved precaution'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed discussion loads offer a retry', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityRepositoryProvider.overrideWith(
            (ref) => _OfflineCommunityRepository(),
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const CommunityFeedScreen(technician: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Earlier private questions'), findsNothing);
  });
}

Future<void> pumpGuide(
  WidgetTester tester, {
  required Future<List<SafetyEvent>> Function() load,
  double textScale = 1,
}) async {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const SafetyEventsScreen()),
      GoRoute(
        path: '/farmer/events-safety/:id',
        builder: (_, state) =>
            SafetyEventScreen(id: state.pathParameters['id']!),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [safetyEventsProvider.overrideWith((ref) => load())],
      child: MaterialApp.router(
        theme: AquaTheme.light,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pump();
}

class _OfflineCommunityRepository extends CommunityRepository {
  _OfflineCommunityRepository() : super(demo: true);
  @override
  Future<List<CommunityQuestion>> questions({
    String search = '',
    String topic = '',
    String filter = 'All',
    int offset = 0,
    int limit = 30,
    String? id,
  }) async {
    throw Exception('offline');
  }
}
