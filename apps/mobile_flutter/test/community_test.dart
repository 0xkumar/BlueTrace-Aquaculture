import 'dart:convert';
import 'dart:typed_data';
import 'package:aqualedger_mobile/core/data/community_repository.dart';
import 'package:aqualedger_mobile/core/data/expert_repository.dart';
import 'package:aqualedger_mobile/features/support/community_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> account(String id, String name) async {
  final p = await SharedPreferences.getInstance();
  await p.setString(ExpertRepository.accountKey, id);
  await p.setString('community.name.$id', name);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('members answer, nest replies, like once, filter and report', () async {
    final repo = CommunityRepository(demo: true);
    await account('farmer-one', 'Anil');
    final q = await repo.createQuestion(
      title: 'Morning water observations',
      body: 'Which observations should I record every morning?',
      topic: 'Water quality',
      requestKey: 'question-one',
    );
    await account('farmer-two', 'Maya');
    expect((await repo.questions()).single.authorName, 'Anil');
    await repo.answer(
      q,
      'Include the time of each observation.',
      requestKey: 'answer-one',
    );
    await repo.answer(
      q,
      'Include the time of each observation.',
      requestKey: 'answer-one',
    );
    final answer = (await repo.answers(q)).single;
    expect(answer.authorName, 'Maya');
    await account('farmer-one', 'Anil');
    await repo.answer(
      q,
      'Thank you for explaining.',
      requestKey: 'reply-one',
      parentId: answer.id,
    );
    expect((await repo.answers(q)).last.parentId, answer.id);
    await repo.setLike(q, true);
    await repo.setLike(q, true);
    expect((await repo.question(q))!.likeCount, 1);
    expect((await repo.question(q))!.answerCount, 2);
    expect(await repo.questions(topic: 'General'), isEmpty);
    expect(
      await repo.questions(
        search: 'water',
        topic: 'Water quality',
        filter: 'Answered',
      ),
      hasLength(1),
    );
    expect(await repo.questions(filter: 'Unanswered'), isEmpty);
    await repo.report(q, answerId: answer.id, reason: 'Misleading information');
    await repo.report(q, answerId: answer.id, reason: 'Misleading information');
    final prefs = await SharedPreferences.getInstance();
    expect(
      jsonDecode(prefs.getString(CommunityRepository.reportsKey)!),
      hasLength(1),
    );
    final other = await repo.createQuestion(
      title: 'Another question',
      body: 'Some details for another question',
      topic: 'General',
      requestKey: 'question-two',
    );
    await expectLater(
      repo.answer(
        other,
        'Wrong thread',
        requestKey: 'wrong',
        parentId: answer.id,
      ),
      throwsFormatException,
    );
  });
  test(
    'chat block prevents posting and liking but allows reading and reports',
    () async {
      final repo = CommunityRepository(demo: true);
      await account('farmer-one', 'Anil');
      final q = await repo.createQuestion(
        title: 'A useful question',
        body: 'Some details about the crop',
        topic: 'General',
        requestKey: 'one',
      );
      final p = await SharedPreferences.getInstance();
      await p.setString(
        CommunityRepository.blocksKey,
        jsonEncode([
          {'user_id': 'farmer-one', 'reason': 'Repeated spam'},
        ]),
      );
      expect((await repo.access()).canPost, false);
      expect(await repo.questions(), hasLength(1));
      await expectLater(
        repo.answer(q, 'An answer', requestKey: 'blocked'),
        throwsFormatException,
      );
      await expectLater(
        repo.createQuestion(
          title: 'Blocked question',
          body: 'Some more details',
          topic: 'General',
          requestKey: 'blocked',
        ),
        throwsFormatException,
      );
      await expectLater(repo.setLike(q, true), throwsFormatException);
      await expectLater(repo.report(q, reason: 'Spam'), throwsFormatException);
      await account('farmer-two', 'Maya');
      final other = await repo.createQuestion(
        title: 'Another farmer question',
        body: 'Another farmer needs some advice',
        topic: 'General',
        requestKey: 'other',
      );
      await account('farmer-one', 'Anil');
      await repo.report(other, reason: 'Spam');
    },
  );
  test(
    'photos validate type and size, and persist with their question',
    () async {
      expect(
        () => CommunityPhoto(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
      expect(
        () => CommunityPhoto(Uint8List(5 * 1024 * 1024 + 1)),
        throwsFormatException,
      );
      final photo = CommunityPhoto(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==',
        ),
      );
      final repo = CommunityRepository(demo: true);
      await account('farmer-one', 'Anil');
      final q = await repo.createQuestion(
        title: 'Photo of my pond',
        body: 'Details with a photograph',
        topic: 'General',
        requestKey: 'photo',
        photos: [photo],
      );
      expect(
        (await repo.question(q))!.photos.single,
        startsWith('data:image/png;base64,'),
      );
    },
  );
  testWidgets('compact feed shows authors, counts and no old hero at 360px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await account('farmer-one', 'Anil');
    final repo = CommunityRepository(demo: true);
    final q = await repo.createQuestion(
      title: 'Morning water observations',
      body: 'Which observations should I record every morning?',
      topic: 'Water quality',
      requestKey: 'one',
    );
    await account('farmer-two', 'Maya');
    await repo.answer(
      q,
      'Include the time of each observation.',
      requestKey: 'answer',
    );
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: CommunityFeedScreen(technician: true)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Anil'), findsOneWidget);
    expect(find.text('1 reply'), findsOneWidget);
    expect(find.text('A question today.\nA clearer path ahead.'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('farmer replies under a specific answer and can report it', (
    tester,
  ) async {
    await account('farmer-one', 'Anil');
    final repo = CommunityRepository(demo: true);
    final q = await repo.createQuestion(
      title: 'Morning water observations',
      body: 'Which observations should I record every morning?',
      topic: 'Water quality',
      requestKey: 'one',
    );
    await account('farmer-two', 'Maya');
    await repo.answer(
      q,
      'Include the time of each observation.',
      requestKey: 'answer',
    );
    final parent = (await repo.answers(q)).single;
    await account('farmer-one', 'Anil');
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: CommunityThreadScreen(id: q)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Reply'));
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(find.text('Replying to Maya'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Thank you, that helps.');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Post reply'));
    await tester.pumpAndSettle();
    expect((await repo.answers(q)).last.parentId, parent.id);
    expect((await repo.question(q))!.answerCount, 2);
    final reportMenu = find.byKey(ValueKey('post-actions-${parent.id}'));
    await tester.ensureVisible(reportMenu);
    await tester.tap(reportMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report answer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    final reports =
        jsonDecode(prefs.getString(CommunityRepository.reportsKey)!) as List;
    expect(reports.single['answer_id'], parent.id);
    expect(find.text('Report sent to the administrator.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
