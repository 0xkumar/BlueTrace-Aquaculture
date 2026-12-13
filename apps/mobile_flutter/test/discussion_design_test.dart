import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/features/support/community_screens.dart';
import 'package:aqualedger_mobile/features/support/discussion_page_design.dart';
import 'package:aqualedger_mobile/features/support/question_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support_redesign_test_support.dart';
import 'package:aqualedger_mobile/core/data/community_repository.dart';

const question =
    'I’m starting a daily pond log. Which water observations should I '
    'record each morning so I can compare one day with the next?';

Future<void> seedConversation() async {
  await seedSupportDiscussions();
  final prefs = await SharedPreferences.getInstance();
  final rows =
      jsonDecode(prefs.getString(CommunityRepository.questionsKey)!) as List;
  rows.first['body'] = question;
  rows.first['title'] = questionTitleFromText(question);
  await prefs.setString(CommunityRepository.questionsKey, jsonEncode(rows));
  final now = DateTime.now().toUtc();
  final replies = [
    (
      'reply-one',
      'Anil Kumar',
      'TECHNICIAN',
      null,
      'I keep the readings and a short note on the water’s appearance together, with the time recorded.',
      60,
    ),
    (
      'reply-two',
      'Hari Prasad',
      'FARMER',
      'reply-one',
      'Do you keep morning and evening readings separately?',
      48,
    ),
    (
      'reply-three',
      'Anil Kumar',
      'TECHNICIAN',
      'reply-two',
      'Yes, I label each entry with its time. It makes the daily log much easier to look back through.',
      35,
    ),
    (
      'reply-four',
      'Lakshmi Rao',
      'FARMER',
      null,
      'I also keep a photo alongside my notes, so I can compare the appearance over a few days.',
      20,
    ),
  ];
  await prefs.setString(
    CommunityRepository.answersKey,
    jsonEncode([
      for (final r in replies)
        {
          'id': r.$1,
          'question_id': 'water-question',
          'author_id': r.$2,
          'author_name': r.$2,
          'author_role': r.$3,
          'parent_answer_id': r.$4,
          'body': r.$5,
          'created_at': now.subtract(Duration(minutes: r.$6)).toIso8601String(),
        },
    ]),
  );
}

Future<void> loadFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final family in ['Noto Sans', 'Discussion Sans']) {
      final loader = FontLoader(family);
      for (final weight in ['Regular', 'Medium', 'Bold']) {
        loader.addFont(
          Future.value(
            ByteData.sublistView(
              await File('assets/fonts/NotoSans-$weight.ttf').readAsBytes(),
            ),
          ),
        );
      }
      await loader.load();
    }
    final loader = FontLoader('MaterialIcons');
    loader.addFont(
      Future.value(
        ByteData.sublistView(
          await File(
            '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
          ).readAsBytes(),
        ),
      ),
    );
    await loader.load();
  });
}

Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  if (Platform.environment['BLUETRACE_CAPTURE_DISCUSSION'] != '1') return;
  await tester.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject() as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(
      Platform.environment['BLUETRACE_CAPTURE_DISCUSSION_DIRECTORY'] ??
          '../../preview/discussion-implemented',
    )..createSync(recursive: true);
    await File(
      '${dir.path}/$name.png',
    ).writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('one post preserves paragraphs without repeating a derived heading', () {
    final long =
        'A complete question about pond records.\n\n${'Morning observations. ' * 20}';
    expect(
      questionText(title: questionTitleFromText(long), body: long),
      long.trim(),
    );
    expect(
      questionText(
        title: 'Morning water observations',
        body: 'Which readings do you record?',
      ),
      'Morning water observations\n\nWhich readings do you record?',
    );
    expect(
      questionText(title: 'A saved question', body: ''),
      'A saved question',
    );
  });

  testWidgets(
    'nested reply context can be cancelled without losing the draft',
    (tester) async {
      await seedConversation();
      await tester.pumpWidget(
        supportTestApp(
          screen: const CommunityThreadScreen(id: 'water-question'),
          path: '/farmer/ask-expert/water-question',
        ),
      );
      await tester.pumpAndSettle();
      final reply = find.byKey(const ValueKey('reply-to-reply-two'));
      await tester.scrollUntilVisible(
        reply.hitTestable(),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(reply);
      await tester.pumpAndSettle();
      expect(find.text('Replying to Hari Prasad'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField),
        'Thanks for sharing your notes.',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Cancel reply'));
      await tester.pumpAndSettle();
      expect(find.text('Replying to Hari Prasad'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Thanks for sharing your notes.',
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final scene in ['discussions', 'question', 'discussion', 'replies']) {
    for (final size in [(390.0, 1.0), (320.0, 1.5), (768.0, 1.0)]) {
      testWidgets(
        '$scene remains usable at ${size.$1}px and ${size.$2}x text',
        (tester) async {
          tester.view.physicalSize = Size(size.$1, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await seedConversation();
          if (Platform.environment['BLUETRACE_CAPTURE_DISCUSSION'] == '1') {
            await loadFonts(tester);
          }
          final screen = switch (scene) {
            'discussions' => const CommunityFeedScreen(),
            'question' => const CommunityComposeScreen(),
            _ => const CommunityThreadScreen(id: 'water-question'),
          };
          final path = switch (scene) {
            'discussions' => '/farmer/ask-expert',
            'question' => '/farmer/ask-expert/new',
            _ => '/farmer/ask-expert/water-question',
          };
          final boundary = GlobalKey();
          await tester.pumpWidget(
            supportTestApp(
              screen: screen,
              path: path,
              textScale: size.$2,
              wrap: (child) => RepaintBoundary(key: boundary, child: child),
            ),
          );
          await tester.pumpAndSettle();
          if (scene == 'question') {
            expect(find.byType(TextFormField), findsOneWidget);
            expect(find.text('Details'), findsNothing);
          }
          if (scene == 'discussions') {
            final post = tester.widget<Text>(find.text(question));
            expect(post.style, DiscussionPageDesign.question);
            expect(post.style!.fontSize, 14);
          }
          if (scene == 'discussion' || scene == 'replies') {
            final post = tester.widget<SelectableText>(
              find.byKey(const ValueKey('discussion-question-text')),
            );
            expect(post.data, question);
            expect(post.style!.fontWeight, FontWeight.w600);
            expect(post.style!.fontSize, 14);
            final answer = tester.widget<SelectableText>(
              find.descendant(
                of: find.byKey(
                  const ValueKey('discussion-reply-card-reply-one'),
                ),
                matching: find.byType(SelectableText),
              ),
            );
            expect(answer.style!.fontWeight, FontWeight.w500);
            expect(answer.style!.fontSize, 13);
          }
          if (scene == 'replies') {
            final reply = find.byKey(const ValueKey('reply-to-reply-two'));
            await tester.scrollUntilVisible(
              reply.hitTestable(),
              150,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.tap(reply);
            await tester.pumpAndSettle();
            await tester.enterText(
              find.byType(TextField),
              'Thanks, that helps. I’ll keep the time with each entry.',
            );
            tester.testTextInput.hide();
            await tester.pumpAndSettle();
          }
          expect(find.text('Earlier private questions'), findsNothing);
          expect(tester.takeException(), isNull);
          await capture(tester, boundary, '$scene-${size.$1.toInt()}');
          if (scene == 'discussion') {
            for (var i = 0; i < 4; i++) {
              await tester.drag(
                find.byType(ListView).first,
                const Offset(0, -280),
              );
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
            }
          }
        },
      );
    }
  }
}
