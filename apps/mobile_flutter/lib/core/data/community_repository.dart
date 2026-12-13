import 'session_provider.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../config/app_config.dart';
import 'expert_repository.dart';

class CommunityQuestion {
  const CommunityQuestion(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'] as String;
  String get title => data['title'] as String;
  String get body => data['body'] as String;
  String get topic => data['topic'] as String;
  String get authorId => data['author_id'] as String;
  String get authorName => data['author_name'] as String? ?? 'Community member';
  String get authorRole => data['author_role'] as String? ?? 'FARMER';
  DateTime get createdAt =>
      DateTime.parse(data['created_at'] as String).toLocal();
  int get revision => (data['revision'] as num?)?.toInt() ?? 1;
  bool get hasReplies => data['first_replied_at'] != null || answerCount > 0;
  int get answerCount => (data['answer_count'] as num?)?.toInt() ?? 0;
  int get likeCount => (data['like_count'] as num?)?.toInt() ?? 0;
  bool get liked => data['liked_by_me'] == true;
  List<String> get photos => List<String>.from(data['photos'] as List? ?? []);
}

class CommunityAnswer {
  const CommunityAnswer(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'] as String;
  String get questionId => data['question_id'] as String;
  String? get parentId => data['parent_answer_id'] as String?;
  String get authorId => data['author_id'] as String? ?? '';
  int get revision => (data['revision'] as num?)?.toInt() ?? 1;
  bool get hasReplies => data['first_replied_at'] != null;
  String get body => data['body'] as String;
  String get authorName => data['author_name'] as String? ?? 'Community member';
  String get authorRole => data['author_role'] as String? ?? 'FARMER';
  DateTime get createdAt =>
      DateTime.parse(data['created_at'] as String).toLocal();
}

class CommunityAccess {
  const CommunityAccess({
    required this.id,
    required this.name,
    required this.role,
    this.blockReason,
  });
  final String id, name, role;
  final String? blockReason;
  bool get canPost => blockReason == null;
}

class CommunityPhoto {
  CommunityPhoto(this.bytes) {
    if (bytes.length > 5 * 1024 * 1024) {
      throw const FormatException('Each photo must be under 5 MB.');
    }
    if (bytes.length >= 3 &&
        bytes[0] == 255 &&
        bytes[1] == 216 &&
        bytes[2] == 255) {
      extension = 'jpg';
      mime = 'image/jpeg';
    } else if (bytes.length >= 8 &&
        bytes[0] == 137 &&
        bytes[1] == 80 &&
        bytes[2] == 78 &&
        bytes[3] == 71 &&
        bytes[4] == 13 &&
        bytes[5] == 10 &&
        bytes[6] == 26 &&
        bytes[7] == 10) {
      extension = 'png';
      mime = 'image/png';
    } else if (bytes.length >= 12 &&
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
        ascii.decode(bytes.sublist(8, 12), allowInvalid: true) == 'WEBP') {
      extension = 'webp';
      mime = 'image/webp';
    } else {
      throw const FormatException('Choose a JPEG, PNG or WebP photograph.');
    }
  }
  final Uint8List bytes;
  late final String extension, mime;
}

final communityRepositoryProvider = Provider((ref) {
  ref.watch(authUserIdProvider);
  return CommunityRepository();
});
final communityAccessProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(communityRepositoryProvider).access(),
  retry: (_, _) => null,
);

class CommunityRepository {
  CommunityRepository({bool? demo}) : demo = demo ?? AppConfig.demoMode;
  final bool demo;
  static const questionsKey = 'aqualedger.demo.community.questions.v1';
  static const answersKey = 'aqualedger.demo.community.answers.v1';
  static const reportsKey = 'aqualedger.demo.community.reports.v1';
  static const blocksKey = 'aqualedger.demo.community.blocks.v1';
  static Future<void>? _pendingWrite;

  Future<T> _write<T>(Future<T> Function() action) async {
    if (!demo) return action();
    while (_pendingWrite != null) {
      await _pendingWrite;
    }
    final gate = Completer<void>();
    _pendingWrite = gate.future;
    try {
      final prefs = await SharedPreferences.getInstance();
      final snapshot = {
        for (final key in [questionsKey, answersKey, reportsKey])
          key: prefs.getString(key),
      };
      try {
        return await action();
      } catch (_) {
        for (final entry in snapshot.entries) {
          if (entry.value == null) {
            await prefs.remove(entry.key);
          } else {
            await prefs.setString(entry.key, entry.value!);
          }
        }
        rethrow;
      }
    } finally {
      _pendingWrite = null;
      gate.complete();
    }
  }

  SupabaseClient get db => Supabase.instance.client;
  Future<List<Map<String, dynamic>>> _rows(String key) async {
    final raw = (await SharedPreferences.getInstance()).getString(key);
    return raw == null
        ? []
        : List<Map<String, dynamic>>.from(jsonDecode(raw) as List);
  }

  Future<void> _save(String key, List<Map<String, dynamic>> rows) async {
    if (!await (await SharedPreferences.getInstance()).setString(
      key,
      jsonEncode(rows),
    )) {
      throw StateError('Could not save the discussion. Try again.');
    }
  }

  Future<CommunityAccess> access() async {
    if (demo) {
      final prefs = await SharedPreferences.getInstance();
      final id = prefs.getString(ExpertRepository.accountKey) ?? 'demo-farmer';
      final blocks = await _rows(blocksKey);
      return CommunityAccess(
        id: id,
        name:
            prefs.getString('community.name.$id') ??
            prefs.getString('aqualedger.demo.farmer-name.v1') ??
            'Community member',
        role:
            prefs.getString(
              'aqualedger.demo.role.${id.replaceFirst('+', '')}.v1',
            ) ??
            'FARMER',
        blockReason:
            blocks.where((b) => b['user_id'] == id).firstOrNull?['reason']
                as String?,
      );
    }
    final id = db.auth.currentUser?.id;
    if (id == null) throw const FormatException('Sign in to use Ask Expert.');
    final profile = await db
        .from('profiles')
        .select('full_name,user_type,status')
        .eq('id', id)
        .single();
    if (profile['status'] != 'ACTIVE') {
      throw const FormatException('Your account is not active.');
    }
    final block = await db
        .from('community_restrictions')
        .select('reason')
        .eq('user_id', id)
        .maybeSingle();
    return CommunityAccess(
      id: id,
      name: profile['full_name'] as String,
      role: profile['user_type'] as String,
      blockReason: block?['reason'] as String?,
    );
  }

  Future<CommunityAccess> _posting() async {
    final a = await access();
    if (!a.canPost) {
      throw const FormatException('Posting is blocked for this account.');
    }
    return a;
  }

  Future<List<CommunityQuestion>> questions({
    String search = '',
    String topic = '',
    String filter = 'All',
    int offset = 0,
    int limit = 30,
    String? id,
  }) async {
    if (!demo) {
      final rows =
          await db.rpc(
                'community_feed',
                params: {
                  'p_search': search,
                  'p_topic': topic,
                  'p_filter': filter,
                  'p_offset': offset,
                  'p_limit': limit,
                  'p_id': id,
                },
              )
              as List;
      return rows
          .map((r) => CommunityQuestion(Map<String, dynamic>.from(r as Map)))
          .toList();
    }
    final account = await access();
    final answerRows = await _rows(answersKey);
    final rows =
        (await _rows(questionsKey))
            .where(
              (q) => q['removed_at'] == null && (id == null || q['id'] == id),
            )
            .map((q) {
              final likes = List<String>.from(q['likes'] as List? ?? []);
              return CommunityQuestion({
                ...q,
                'first_replied_at':
                    q['first_replied_at'] ??
                    answerRows
                        .where((a) => a['question_id'] == q['id'])
                        .firstOrNull?['created_at'],
                'answer_count': answerRows
                    .where(
                      (a) =>
                          a['question_id'] == q['id'] &&
                          a['removed_at'] == null,
                    )
                    .length,
                'like_count': likes.length,
                'liked_by_me': likes.contains(account.id),
              });
            })
            .where(
              (q) =>
                  (topic.isEmpty || q.topic == topic) &&
                  ('${q.title} ${q.body}'.toLowerCase().contains(
                    search.trim().toLowerCase(),
                  )) &&
                  (filter == 'All' ||
                      (filter == 'My posts' && q.authorId == account.id) ||
                      (filter == 'Answered' && q.answerCount > 0) ||
                      (filter == 'Unanswered' && q.answerCount == 0)),
            )
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return rows.skip(offset).take(limit).toList();
  }

  Future<CommunityQuestion?> question(String id) async =>
      (await questions(id: id)).firstOrNull;
  Future<List<CommunityAnswer>> answers(String id) async {
    if (demo) {
      if (await question(id) == null) return [];
      final all = await _rows(answersKey);
      return all
          .where((a) => a['question_id'] == id && a['removed_at'] == null)
          .map(
            (a) => CommunityAnswer({
              ...a,
              'first_replied_at':
                  a['first_replied_at'] ??
                  all
                      .where((r) => r['parent_answer_id'] == a['id'])
                      .firstOrNull?['created_at'],
            }),
          )
          .toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }
    final rows = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += 500) {
      final page = await db
          .from('community_answers')
          .select(
            'id,question_id,parent_answer_id,author_id,body,author_name,author_role,created_at,revision,updated_at,first_replied_at',
          )
          .eq('question_id', id)
          .isFilter('removed_at', null)
          .order('created_at')
          .order('id')
          .range(offset, offset + 499);
      rows.addAll(page);
      if (page.length < 500) break;
    }
    return rows.map(CommunityAnswer.new).toList();
  }

  Future<String> createQuestion({
    required String title,
    required String body,
    required String topic,
    required String requestKey,
    List<CommunityPhoto> photos = const [],
  }) => _write(() async {
    if (title.trim().length < 5 ||
        title.trim().length > 160 ||
        body.trim().length < 10 ||
        body.trim().length > 5000 ||
        !expertTopics.contains(topic) ||
        photos.length > 3) {
      throw const FormatException(
        'Check the title, details, category and up to three photos.',
      );
    }
    final account = await _posting();
    if (demo) {
      final rows = await _rows(questionsKey);
      final existing = rows
          .where(
            (q) =>
                q['request_key'] == requestKey && q['author_id'] == account.id,
          )
          .firstOrNull;
      if (existing != null) return existing['id'] as String;
      final id = const Uuid().v4();
      rows.add({
        'id': id,
        'title': title.trim(),
        'body': body.trim(),
        'topic': topic,
        'author_id': account.id,
        'author_name': account.name,
        'author_role': account.role,
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'request_key': requestKey,
        'revision': 1,
        'photos': photos
            .map((p) => 'data:${p.mime};base64,${base64Encode(p.bytes)}')
            .toList(),
        'likes': <String>[],
      });
      await _save(questionsKey, rows);
      return id;
    }
    final paths = <String>[];
    try {
      for (final photo in photos) {
        final path = '${account.id}/${const Uuid().v4()}.${photo.extension}';
        await db.storage
            .from('community-photos')
            .uploadBinary(
              path,
              photo.bytes,
              fileOptions: FileOptions(contentType: photo.mime),
            );
        paths.add(path);
      }
      final id =
          await db.rpc(
                'community_create_question',
                params: {
                  'p_title': title.trim(),
                  'p_body': body.trim(),
                  'p_topic': topic,
                  'p_request_key': requestKey,
                  'p_photos': paths,
                },
              )
              as String;
      return id;
    } finally {
      // Storage only permits deleting unattached files. Committed photos are retained,
      // including when the server committed but the response was lost.
      for (final path in paths) {
        try {
          await db.storage.from('community-photos').remove([path]);
        } catch (_) {}
      }
    }
  });

  Future<void> answer(
    String questionId,
    String body, {
    required String requestKey,
    String? parentId,
  }) => _write(() async {
    if (body.trim().length < 2 || body.trim().length > 8000) {
      throw const FormatException('Write an answer of 2–8000 characters.');
    }
    final account = await _posting();
    if (!demo) {
      await db.rpc(
        'community_add_answer',
        params: {
          'p_question_id': questionId,
          'p_body': body.trim(),
          'p_request_key': requestKey,
          'p_parent_answer_id': parentId,
        },
      );
      return;
    }
    final questions = await _rows(questionsKey);
    final question = questions
        .where((q) => q['id'] == questionId && q['removed_at'] == null)
        .firstOrNull;
    if (question == null) throw const FormatException('Question unavailable.');
    final rows = await _rows(answersKey);
    final prior = rows
        .where(
          (a) => a['request_key'] == requestKey && a['author_id'] == account.id,
        )
        .firstOrNull;
    if (prior != null) {
      if (prior['question_id'] != questionId ||
          prior['body'] != body.trim() ||
          prior['parent_answer_id'] != parentId) {
        throw const FormatException('Answer request already used.');
      }
      return;
    }
    final parent = parentId == null
        ? null
        : rows
              .where(
                (a) =>
                    a['id'] == parentId &&
                    a['question_id'] == questionId &&
                    a['removed_at'] == null,
              )
              .firstOrNull;
    if (parentId != null && parent == null) {
      throw const FormatException('Reply unavailable.');
    }
    final repliedAt = DateTime.now().toUtc().toIso8601String();
    question['first_replied_at'] ??= repliedAt;
    parent?['first_replied_at'] ??= repliedAt;
    await _save(questionsKey, questions);
    rows.add({
      'id': const Uuid().v4(),
      'question_id': questionId,
      'revision': 1,
      'parent_answer_id': parentId,
      'author_id': account.id,
      'author_name': account.name,
      'author_role': account.role,
      'body': body.trim(),
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'request_key': requestKey,
    });
    await _save(answersKey, rows);
  });

  Future<void> setLike(String questionId, bool liked) => _write(() async {
    final account = await _posting();
    if (!demo) {
      await db.rpc(
        'community_set_like',
        params: {'p_question_id': questionId, 'p_liked': liked},
      );
      return;
    }
    final rows = await _rows(questionsKey);
    final q = rows.firstWhere(
      (q) => q['id'] == questionId && q['removed_at'] == null,
    );
    final likes = List<String>.from(q['likes'] as List? ?? []);
    likes.remove(account.id);
    if (liked) likes.add(account.id);
    q['likes'] = likes;
    await _save(questionsKey, rows);
  });

  Future<void> report(
    String questionId, {
    String? answerId,
    required String reason,
    String details = '',
  }) => _write(() async {
    if (!demo) {
      await db.rpc(
        'community_report',
        params: {
          'p_question_id': questionId,
          'p_answer_id': answerId,
          'p_reason': reason,
          'p_details': details,
        },
      );
      return;
    }
    final a = await access();
    if (![
          'Misleading information',
          'Abuse or harassment',
          'Spam',
          'Other',
        ].contains(reason) ||
        details.trim().length > 1000) {
      throw const FormatException('Check the report reason and details.');
    }
    final question = (await _rows(questionsKey))
        .where((q) => q['id'] == questionId && q['removed_at'] == null)
        .firstOrNull;
    if (question == null) throw const FormatException('Post unavailable.');
    final target = answerId == null
        ? question
        : (await _rows(answersKey))
              .where(
                (r) =>
                    r['id'] == answerId &&
                    r['question_id'] == questionId &&
                    r['removed_at'] == null,
              )
              .firstOrNull;
    if (target == null) throw const FormatException('Post unavailable.');
    if (target['author_id'] == a.id) {
      throw const FormatException('You cannot report your own content.');
    }
    final rows = await _rows(reportsKey);
    if (!rows.any(
      (r) =>
          r['question_id'] == questionId &&
          r['answer_id'] == answerId &&
          r['reporter_id'] == a.id,
    )) {
      rows.add({
        'question_id': questionId,
        'answer_id': answerId,
        'reporter_id': a.id,
        'reason': reason,
        'details': details,
      });
    }
    await _save(reportsKey, rows);
  });

  Future<void> editQuestion(
    CommunityQuestion question, {
    required String title,
    required String body,
    required String topic,
  }) => _edit(
    question.id,
    null,
    question.revision,
    body,
    title: title,
    topic: topic,
  );

  Future<void> editAnswer(CommunityAnswer answer, String body) =>
      _edit(answer.questionId, answer.id, answer.revision, body);

  Future<void> _edit(
    String questionId,
    String? answerId,
    int revision,
    String body, {
    String? title,
    String? topic,
  }) => _write(() async {
    final account = await _posting();
    final text = body.trim();
    if (text.length < (answerId == null ? 10 : 2) ||
        text.length > (answerId == null ? 5000 : 8000) ||
        (answerId == null &&
            (title == null ||
                title.trim().length < 5 ||
                title.trim().length > 160 ||
                !expertTopics.contains(topic)))) {
      throw const FormatException('Check the text and category before saving.');
    }
    if (!demo) {
      await db.rpc(
        'community_edit_post',
        params: {
          'p_question_id': questionId,
          'p_answer_id': answerId,
          'p_body': text,
          'p_expected_revision': revision,
          'p_title': title?.trim(),
          'p_topic': topic,
        },
      );
      return;
    }
    final questions = await _rows(questionsKey);
    final question = questions
        .where((q) => q['id'] == questionId && q['removed_at'] == null)
        .firstOrNull;
    if (question == null) throw const FormatException('Question unavailable.');
    final answers = await _rows(answersKey);
    final target = answerId == null
        ? question
        : answers
              .where(
                (a) =>
                    a['id'] == answerId &&
                    a['question_id'] == questionId &&
                    a['removed_at'] == null,
              )
              .firstOrNull;
    if (target == null) throw const FormatException('Reply unavailable.');
    _own(target, account);
    final current = (target['revision'] as num?)?.toInt() ?? 1;
    if (current == revision + 1 &&
        target['body'] == text &&
        (answerId != null ||
            (target['title'] == title?.trim() && target['topic'] == topic))) {
      return;
    }
    _unreplied(target, answers, questionId, answerId);
    if (current != revision) {
      throw const FormatException(
        'This post changed. Reload before editing again.',
      );
    }
    target['body'] = text;
    if (answerId == null) {
      target['title'] = title!.trim();
      target['topic'] = topic;
    }
    target['revision'] = current + 1;
    target['updated_at'] = DateTime.now().toUtc().toIso8601String();
    await _save(
      answerId == null ? questionsKey : answersKey,
      answerId == null ? questions : answers,
    );
  });

  Future<void> deleteQuestion(CommunityQuestion question) =>
      _delete(question.id, null, question.revision);
  Future<void> deleteAnswer(CommunityAnswer answer) =>
      _delete(answer.questionId, answer.id, answer.revision);

  Future<void> _delete(
    String questionId,
    String? answerId,
    int revision,
  ) => _write(() async {
    final account = await _posting();
    if (!demo) {
      await db.rpc(
        'community_delete_own_post',
        params: {
          'p_question_id': questionId,
          'p_answer_id': answerId,
          'p_expected_revision': revision,
        },
      );
      return;
    }
    final questions = await _rows(questionsKey);
    final question = questions.where((q) => q['id'] == questionId).firstOrNull;
    if (question == null ||
        (answerId != null && question['removed_at'] != null)) {
      throw const FormatException('Question unavailable.');
    }
    final answers = await _rows(answersKey);
    final target = answerId == null
        ? question
        : answers
              .where(
                (a) => a['id'] == answerId && a['question_id'] == questionId,
              )
              .firstOrNull;
    if (target == null) throw const FormatException('Reply unavailable.');
    _own(target, account);
    final current = (target['revision'] as num?)?.toInt() ?? 1;
    if (target['removed_at'] != null &&
        target['removal_reason'] == 'Deleted by author' &&
        current == revision + 1) {
      return;
    }
    if (target['removed_at'] != null) {
      throw const FormatException('Post unavailable.');
    }
    _unreplied(target, answers, questionId, answerId);
    if (current != revision) {
      throw const FormatException('This post changed. Reload before deleting.');
    }
    target.addAll({
      'removed_at': DateTime.now().toUtc().toIso8601String(),
      'removed_by': account.id,
      'removal_reason': 'Deleted by author',
      'revision': current + 1,
    });
    await _save(
      answerId == null ? questionsKey : answersKey,
      answerId == null ? questions : answers,
    );
  });

  void _own(Map<String, dynamic> target, CommunityAccess account) {
    if (target['author_id'] != account.id) {
      throw const FormatException(
        'Only the author can edit or delete this post.',
      );
    }
  }

  void _unreplied(
    Map<String, dynamic> target,
    List<Map<String, dynamic>> answers,
    String questionId,
    String? answerId,
  ) {
    if (target['first_replied_at'] != null ||
        answers.any(
          (a) => answerId == null
              ? a['question_id'] == questionId
              : a['parent_answer_id'] == answerId,
        )) {
      throw FormatException(
        answerId == null
            ? 'This question has received a reply and can no longer be edited or deleted.'
            : 'This reply has received a direct reply and can no longer be edited or deleted.',
      );
    }
  }

  Future<String> photoUrl(String path) async => path.startsWith('data:')
      ? path
      : await db.storage.from('community-photos').createSignedUrl(path, 60);
}
