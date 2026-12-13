import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/community_repository.dart';
import 'package:aqualedger_mobile/features/support/community_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'community_test.dart' show account;

const questionBody = 'Which morning water observations should I record?';
Future<String> ask(CommunityRepository repo, {String key = 'question'}) =>
    repo.createQuestion(
      title: 'Morning water observations',
      body: questionBody,
      topic: 'Water quality',
      requestKey: key,
    );

class RpcRepository extends CommunityRepository {
  RpcRepository(this.client) : super(demo: false);
  final SupabaseClient client;
  @override
  SupabaseClient get db => client;
  @override
  Future<CommunityAccess> access() async =>
      const CommunityAccess(id: 'alice', name: 'Alice', role: 'FARMER');
}

Future<void> pumpThread(
  WidgetTester tester,
  CommunityRepository repo,
  String id, {
  double width = 390,
  double scale = 1,
  GlobalKey? capture,
}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [communityRepositoryProvider.overrideWithValue(repo)],
      child: RepaintBoundary(
        key: capture,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: CommunityThreadScreen(id: id),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> openActions(WidgetTester tester, String id) async {
  final target = find.byKey(ValueKey('post-actions-$id'));
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      150,
      scrollable: find.byType(Scrollable).first,
    );
  } else {
    await tester.ensureVisible(target);
  }
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  if (Platform.environment['BLUETRACE_CAPTURE_COMMUNITY_OWNER'] != '1') return;
  await tester.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject() as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory(
      '../../preview/community-owner-actions-implemented',
    )..createSync(recursive: true);
    await File(
      '${directory.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (Platform.environment['BLUETRACE_CAPTURE_COMMUNITY_OWNER'] != '1') {
      return;
    }
    final font = FontLoader('Noto Sans');
    for (final weight in ['Regular', 'Bold']) {
      font.addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
            ).readAsBytes(),
          ),
        ),
      );
    }
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ).readAsBytes(),
          ),
        ),
      );
    await icons.load();
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await account('alice', 'Alice');
  });

  test(
    'own unanswered questions edit, retry and delete; stale or forged authors cannot overwrite',
    () async {
      final repo = CommunityRepository(demo: true);
      final id = await ask(repo);
      final initial = (await repo.question(id))!;
      await expectLater(repo.report(id, reason: 'Spam'), throwsFormatException);
      await account('bob', 'Bob');
      final forged = CommunityQuestion({...initial.data, 'author_id': 'bob'});
      await expectLater(
        repo.editQuestion(
          forged,
          title: 'Forged question',
          body: questionBody,
          topic: 'General',
        ),
        throwsFormatException,
      );
      await expectLater(repo.deleteQuestion(forged), throwsFormatException);
      await account('alice', 'Alice');
      for (var retry = 0; retry < 2; retry++) {
        await repo.editQuestion(
          initial,
          title: 'Corrected observations',
          body: 'Corrected morning water observations for my pond.',
          topic: 'General',
        );
      }
      final current = (await repo.question(id))!;
      expect(current.revision, 2);
      expect(current.body, 'Corrected morning water observations for my pond.');
      await expectLater(
        repo.editQuestion(
          initial,
          title: 'Stale question',
          body: 'This stale draft cannot overwrite the question.',
          topic: 'General',
        ),
        throwsFormatException,
      );
      await expectLater(repo.deleteQuestion(initial), throwsFormatException);
      await repo.deleteQuestion(current);
      await repo.deleteQuestion(current);
      expect(await repo.question(id), isNull);
      final stored =
          jsonDecode(
                (await SharedPreferences.getInstance()).getString(
                  CommunityRepository.questionsKey,
                )!,
              )
              as List;
      expect(stored.single['removed_by'], 'alice');
    },
  );

  test(
    'only a direct reply locks each answer, permanently, at any depth',
    () async {
      final repo = CommunityRepository(demo: true);
      final q = await ask(repo);
      final initialQuestion = (await repo.question(q))!;
      await account('bob', 'Bob');
      await repo.answer(
        q,
        'Measure before the first feed.',
        requestKey: 'root',
      );
      var root = (await repo.answers(q)).single;
      expect(root.authorId, 'bob');
      await repo.editAnswer(root, 'Record the time before the first feed.');
      await repo.editAnswer(root, 'Record the time before the first feed.');
      root = (await repo.answers(q)).single;
      await account('carol', 'Carol');
      await repo.answer(
        q,
        'Keep a note of the weather.',
        requestKey: 'independent',
      );
      final independent = (await repo.answers(q)).last;
      await account('bob', 'Bob');
      await repo.editAnswer(root, 'A different branch does not lock me.');
      root = (await repo.answers(q)).first;
      await expectLater(
        repo.report(q, answerId: root.id, reason: 'Spam'),
        throwsFormatException,
      );
      await account('alice', 'Alice');
      await expectLater(
        repo.editQuestion(
          initialQuestion,
          title: 'Too late to change',
          body: questionBody,
          topic: 'General',
        ),
        throwsFormatException,
      );
      await expectLater(
        repo.deleteQuestion(initialQuestion),
        throwsFormatException,
      );
      await repo.answer(
        q,
        'What time do you recommend?',
        requestKey: 'child',
        parentId: root.id,
      );
      var child = (await repo.answers(q)).last;
      await repo.editAnswer(child, 'Should I check before sunrise?');
      child = (await repo.answers(q)).last;
      await account('bob', 'Bob');
      await expectLater(
        repo.editAnswer(root, 'Cannot edit after a direct reply.'),
        throwsFormatException,
      );
      await expectLater(repo.deleteAnswer(root), throwsFormatException);
      await repo.answer(
        q,
        'Yes, record the time too.',
        requestKey: 'grandchild',
        parentId: child.id,
      );
      final grandchild = (await repo.answers(q)).last;
      expect(grandchild.parentId, child.id);
      await repo.deleteAnswer(grandchild);
      await account('alice', 'Alice');
      await expectLater(
        repo.editAnswer(child, 'Still locked after its child is removed.'),
        throwsFormatException,
      );
      await expectLater(repo.deleteAnswer(child), throwsFormatException);
      await account('carol', 'Carol');
      await repo.editAnswer(
        independent,
        'I can still edit this independent branch.',
      );
      expect(
        (await repo.answers(q)).singleWhere((a) => a.id == independent.id).body,
        'I can still edit this independent branch.',
      );
    },
  );

  for (final replyFirst in [true, false]) {
    test(
      'simultaneous local reply/delete remains consistent, replyFirst=$replyFirst',
      () async {
        final repo = CommunityRepository(demo: true);
        final id = await ask(repo);
        final q = (await repo.question(id))!;
        Future<bool> reply() => repo
            .answer(id, 'A simultaneous answer.', requestKey: 'race')
            .then((_) => true, onError: (_) => false);
        Future<bool> remove() =>
            repo.deleteQuestion(q).then((_) => true, onError: (_) => false);
        final outcomes = await Future.wait(
          replyFirst ? [reply(), remove()] : [remove(), reply()],
        );
        expect(outcomes, [true, false]);
        expect(await repo.question(id), replyFirst ? isNotNull : isNull);
        expect(await repo.answers(id), replyFirst ? hasLength(1) : isEmpty);
      },
    );
  }

  test(
    'live author RPCs carry the saved revision and target identity',
    () async {
      final requests = <String, Map<String, dynamic>>{};
      final client = SupabaseClient(
        'https://example.supabase.co',
        'public-test-key',
        httpClient: MockClient((request) async {
          requests[request.url.path.split('/').last] =
              jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            'null',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = RpcRepository(client);
      const q = CommunityQuestion({'id': 'question-id', 'revision': 4});
      await repo.editQuestion(
        q,
        title: 'A useful question',
        body: questionBody,
        topic: 'General',
      );
      expect(requests['community_edit_post'], {
        'p_question_id': 'question-id',
        'p_answer_id': null,
        'p_expected_revision': 4,
        'p_body': questionBody,
        'p_title': 'A useful question',
        'p_topic': 'General',
      });
      await repo.deleteAnswer(
        const CommunityAnswer({
          'id': 'reply-id',
          'question_id': 'question-id',
          'revision': 2,
        }),
      );
      expect(requests['community_delete_own_post'], {
        'p_question_id': 'question-id',
        'p_answer_id': 'reply-id',
        'p_expected_revision': 2,
      });
    },
  );

  testWidgets(
    'owner edits an unanswered question and can cancel or confirm deletion',
    (tester) async {
      final repo = CommunityRepository(demo: true);
      final id = await ask(repo);
      final boundary = GlobalKey();
      await pumpThread(
        tester,
        repo,
        id,
        capture: boundary,
        width: 320,
        scale: 1.4,
      );
      await openActions(tester, id);
      expect(find.text('Edit question'), findsOneWidget);
      expect(find.text('Delete question'), findsOneWidget);
      expect(find.text('Report question'), findsNothing);
      await capture(tester, boundary, 'owner-question-options');
      await tester.tap(find.text('Edit question'));
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('edit-community-body'));
      expect(
        tester.widget<TextField>(field).controller!.text,
        'Morning water observations\n\n$questionBody',
      );
      await tester.enterText(
        field,
        'Corrected morning water question for my pond.',
      );
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await capture(tester, boundary, 'edit-question');
      await tester.tap(find.byKey(const ValueKey('save-community-edit')));
      await tester.pumpAndSettle();
      expect(
        (await repo.question(id))!.body,
        'Corrected morning water question for my pond.',
      );
      await openActions(tester, id);
      await tester.tap(find.text('Delete question'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await repo.question(id), isNotNull);
      await openActions(tester, id);
      await tester.tap(find.text('Delete question'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      expect(await repo.question(id), isNull);
      expect(
        find.text('This question is no longer available.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('owner deletes a leaf reply without deleting its question', (
    tester,
  ) async {
    final repo = CommunityRepository(demo: true);
    final id = await ask(repo);
    await account('bob', 'Bob');
    await repo.answer(
      id,
      'My answer needs to be removed.',
      requestKey: 'remove-leaf',
    );
    final answer = (await repo.answers(id)).single;
    await pumpThread(tester, repo, id);
    await openActions(tester, answer.id);
    expect(find.text('Report answer'), findsNothing);
    await tester.tap(find.text('Delete reply'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(await repo.question(id), isNotNull);
    expect(await repo.answers(id), isEmpty);
    expect((await repo.question(id))!.hasReplies, isTrue);
    expect(find.text('Reply deleted.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a reply arriving during delete confirmation prevents deletion', (
    tester,
  ) async {
    final repo = CommunityRepository(demo: true);
    final id = await ask(repo);
    await pumpThread(tester, repo, id);
    await openActions(tester, id);
    await tester.tap(find.text('Delete question'));
    await tester.pumpAndSettle();
    await repo.answer(
      id,
      'An answer arrived during confirmation.',
      requestKey: 'incoming',
    );
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(await repo.question(id), isNotNull);
    expect(
      find.textContaining('can no longer be edited or deleted'),
      findsOneWidget,
    );
    expect(find.byKey(ValueKey('post-actions-$id')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('edit Save stays above the open keyboard', (tester) async {
    final repo = CommunityRepository(demo: true);
    final id = await ask(repo);
    await pumpThread(tester, repo, id, width: 320, scale: 1.4);
    await openActions(tester, id);
    await tester.tap(find.text('Edit question'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final save = find.byKey(const ValueKey('save-community-edit'));
    expect(tester.getBottomRight(save).dy, lessThanOrEqualTo(600));
    expect(save.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a reply arriving during editing blocks saving and preserves the draft',
    (tester) async {
      final repo = CommunityRepository(demo: true);
      final id = await ask(repo);
      await pumpThread(tester, repo, id);
      await openActions(tester, id);
      await tester.tap(find.text('Edit question'));
      await tester.pumpAndSettle();
      const draft = 'My draft should stay available after this error.';
      await tester.enterText(
        find.byKey(const ValueKey('edit-community-body')),
        draft,
      );
      await repo.answer(
        id,
        'A reply arrived before the save.',
        requestKey: 'incoming',
      );
      await tester.tap(find.byKey(const ValueKey('save-community-edit')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('can no longer be edited or deleted'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('edit-community-body')),
            )
            .controller!
            .text,
        draft,
      );
      expect((await repo.question(id))!.body, questionBody);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('post-actions-$id')), findsNothing);
    },
  );

  testWidgets(
    'replying to a nested reply targets it directly and locks its owner actions',
    (tester) async {
      final repo = CommunityRepository(demo: true);
      final id = await ask(repo);
      await account('bob', 'Bob');
      await repo.answer(id, 'Check before feeding.', requestKey: 'root');
      final root = (await repo.answers(id)).single;
      await account('alice', 'Alice');
      await repo.answer(
        id,
        'Before sunrise as well?',
        requestKey: 'child',
        parentId: root.id,
      );
      final child = (await repo.answers(id)).last;
      await pumpThread(tester, repo, id);
      expect(find.byKey(ValueKey('post-actions-$id')), findsNothing);
      await openActions(tester, child.id);
      expect(find.text('Edit reply'), findsOneWidget);
      expect(find.text('Delete reply'), findsOneWidget);
      await tester.tap(find.text('Edit reply'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('edit-community-body')),
        'Should I check before sunrise?',
      );
      await tester.tap(find.byKey(const ValueKey('save-community-edit')));
      await tester.pumpAndSettle();
      expect(
        (await repo.answers(id)).last.body,
        'Should I check before sunrise?',
      );
      await account('bob', 'Bob');
      await pumpThread(tester, repo, id);
      final reply = find.byKey(ValueKey('reply-to-${child.id}'));
      await tester.scrollUntilVisible(
        reply,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(reply);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        'Yes, before sunrise is fine.',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Post reply'));
      await tester.pumpAndSettle();
      expect((await repo.answers(id)).last.parentId, child.id);
      await account('alice', 'Alice');
      await pumpThread(tester, repo, id);
      expect(find.byKey(ValueKey('post-actions-${child.id}')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'feed cards have no action menu and discussion deletion refreshes the feed',
    (tester) async {
      final repo = CommunityRepository(demo: true);
      final id = await ask(repo);
      final router = GoRouter(
        initialLocation: '/technician/questions',
        routes: [
          GoRoute(
            path: '/technician/questions',
            builder: (_, _) => const CommunityFeedScreen(technician: true),
          ),
          GoRoute(
            path: '/technician/questions/:id',
            builder: (_, state) => CommunityThreadScreen(
              id: state.pathParameters['id']!,
              technician: true,
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [communityRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp.router(
            theme: AquaTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Report content'), findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      await tester.tap(find.textContaining('Morning water observations'));
      await tester.pumpAndSettle();
      await openActions(tester, id);
      await tester.tap(find.text('Delete question'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      expect(find.byType(CommunityFeedScreen), findsOneWidget);
      expect(find.textContaining('Morning water observations'), findsNothing);
      expect(await repo.questions(), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
