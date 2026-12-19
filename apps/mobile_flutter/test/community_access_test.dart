import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';

import 'package:aqualedger_mobile/app/app.dart';
import 'package:aqualedger_mobile/app/router.dart';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/community_repository.dart';
import 'package:aqualedger_mobile/core/data/community_topics.dart';
import 'package:aqualedger_mobile/features/support/community_screens.dart';
import 'package:aqualedger_mobile/features/support/question_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const farmer = '+919912744675';
const technician = '+919912345678';

Future<void> account(String phone, String role) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(communityAccountKey, phone);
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
        '/farmer/farm-activity',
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
