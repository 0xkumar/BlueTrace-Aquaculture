import 'dart:convert';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/community_repository.dart';
import 'package:aqualedger_mobile/core/data/expert_repository.dart';
import 'package:aqualedger_mobile/core/widgets/page_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const supportFarmerId = '+919912744675';
const supportLongAuthor =
    'Sri Venkata Lakshmi Narasimha Rao from Coastal Aquaculture Farm';
const supportWaterQuestion = 'How should I record morning water observations?';
const supportFeedQuestion = 'Feeding tray observations after rain';
const supportOwnQuestion = 'Preparing the pond for the next crop';
const supportLongQuestion =
    'What information should I record about feeding tray observations after '
    'rain when the shrimp in several ponds are at different stages of growth?';

const supportChecklist = SafetyEvent({
  'id': 'daily-water-checklist',
  'title': 'Daily water observation checklist',
  'summary': 'Morning measurements and written pond observations.',
  'dos': ['Record the date and time of each observation.'],
  'donts': ['Do not mix records from different ponds.'],
});

Future<void> seedSupportDiscussions({
  bool longContent = false,
  bool blocked = false,
  bool technician = false,
}) async {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/image_picker'),
    (call) async =>
        call.method == 'retrieve' ? null : throw MissingPluginException(),
  );
  messenger.setMockDecodedMessageHandler<Object?>(
    const BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.image_picker_android.ImagePickerApi.retrieveLostResults',
      StandardMessageCodec(),
    ),
    (message) async => <Object?>[null],
  );
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(ExpertRepository.accountKey, supportFarmerId);
  await prefs.setString('community.name.$supportFarmerId', 'Ravi Kumar');
  await prefs.setString(
    'aqualedger.demo.role.${supportFarmerId.substring(1)}.v1',
    technician ? 'TECHNICIAN' : 'FARMER',
  );
  if (blocked) {
    await prefs.setString(
      CommunityRepository.blocksKey,
      jsonEncode([
        {'user_id': supportFarmerId, 'reason': 'Posting paused by your team.'},
      ]),
    );
  }
  final now = DateTime.now().toUtc();
  Map<String, dynamic> question({
    required String id,
    required String author,
    required String name,
    required String title,
    required String body,
    required String topic,
    required int ageHours,
    List<String> likes = const [],
  }) => {
    'id': id,
    'author_id': author,
    'author_name': name,
    'author_role': 'FARMER',
    'title': title,
    'body': body,
    'topic': topic,
    'created_at': now.subtract(Duration(hours: ageHours)).toIso8601String(),
    'photos': <String>[],
    'likes': likes,
  };
  await prefs.setString(
    CommunityRepository.questionsKey,
    jsonEncode([
      question(
        id: 'water-question',
        author: 'farmer-hari',
        name: longContent ? supportLongAuthor : 'Hari Prasad',
        title: longContent ? supportLongQuestion : supportWaterQuestion,
        body:
            'I take readings in the morning and evening. How do other farmers '
            'keep these records?',
        topic: 'Water quality',
        ageHours: 2,
        likes: ['neighbour-one', 'neighbour-two', 'neighbour-three'],
      ),
      question(
        id: 'feed-question',
        author: 'farmer-lakshmi',
        name: 'Lakshmi Rao',
        title: supportFeedQuestion,
        body:
            'What details should I include when sharing my tray observations '
            'with the expert team?',
        topic: 'Feed & growth',
        ageHours: 4,
      ),
      question(
        id: 'own-question',
        author: supportFarmerId,
        name: 'Ravi Kumar',
        title: supportOwnQuestion,
        body: 'Which crop records should I collect before stocking?',
        topic: 'Pond preparation',
        ageHours: 7,
      ),
    ]),
  );
  await prefs.setString(
    CommunityRepository.answersKey,
    jsonEncode([
      {
        'id': 'water-answer',
        'question_id': 'water-question',
        'author_id': 'technician-one',
        'author_name': 'Expert team',
        'author_role': 'TECHNICIAN',
        'body': 'Keep the date, time and pond name beside each measurement.',
        'created_at': now.subtract(const Duration(hours: 1)).toIso8601String(),
      },
    ]),
  );
}

Widget supportTestApp({
  required Widget screen,
  required String path,
  double textScale = 1,
  Widget Function(Widget child)? wrap,
}) {
  final app = MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AquaTheme.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: PageNavigation(path: path, child: screen),
  );
  return ProviderScope(
    overrides: [
      communityRepositoryProvider.overrideWith(
        (ref) => CommunityRepository(demo: true),
      ),
      safetyEventsProvider.overrideWith((ref) async => [supportChecklist]),
    ],
    child: wrap == null ? app : wrap(app),
  );
}
