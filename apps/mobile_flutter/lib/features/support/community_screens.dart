import '../../core/widgets/session_draft.dart';
import '../../core/widgets/aqua_dropdown.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../app/theme.dart';
import '../../core/config/app_config.dart';
import '../../core/data/community_repository.dart';
import '../../core/data/community_topics.dart';
import '../../core/widgets/role_nav.dart';
import '../../core/widgets/page_navigation.dart';
import 'question_text.dart';
import 'support_page_design.dart';
import 'discussion_page_design.dart';
import '../farmer/record_form_focus.dart';
import '../../core/widgets/form_control_design.dart';

const _ink = AquaColors.ink;
const _teal = AquaColors.brand;
const _muted = AquaColors.muted;
String _base(bool technician) =>
    technician ? '/technician/questions' : '/farmer/ask-expert';
String communityTime(DateTime time) {
  final d = DateTime.now().difference(time);
  if (d.inMinutes < 1) return 'Just now';
  if (d.inHours < 1) return '${d.inMinutes}m ago';
  if (d.inDays < 1) return '${d.inHours}h ago';
  if (d.inDays < 7) return '${d.inDays}d ago';
  return DateFormat('d MMM yyyy').format(time);
}

void _message(BuildContext context, String message) => ScaffoldMessenger.of(
  context,
).showSnackBar(SnackBar(content: Text(message)));
String _error(Object error) {
  if (error is FormatException) return error.message;
  if (error is PostgrestException) {
    if (['PGRST202', '42703', '42883'].contains(error.code)) {
      return 'Ask Expert needs a database update. Please contact support.';
    }
    return error.message;
  }
  return 'Could not complete this request. Check your connection and try again.';
}

class CommunityFeedScreen extends ConsumerStatefulWidget {
  const CommunityFeedScreen({super.key, this.technician = false});
  final bool technician;
  @override
  ConsumerState<CommunityFeedScreen> createState() =>
      _CommunityFeedScreenState();
}

class _CommunityFeedScreenState extends ConsumerState<CommunityFeedScreen>
    with SessionDraftMixin<CommunityFeedScreen> {
  @override
  String get sessionDraftKey => 'community/search/${widget.technician}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'draftSearch': draftSearch,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String>(
      'search',
      () => search,
      (value) => search = value,
    ),
    SessionDraftValue<String>('topic', () => topic, (value) => topic = value),
    SessionDraftValue<String>(
      'filter',
      () => filter,
      (value) => filter = value,
    ),
  ];

  final draftSearch = TextEditingController();

  List<CommunityQuestion> rows = [];
  String search = '', topic = '', filter = 'All';
  bool loading = true, more = false;
  String? error;
  Timer? debounce;
  int generation = 0;
  CommunityRepository get repo => ref.read(communityRepositoryProvider);
  @override
  void initState() {
    super.initState();
    initializeSessionDraft(ref.read(sessionDraftStoreProvider));
    _load();
  }

  @override
  void dispose() {
    draftSearch.dispose();
    debounce?.cancel();
    super.dispose();
  }

  Future<void> _load({bool append = false}) async {
    final token = ++generation;
    setState(() {
      loading = true;
      error = null;
      if (!append) rows = [];
    });
    try {
      final page = await repo.questions(
        search: search,
        topic: topic,
        filter: filter,
        offset: append ? rows.length : 0,
      );
      if (!mounted || token != generation) return;
      setState(() {
        rows = append ? [...rows, ...page] : page;
        more = page.length == 30;
        loading = false;
      });
    } catch (e) {
      if (mounted && token == generation) {
        setState(() {
          error = _error(e);
          loading = false;
        });
      }
    }
  }

  Future<void> _open(String route) async {
    await context.push(route);
    if (mounted) {
      ref.invalidate(communityAccessProvider);
      await _load();
    }
  }

  Future<void> _logout() async {
    try {
      if (AppConfig.hasSupabase) {
        await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
      } else {
        await (await SharedPreferences.getInstance()).remove(
          communityAccountKey,
        );
      }
      ref.invalidate(communityAccessProvider);
      ref.read(sessionDraftStoreProvider).expire();
      ref.invalidate(sessionDraftStoreProvider);
      if (mounted) context.go('/login');
    } catch (e) {
      if (mounted) _message(context, _error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final accessState = ref.watch(communityAccessProvider);
    final access = accessState.value;
    return RecordFormFocus(
      child: Scaffold(
        backgroundColor: AquaColors.background,
        appBar: AppBar(
          leading: pageBackButton(context),
          titleSpacing: 0,
          title: const Text('Ask Expert', style: DiscussionPageDesign.title),
          actions: [
            if (widget.technician)
              IconButton(
                tooltip: 'Log out',
                onPressed: _logout,
                icon: const Icon(Icons.logout, size: 20),
              ),
          ],
        ),
        bottomNavigationBar:
            widget.technician || (access != null && access.role != 'FARMER')
            ? null
            : const RoleNav(role: 'farmer', index: 3),
        body: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(communityAccessProvider);
            await _load();
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              const Text(
                'Questions, answers & shared experience.',
                style: DiscussionPageDesign.secondary,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: draftSearch,
                style: DiscussionPageDesign.body,
                textInputAction: TextInputAction.search,
                decoration: FormControlDesign.search(
                  DiscussionPageDesign.input(
                    'Search discussions',
                  ).copyWith(prefixIcon: const Icon(Icons.search, size: 20)),
                ),
                onSubmitted: (_) => FocusScope.of(context).unfocus(),
                onChanged: (value) {
                  search = value;
                  debounce?.cancel();
                  debounce = Timer(const Duration(milliseconds: 350), _load);
                },
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final category = AquaDropdownFormField<String>(
                    isExpanded: true,
                    initialValue: topic,
                    style: DiscussionPageDesign.secondary.copyWith(color: _ink),
                    menuMaxHeight: 320,
                    icon: const Icon(Icons.keyboard_arrow_down, size: 18),
                    decoration: DiscussionPageDesign.input('All categories'),
                    items: ['', ...communityTopics]
                        .map(
                          (item) => DropdownMenuItem(
                            value: item,
                            child: Text(item.isEmpty ? 'All categories' : item),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      FocusScope.of(context).unfocus();
                      topic = value ?? '';
                      _load();
                    },
                  );
                  final ask = FilledButton.icon(
                    style: DiscussionPageDesign.primary,
                    onPressed: access?.canPost == true
                        ? () => _open('${_base(widget.technician)}/new')
                        : null,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Ask a question'),
                  );
                  if (constraints.maxWidth < 290 ||
                      MediaQuery.textScalerOf(context).scale(14) > 17) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [category, const SizedBox(height: 10), ask],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: category),
                      const SizedBox(width: 10),
                      ask,
                    ],
                  );
                },
              ),
              if (access != null && !access.canPost)
                _Blocked(reason: access.blockReason!),
              if (accessState.hasError)
                TextButton(
                  onPressed: () => ref.invalidate(communityAccessProvider),
                  style: DiscussionPageDesign.action,
                  child: const Text('Could not check posting access. Retry'),
                ),
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: AquaColors.line)),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final value in [
                        'All',
                        'My posts',
                        'Answered',
                        'Unanswered',
                      ])
                        DiscussionFilter(
                          label: value,
                          selected: filter == value,
                          onSelected: () {
                            filter = value;
                            _load();
                          },
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 18, 0, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        filter == 'All' ? 'Discussions' : filter,
                        style: DiscussionPageDesign.label,
                      ),
                    ),
                    const Text(
                      'Latest first',
                      style: DiscussionPageDesign.secondary,
                    ),
                  ],
                ),
              ),
              if (loading && rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (!loading && error == null && rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 24,
                  ),
                  child: Column(
                    children: [
                      const Icon(Icons.forum_outlined, size: 32, color: _teal),
                      const SizedBox(height: 12),
                      Text(
                        search.isNotEmpty || topic.isNotEmpty || filter != 'All'
                            ? 'No discussions match these filters.'
                            : 'Start a conversation',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: _ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Share a question or help another farmer with your experience.',
                        textAlign: TextAlign.center,
                        style: SupportPageDesign.secondary,
                      ),
                    ],
                  ),
                ),
              for (final question in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _CommunityQuestionCard(
                    question: question,
                    canPost: access?.canPost == true,
                    onOpen: () =>
                        _open('${_base(widget.technician)}/${question.id}'),
                    onLikeChanged: () async {
                      final updated = await repo.question(question.id);
                      if (mounted && updated != null) {
                        setState(
                          () => rows = rows
                              .map(
                                (row) => row.id == question.id ? updated : row,
                              )
                              .toList(),
                        );
                      }
                    },
                  ),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Column(
                    children: [
                      Text(error!, style: SupportPageDesign.secondary),
                      TextButton(
                        onPressed: () => _load(append: rows.isNotEmpty),
                        style: SupportPageDesign.action,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              if (more && error == null)
                TextButton(
                  onPressed: loading ? null : () => _load(append: true),
                  style: SupportPageDesign.action,
                  child: Text(loading ? 'Loading…' : 'Load more discussions'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CommunityQuestionCard extends StatelessWidget {
  const _CommunityQuestionCard({
    required this.question,
    required this.canPost,
    required this.onOpen,
    required this.onLikeChanged,
  });

  final CommunityQuestion question;
  final bool canPost;
  final VoidCallback onOpen;
  final Future<void> Function() onLikeChanged;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: const BorderSide(color: AquaColors.line),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CompactCommunityByline(
              name: question.authorName,
              role: question.authorRole,
              time: question.createdAt,
              compact: true,
            ),
            const SizedBox(height: 6),
            _Topic(question.topic),
            const SizedBox(height: 3),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    questionText(
                      title: question.title,
                      body: question.body,
                    ).replaceAll(RegExp(r'\s+'), ' '),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: DiscussionPageDesign.feedQuestion,
                  ),
                ),
                if (question.photos.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: CommunityPhotoView(
                      path: question.photos.first,
                      size: 52,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: TextButton.icon(
                    onPressed: onOpen,
                    style: DiscussionPageDesign.action,
                    icon: const Icon(Icons.chat_bubble_outline, size: 16),
                    label: Text(
                      question.answerCount == 0
                          ? 'Be first to reply'
                          : '${question.answerCount} ${question.answerCount == 1 ? 'reply' : 'replies'}',
                    ),
                  ),
                ),
                _LikeButton(
                  question: question,
                  canPost: canPost,
                  onChanged: onLikeChanged,
                  compact: true,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _CompactCommunityByline extends StatelessWidget {
  const _CompactCommunityByline({
    required this.name,
    required this.role,
    required this.time,
    this.compact = false,
  });
  final String name, role;
  final DateTime time;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Row(
        children: [
          DiscussionAvatar(name: name, radius: 13),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: DiscussionPageDesign.label.copyWith(fontSize: 12),
                ),
                if (role == 'TECHNICIAN' || role == 'ADMIN')
                  Text(
                    role == 'TECHNICIAN' ? 'Technician' : 'Admin',
                    style: DiscussionPageDesign.secondary.copyWith(
                      fontSize: 11,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            communityTime(time),
            style: DiscussionPageDesign.secondary.copyWith(fontSize: 11),
          ),
        ],
      );
    }
    return Row(
      children: [
        DiscussionAvatar(name: name),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: DiscussionPageDesign.label),
              Text(
                '${role == 'TECHNICIAN'
                    ? 'Technician'
                    : role == 'ADMIN'
                    ? 'Admin'
                    : 'Farmer'} · ${communityTime(time)}',
                style: DiscussionPageDesign.secondary,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class CommunityComposeScreen extends ConsumerStatefulWidget {
  const CommunityComposeScreen({super.key, this.technician = false});
  final bool technician;
  @override
  ConsumerState<CommunityComposeScreen> createState() =>
      _CommunityComposeScreenState();
}

class _CommunityComposeScreenState extends ConsumerState<CommunityComposeScreen>
    with SessionDraftMixin<CommunityComposeScreen> {
  @override
  String get sessionDraftKey => 'community/new/${widget.technician}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'body': body,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String>('topic', () => topic, (value) => topic = value),
    SessionDraftValue<String>(
      'requestKey',
      () => requestKey,
      (value) => requestKey = value,
    ),
    SessionDraftValue<List<CommunityPhoto>>(
      'photos',
      () => List<CommunityPhoto>.of(photos),
      (value) {
        photos
          ..clear()
          ..addAll(value);
      },
    ),
  ];

  final body = TextEditingController();
  final form = GlobalKey<FormState>();
  final photos = <CommunityPhoto>[];
  String topic = communityTopics.first, requestKey = const Uuid().v4();
  bool busy = false, picking = false;
  String? error;
  String? draftKey;
  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void dispose() {
    body.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    try {
      final access = await ref.read(communityRepositoryProvider).access();
      draftKey = 'community.draft.${access.id}';
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(draftKey!);
      if (!mounted) return;
      if (!kIsWeb && Theme.of(context).platform == TargetPlatform.android) {
        final lost = await ImagePicker().retrieveLostData();
        if (lost.files != null && hasSessionDraft) await _addFiles(lost.files!);
        if (lost.exception != null) {
          throw const FormatException(
            'The photo could not be recovered. Please select it again.',
          );
        }
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => error = _error(e));
    }
  }

  Future<void> _saveDraft() async {
    saveSessionDraft();
  }

  Future<void> _addFiles(List<XFile> files) async {
    for (final file in files) {
      if (photos.length >= 3) break;
      final p = CommunityPhoto(await file.readAsBytes());
      if (!mounted) return;
      setState(() => photos.add(p));
    }
  }

  Future<void> _pick(bool camera) async {
    FocusScope.of(context).unfocus();
    setState(() {
      picking = true;
      error = null;
    });
    try {
      await _saveDraft();
      final picker = ImagePicker();
      if (camera) {
        final file = await picker.pickImage(
          source: ImageSource.camera,
          maxWidth: 1600,
          imageQuality: 80,
          requestFullMetadata: false,
        );
        if (file != null) await _addFiles([file]);
      } else {
        await _addFiles(
          await picker.pickMultiImage(
            maxWidth: 1600,
            imageQuality: 80,
            requestFullMetadata: false,
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = _error(e));
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> _submit() async {
    if (busy || picking) return;
    FocusScope.of(context).unfocus();
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final id = await submitSessionDraft(
        () => ref
            .read(communityRepositoryProvider)
            .createQuestion(
              title: questionTitleFromText(body.text),
              body: body.text,
              topic: topic,
              requestKey: requestKey,
              photos: photos,
            ),
      );
      clearSessionDraft();
      if (draftKey != null) {
        await (await SharedPreferences.getInstance()).remove(draftKey!);
      }
      if (mounted) context.pushReplacement('${_base(widget.technician)}/$id');
    } catch (e) {
      if (mounted) setState(() => error = _error(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => RecordFormFocus(
    child: Scaffold(
      backgroundColor: AquaColors.background,
      appBar: AppBar(
        leading: pageBackButton(context),
        titleSpacing: 0,
        title: const Text('Ask a question', style: DiscussionPageDesign.title),
      ),
      body: Column(
        children: [
          Expanded(
            child: Form(
              key: form,
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 15, 20, 24),
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AquaColors.brandSoft.withValues(alpha: .48),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.people_outline,
                            size: 18,
                            color: _teal,
                          ),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Your name and question will be visible to the community.',
                            style: TextStyle(
                              fontSize: 14,
                              height: 22 / 14,
                              color: AquaColors.brandStrong,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text('Category', style: DiscussionPageDesign.label),
                  const SizedBox(height: 6),
                  AquaDropdownFormField<String>(
                    isExpanded: true,
                    key: ValueKey(topic),
                    initialValue: topic,
                    style: DiscussionPageDesign.body.copyWith(fontSize: 13),
                    menuMaxHeight: 320,
                    icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                    decoration: DiscussionPageDesign.input('Select a category'),
                    items: communityTopics
                        .map(
                          (item) =>
                              DropdownMenuItem(value: item, child: Text(item)),
                        )
                        .toList(),
                    onChanged: busy
                        ? null
                        : (value) => setState(() => topic = value!),
                  ),
                  const SizedBox(height: 20),
                  const Text('Question', style: DiscussionPageDesign.label),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: body,
                    enabled: !busy,
                    style: DiscussionPageDesign.body.copyWith(height: 1.6),
                    textCapitalization: TextCapitalization.sentences,
                    maxLength: 5000,
                    minLines: 8,
                    maxLines: 10,
                    decoration:
                        DiscussionPageDesign.input(
                          'What would you like to ask the community?',
                        ).copyWith(
                          alignLabelWithHint: true,
                          counterStyle: DiscussionPageDesign.secondary,
                        ),
                    validator: (value) => (value?.trim().length ?? 0) < 10
                        ? 'Write at least 10 characters.'
                        : null,
                  ),
                  const SizedBox(height: 20),
                  const Text.rich(
                    TextSpan(
                      text: 'Photos',
                      style: DiscussionPageDesign.label,
                      children: [
                        TextSpan(
                          text: '  (optional)',
                          style: DiscussionPageDesign.secondary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Up to 3 photos · under 5 MB each',
                    style: DiscussionPageDesign.secondary,
                  ),
                  if (photos.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (var i = 0; i < photos.length; i++)
                          Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.memory(
                                  photos[i].bytes,
                                  width: 90,
                                  height: 90,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              Positioned(
                                right: 0,
                                top: 0,
                                child: IconButton.filled(
                                  tooltip: 'Remove photo ${i + 1}',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: busy
                                      ? null
                                      : () =>
                                            setState(() => photos.removeAt(i)),
                                  icon: const Icon(Icons.close, size: 16),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: busy || picking || photos.length >= 3
                              ? null
                              : () => _pick(false),
                          style: SupportPageDesign.attachment,
                          icon: const Icon(
                            Icons.photo_library_outlined,
                            size: 18,
                          ),
                          label: const Text('Add photos'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: busy || picking || photos.length >= 3
                              ? null
                              : () => _pick(true),
                          style: SupportPageDesign.attachment,
                          icon: const Icon(Icons.camera_alt_outlined, size: 18),
                          label: const Text('Camera'),
                        ),
                      ),
                    ],
                  ),
                  if (picking) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                  ],
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        error!,
                        style: DiscussionPageDesign.secondary.copyWith(
                          color: AquaColors.danger,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          // Kept inside the resizing body so the action stays above the keyboard.
          Container(
            decoration: const BoxDecoration(
              color: AquaColors.background,
              border: Border(top: BorderSide(color: AquaColors.line)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: FilledButton(
                  onPressed: busy || picking ? null : _submit,
                  style: DiscussionPageDesign.primary,
                  child: Text(busy ? 'Posting…' : 'Post question'),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class CommunityEditPostScreen extends ConsumerStatefulWidget {
  const CommunityEditPostScreen({
    super.key,
    required this.question,
    this.answer,
  });
  final CommunityQuestion question;
  final CommunityAnswer? answer;
  @override
  ConsumerState<CommunityEditPostScreen> createState() =>
      _CommunityEditPostScreenState();
}

class _CommunityEditPostScreenState
    extends ConsumerState<CommunityEditPostScreen>
    with SessionDraftMixin<CommunityEditPostScreen> {
  @override
  String get sessionDraftKey =>
      'community/edit/${widget.question.id}/${widget.answer?.id ?? 'question'}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'body': body,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String>('topic', () => topic, (value) => topic = value),
  ];

  late final TextEditingController body = TextEditingController(
    text:
        widget.answer?.body ??
        questionText(title: widget.question.title, body: widget.question.body),
  );
  late String topic = widget.question.topic;
  bool busy = false;
  String? error;
  bool get isQuestion => widget.answer == null;

  @override
  void dispose() {
    body.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    final repository = ref.read(communityRepositoryProvider);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (isQuestion) {
        await submitSessionDraft(
          () => repository.editQuestion(
            widget.question,
            title: questionTitleFromText(body.text),
            body: body.text,
            topic: topic,
          ),
        );
      } else {
        await submitSessionDraft(
          () => repository.editAnswer(widget.answer!, body.text),
        );
      }
      if (mounted &&
          identical(repository, ref.read(communityRepositoryProvider))) {
        clearSessionDraft();
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) setState(() => error = _error(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      backgroundColor: AquaColors.background,
      appBar: AppBar(
        leading: pageBackButton(context),
        title: Text(isQuestion ? 'Edit question' : 'Edit reply'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (isQuestion) ...[
            const Text('Category', style: SupportPageDesign.label),
            const SizedBox(height: 6),
            AquaDropdownFormField<String>(
              initialValue: topic,
              style: SupportPageDesign.value,
              decoration: SupportPageDesign.input('Category'),
              items: communityTopics
                  .map(
                    (name) => DropdownMenuItem(value: name, child: Text(name)),
                  )
                  .toList(),
              onChanged: busy
                  ? null
                  : (value) => setState(() => topic = value!),
            ),
            const SizedBox(height: 20),
          ],
          Text(
            isQuestion ? 'Question' : 'Reply',
            style: SupportPageDesign.label,
          ),
          const SizedBox(height: 6),
          TextField(
            key: const ValueKey('edit-community-body'),
            controller: body,
            enabled: !busy,
            style: SupportPageDesign.value,
            textCapitalization: TextCapitalization.sentences,
            minLines: 5,
            maxLines: 10,
            maxLength: isQuestion ? 5000 : 8000,
            decoration: SupportPageDesign.input(
              isQuestion ? 'Your question' : 'Your reply',
            ),
          ),
          if (isQuestion && widget.question.photos.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('Photos', style: SupportPageDesign.label),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final path in widget.question.photos)
                  CommunityPhotoView(path: path, size: 90),
              ],
            ),
          ],
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                error!,
                style: SupportPageDesign.secondary.copyWith(
                  color: AquaColors.danger,
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              key: const ValueKey('save-community-edit'),
              onPressed: busy ? null : save,
              style: SupportPageDesign.primary,
              child: Text(busy ? 'Saving…' : 'Save changes'),
            ),
          ),
        ),
      ),
    ),
  );
}

class CommunityThreadScreen extends ConsumerStatefulWidget {
  const CommunityThreadScreen({
    super.key,
    required this.id,
    this.technician = false,
  });
  final String id;
  final bool technician;
  @override
  ConsumerState<CommunityThreadScreen> createState() =>
      _CommunityThreadScreenState();
}

class _CommunityThreadScreenState extends ConsumerState<CommunityThreadScreen>
    with SessionDraftMixin<CommunityThreadScreen> {
  @override
  String get sessionDraftKey => 'community/reply/${widget.id}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'body': body,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String?>(
      'replyId',
      () => replyId,
      (value) => replyId = value,
    ),
    SessionDraftValue<String?>(
      'replyName',
      () => replyName,
      (value) => replyName = value,
    ),
    SessionDraftValue<String>(
      'requestKey',
      () => requestKey,
      (value) => requestKey = value,
    ),
  ];

  CommunityQuestion? question;
  List<CommunityAnswer> answers = [];
  bool loading = true, sending = false;
  int loadRevision = 0;
  String? error, replyId, replyName;
  String requestKey = const Uuid().v4();
  final body = TextEditingController();
  final focus = FocusNode();
  CommunityRepository get repo => ref.read(communityRepositoryProvider);
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    body.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final revision = ++loadRevision;
    final repository = repo;
    try {
      final q = await repository.question(widget.id);
      final a = q == null
          ? <CommunityAnswer>[]
          : await repository.answers(widget.id);
      if (mounted && revision == loadRevision && identical(repository, repo)) {
        setState(() {
          question = q;
          answers = a;
          if (replyId != null && !a.any((answer) => answer.id == replyId)) {
            replyId = null;
            replyName = null;
          }
          loading = false;
          error = null;
        });
      }
    } catch (e) {
      if (mounted && revision == loadRevision && identical(repository, repo)) {
        setState(() {
          error = _error(e);
          loading = false;
        });
      }
    }
  }

  Future<void> _send() async {
    if (sending) return;
    if (body.text.trim().length < 2) {
      _message(context, 'Write an answer first.');
      return;
    }
    setState(() => sending = true);
    try {
      await submitSessionDraft(
        () => repo.answer(
          widget.id,
          body.text,
          requestKey: requestKey,
          parentId: replyId,
        ),
      );
      clearSessionDraft();
      if (!mounted) return;
      body.clear();
      requestKey = const Uuid().v4();
      replyId = null;
      replyName = null;
      focus.unfocus();
      await _load();
    } catch (e) {
      if (mounted) _message(context, _error(e));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> _editPost({CommunityAnswer? answer}) async {
    if (sending || question == null) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            CommunityEditPostScreen(question: question!, answer: answer),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _deletePost({CommunityAnswer? answer}) async {
    final current = question;
    if (sending || current == null) return;
    final kind = answer == null ? 'question' : 'reply';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete $kind?'),
        content: Text('This will remove your $kind from the discussion.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AquaColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final repository = repo;
    setState(() => sending = true);
    try {
      if (answer == null) {
        await repository.deleteQuestion(current);
      } else {
        await repository.deleteAnswer(answer);
      }
      if (!mounted || !identical(repository, repo)) return;
      if (answer == null && Navigator.of(context).canPop()) {
        Navigator.of(context).pop(true);
      } else {
        if (replyId == answer?.id) {
          replyId = null;
          replyName = null;
        }
        await _load();
        if (mounted) {
          _message(
            context,
            answer == null ? 'Question deleted.' : 'Reply deleted.',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        _message(context, _error(e));
        await _load();
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Widget _actions({CommunityAnswer? answer}) {
    final access = ref.watch(communityAccessProvider).value;
    final current = question;
    if (access == null || current == null) return const SizedBox.shrink();
    final author = answer?.authorId ?? current.authorId;
    final id = answer?.id ?? current.id;
    if (author != access.id) {
      return _ReportButton(
        question: current.id,
        answer: answer?.id,
        enabled: !sending,
      );
    }
    final locked = answer == null
        ? current.hasReplies || answers.isNotEmpty
        : answer.hasReplies || answers.any((a) => a.parentId == answer.id);
    if (locked || !access.canPost) return const SizedBox.shrink();
    final kind = answer == null ? 'question' : 'reply';
    return PopupMenuButton<String>(
      key: ValueKey('post-actions-$id'),
      tooltip: answer == null ? 'Question options' : 'Reply options',
      icon: const Icon(Icons.more_horiz, size: 18, color: _muted),
      enabled: !sending,
      onSelected: (action) => action == 'edit'
          ? _editPost(answer: answer)
          : _deletePost(answer: answer),
      itemBuilder: (_) => [
        PopupMenuItem(value: 'edit', child: Text('Edit $kind')),
        PopupMenuItem(value: 'delete', child: Text('Delete $kind')),
      ],
    );
  }

  List<(CommunityAnswer, bool)> _branch(
    CommunityAnswer root,
    Map<String, List<CommunityAnswer>> children, {
    bool nested = false,
  }) {
    final result = <(CommunityAnswer, bool)>[];
    final pending = [(root, nested)];
    final visited = <String>{};
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      if (!visited.add(node.$1.id)) continue;
      result.add(node);
      pending.addAll(
        (children[node.$1.id] ?? []).reversed.map((child) => (child, true)),
      );
    }
    return result;
  }

  Widget _threadAuthor(String name, String role, DateTime time) => Row(
    children: [
      DiscussionAvatar(name: name, radius: 13),
      const SizedBox(width: 8),
      Expanded(
        child: Wrap(
          spacing: 5,
          runSpacing: 1,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(name, style: DiscussionPageDesign.threadByline),
            if (role == 'TECHNICIAN' || role == 'ADMIN')
              Text(
                role == 'TECHNICIAN' ? 'Technician' : 'Admin',
                style: DiscussionPageDesign.threadMetadata.copyWith(
                  color: _teal,
                  fontSize: 10,
                ),
              ),
          ],
        ),
      ),
      const SizedBox(width: 6),
      Text(communityTime(time), style: DiscussionPageDesign.threadMetadata),
    ],
  );

  Widget _questionCard(CommunityQuestion q, CommunityAccess? access) =>
      Container(
        key: const ValueKey('discussion-question-card'),
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        decoration: DiscussionPageDesign.threadBox(
          color: AquaColors.surfaceLow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _threadAuthor(q.authorName, q.authorRole, q.createdAt),
            const SizedBox(height: 9),
            Text(
              q.topic,
              style: DiscussionPageDesign.threadMetadata.copyWith(color: _teal),
            ),
            const SizedBox(height: 4),
            SelectableText(
              questionText(title: q.title, body: q.body),
              key: const ValueKey('discussion-question-text'),
              style: DiscussionPageDesign.question,
            ),
            if (q.photos.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final path in q.photos)
                      CommunityPhotoView(path: path, size: 96),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _LikeButton(
                  question: q,
                  canPost: access?.canPost == true,
                  onChanged: _load,
                  thread: true,
                ),
                const Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.people_outline, size: 13, color: _muted),
                      SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          'Community',
                          style: DiscussionPageDesign.threadMetadata,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _answer(CommunityAnswer a, {bool nested = false}) {
    final parent = answers
        .where((answer) => answer.id == a.parentId)
        .firstOrNull;
    return Container(
      key: ValueKey('discussion-reply-card-${a.id}'),
      margin: EdgeInsets.only(left: nested ? 18 : 0, bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 2),
      decoration: DiscussionPageDesign.threadBox(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _threadAuthor(a.authorName, a.authorRole, a.createdAt),
          if (parent != null)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Row(
                children: [
                  const Icon(
                    Icons.subdirectory_arrow_right,
                    size: 12,
                    color: _muted,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'to ${parent.authorName}',
                      style: DiscussionPageDesign.threadMetadata,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          SelectableText(a.body, style: DiscussionPageDesign.reply),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton.icon(
                key: ValueKey('reply-to-${a.id}'),
                style: DiscussionPageDesign.threadAction,
                onPressed:
                    sending ||
                        ref.read(communityAccessProvider).value?.canPost != true
                    ? null
                    : () {
                        setState(() {
                          replyId = a.id;
                          replyName = a.authorName;
                          requestKey = const Uuid().v4();
                        });
                        focus.requestFocus();
                      },
                icon: const Icon(Icons.reply, size: 14),
                label: const Text('Reply'),
              ),
              _actions(answer: a),
            ],
          ),
        ],
      ),
    );
  }

  Widget _threadBranch(
    CommunityAnswer root,
    Map<String, List<CommunityAnswer>> children, {
    bool orphan = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final node in _branch(root, children, nested: orphan))
        _answer(node.$1, nested: node.$2),
    ],
  );

  Widget _composer(CommunityAccess? access) => Container(
    decoration: const BoxDecoration(
      color: AquaColors.background,
      border: Border(top: BorderSide(color: AquaColors.line)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (replyId != null)
              Row(
                children: [
                  const Icon(Icons.reply, size: 15, color: _teal),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Replying to $replyName',
                      style: DiscussionPageDesign.threadMetadata.copyWith(
                        color: _teal,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancel reply',
                    onPressed: sending
                        ? null
                        : () => setState(() {
                            replyId = null;
                            replyName = null;
                            requestKey = const Uuid().v4();
                          }),
                    icon: const Icon(Icons.close, size: 16),
                  ),
                ],
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: body,
                    focusNode: focus,
                    enabled: !sending && access?.canPost == true,
                    minLines: 1,
                    maxLines: 3,
                    maxLength: 8000,
                    style: DiscussionPageDesign.reply,
                    textCapitalization: TextCapitalization.sentences,
                    decoration:
                        DiscussionPageDesign.input(
                          replyId == null
                              ? 'Share your experience…'
                              : 'Write your reply…',
                        ).copyWith(
                          counterText: '',
                          hintStyle: DiscussionPageDesign.reply.copyWith(
                            color: _muted,
                          ),
                        ),
                  ),
                ),
                const SizedBox(width: 8),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: body,
                  builder: (context, value, child) => IconButton.filled(
                    tooltip: 'Post reply',
                    style: IconButton.styleFrom(
                      fixedSize: const Size(48, 48),
                      backgroundColor: _teal,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed:
                        sending ||
                            access?.canPost != true ||
                            value.text.trim().length < 2
                        ? null
                        : _send,
                    icon: sending
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send_outlined, size: 20),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(communityAccessProvider).value;
    final q = question;
    final roots = answers.where((a) => a.parentId == null).toList();
    final ids = answers.map((a) => a.id).toSet();
    final children = <String, List<CommunityAnswer>>{};
    for (final answer in answers) {
      if (answer.parentId != null) {
        (children[answer.parentId!] ??= []).add(answer);
      }
    }
    final orphans = answers
        .where((a) => a.parentId != null && !ids.contains(a.parentId))
        .toList();
    return Scaffold(
      backgroundColor: AquaColors.background,
      appBar: AppBar(
        leading: pageBackButton(context),
        titleSpacing: 0,
        title: const Text('Discussion', style: DiscussionPageDesign.title),
        actions: [if (q != null) _actions()],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : q == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(error ?? 'This question is no longer available.'),
                  if (error != null)
                    TextButton(onPressed: _load, child: const Text('Retry')),
                ],
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () async {
                      ref.invalidate(communityAccessProvider);
                      await _load();
                    },
                    child: ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      children: [
                        _questionCard(q, access),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  '${q.answerCount} ${q.answerCount == 1 ? 'reply' : 'replies'}',
                                  style: DiscussionPageDesign.threadByline,
                                ),
                              ),
                              const Flexible(
                                child: Text(
                                  'Oldest first',
                                  textAlign: TextAlign.end,
                                  style: DiscussionPageDesign.threadMetadata,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (answers.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 20),
                                  child: Text(
                                    'Be the first to share your experience.',
                                    style: DiscussionPageDesign.reply,
                                  ),
                                ),
                              for (final root in roots)
                                _threadBranch(root, children),
                              if (orphans.isNotEmpty) ...[
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 12),
                                  child: Text(
                                    'Replies to removed answers',
                                    style: DiscussionPageDesign.threadMetadata,
                                  ),
                                ),
                                for (final answer in orphans)
                                  _threadBranch(answer, children, orphan: true),
                              ],
                              if (error != null)
                                TextButton(
                                  onPressed: _load,
                                  child: Text('$error Retry'),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (access != null && !access.canPost)
                  _Blocked(reason: access.blockReason!)
                else
                  _composer(access),
              ],
            ),
    );
  }
}

class _Topic extends StatelessWidget {
  const _Topic(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: const Color(0xFFEDF6F7),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        color: _teal,
      ),
    ),
  );
}

class _Blocked extends StatelessWidget {
  const _Blocked({required this.reason});
  final String reason;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Text(
      'Posting is paused for your account. $reason\nYou can still read discussions and report content.',
      style: const TextStyle(color: AquaColors.warning, fontSize: 12),
    ),
  );
}

class _LikeButton extends ConsumerStatefulWidget {
  const _LikeButton({
    required this.question,
    required this.canPost,
    required this.onChanged,
    this.compact = false,
    this.thread = false,
  });
  final CommunityQuestion question;
  final bool canPost;
  final Future<void> Function() onChanged;
  final bool compact;
  final bool thread;
  @override
  ConsumerState<_LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends ConsumerState<_LikeButton> {
  bool busy = false;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    style:
        (widget.thread
                ? DiscussionPageDesign.threadAction
                : DiscussionPageDesign.action)
            .copyWith(foregroundColor: const WidgetStatePropertyAll(_muted)),
    onPressed: busy || !widget.canPost
        ? null
        : () async {
            setState(() => busy = true);
            try {
              await ref
                  .read(communityRepositoryProvider)
                  .setLike(widget.question.id, !widget.question.liked);
              await widget.onChanged();
            } catch (e) {
              if (context.mounted) _message(context, _error(e));
            } finally {
              if (mounted) setState(() => busy = false);
            }
          },
    icon: Icon(
      widget.question.liked ? Icons.favorite : Icons.favorite_border,
      color: widget.question.liked ? AquaColors.brand : null,
      size: widget.thread ? 15 : 17,
    ),
    label: Text(
      widget.compact
          ? '${widget.question.likeCount}'
          : '${widget.question.likeCount} ${widget.question.likeCount == 1 ? 'like' : 'likes'}',
      semanticsLabel:
          '${widget.question.likeCount} ${widget.question.likeCount == 1 ? 'like' : 'likes'}',
    ),
  );
}

class _ReportButton extends ConsumerWidget {
  const _ReportButton({
    required this.question,
    this.answer,
    this.enabled = true,
  });
  final String question;
  final String? answer;
  final bool enabled;
  @override
  Widget build(BuildContext context, WidgetRef ref) => PopupMenuButton<String>(
    key: ValueKey('post-actions-${answer ?? question}'),
    tooltip: 'Report content',
    enabled: enabled,
    icon: const Icon(Icons.more_horiz, size: 18, color: _muted),
    onSelected: (_) async {
      final result = await showDialog<(String, String)>(
        context: context,
        builder: (_) =>
            _ReportDialog('community/report/$question/${answer ?? 'question'}'),
      );
      if (result == null) return;
      try {
        await ref
            .read(communityRepositoryProvider)
            .report(
              question,
              answerId: answer,
              reason: result.$1,
              details: result.$2,
            );
        ref
            .read(sessionDraftStoreProvider)
            .remove('community/report/$question/${answer ?? 'question'}');
        if (context.mounted) {
          _message(context, 'Report sent to the administrator.');
        }
      } catch (e) {
        if (context.mounted) _message(context, _error(e));
      }
    },
    itemBuilder: (_) => [
      PopupMenuItem(
        value: 'report',
        child: Text(answer == null ? 'Report question' : 'Report answer'),
      ),
    ],
  );
}

class _ReportDialog extends StatefulWidget {
  const _ReportDialog(this.draftKey);
  final String draftKey;
  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog>
    with SessionDraftMixin<_ReportDialog> {
  @override
  String get sessionDraftKey => widget.draftKey;
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'details': details,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String>(
      'reason',
      () => reason,
      (value) => reason = value,
    ),
  ];

  String reason = 'Misleading information';
  final details = TextEditingController();
  @override
  void dispose() {
    details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Report content'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Tell the administrator what needs attention.'),
          const SizedBox(height: 16),
          AquaDropdownFormField<String>(
            isExpanded: true,
            initialValue: reason,
            items:
                [
                      'Misleading information',
                      'Abuse or harassment',
                      'Spam',
                      'Other',
                    ]
                    .map(
                      (r) => DropdownMenuItem(
                        value: r,
                        child: Text(r, style: const TextStyle(fontSize: 13)),
                      ),
                    )
                    .toList(),
            onChanged: (v) => reason = v!,
          ),
          const SizedBox(height: 12),
          TextField(
            style: FormControlDesign.value,
            controller: details,
            maxLength: 1000,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Details (optional)'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, (reason, details.text.trim())),
        child: const Text('Send report'),
      ),
    ],
  );
}

class CommunityPhotoView extends ConsumerStatefulWidget {
  const CommunityPhotoView({super.key, required this.path, required this.size});
  final String path;
  final double size;
  @override
  ConsumerState<CommunityPhotoView> createState() => _CommunityPhotoViewState();
}

class _CommunityPhotoViewState extends ConsumerState<CommunityPhotoView> {
  late Future<String> url;
  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(CommunityPhotoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) _refresh();
  }

  void _refresh() {
    url = ref.read(communityRepositoryProvider).photoUrl(widget.path);
  }

  Widget _retry() => IconButton(
    tooltip: 'Reload photo',
    onPressed: () => setState(_refresh),
    icon: const Icon(Icons.refresh),
  );
  Widget _image(String src, BoxFit fit) => src.startsWith('data:')
      ? Image.memory(
          base64Decode(src.split(',').last),
          fit: fit,
          errorBuilder: (_, _, _) => _retry(),
        )
      : Image.network(src, fit: fit, errorBuilder: (_, _, _) => _retry());
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: SizedBox(
      width: widget.size,
      height: widget.size,
      child: ColoredBox(
        color: AquaColors.surfaceLow,
        child: FutureBuilder<String>(
          future: url,
          builder: (context, snap) {
            if (snap.hasError) return _retry();
            if (!snap.hasData) {
              return const Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              );
            }
            return InkWell(
              onTap: () => showDialog<void>(
                context: context,
                builder: (context) => Dialog(
                  child: Stack(
                    children: [
                      InteractiveViewer(
                        child: _image(snap.data!, BoxFit.contain),
                      ),
                      Positioned(
                        right: 0,
                        top: 0,
                        child: IconButton.filled(
                          tooltip: 'Close photo',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              child: _image(snap.data!, BoxFit.cover),
            );
          },
        ),
      ),
    ),
  );
}
