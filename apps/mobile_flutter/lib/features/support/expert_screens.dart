import '../../core/widgets/session_draft.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/theme.dart';
import '../../core/data/expert_repository.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/page_navigation.dart';
import 'guide_articles.dart';
import 'support_page_design.dart';
import '../../core/widgets/form_control_design.dart';

class SafetyEventsScreen extends ConsumerStatefulWidget {
  const SafetyEventsScreen({super.key});
  @override
  ConsumerState<SafetyEventsScreen> createState() => _SafetyEventsScreenState();
}

class _SafetyEventsScreenState extends ConsumerState<SafetyEventsScreen>
    with SessionDraftMixin<SafetyEventsScreen> {
  @override
  String get sessionDraftKey => 'guide/search';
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
  ];

  final draftSearch = TextEditingController();

  String search = '';
  String topic = 'All';

  static const topics = {
    'All': null,
    'Pond prep': 'Pond preparation',
    'Water': 'Water quality',
    'Feed': 'Feed and growth',
    'Health': 'Health and biosecurity',
  };

  @override
  void dispose() {
    draftSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = search.trim().toLowerCase();
    final articles = guideArticles.where((article) {
      final matchesTopic = topic == 'All' || article.category == topics[topic];
      final matchesSearch =
          '${article.title} ${article.summary} ${article.category}'
              .toLowerCase()
              .contains(query);
      return matchesTopic && matchesSearch;
    }).toList();
    return Scaffold(
      appBar: AppBar(
        leading: pageBackButton(context),
        titleSpacing: 0,
        title: const Text('Farm Guide', style: SupportPageDesign.title),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(safetyEventsProvider);
            try {
              await ref.read(safetyEventsProvider.future);
            } catch (_) {
              // The sourced articles remain available while checklists are offline.
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            children: [
              const Text(
                'Practical guides for every stage of your crop.',
                style: _guideSecondary,
              ),
              const SizedBox(height: 14),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: TextField(
                  controller: draftSearch,
                  key: const ValueKey('guide-search'),
                  style: SupportPageDesign.value,
                  textAlignVertical: TextAlignVertical.center,
                  decoration: FormControlDesign.search(
                    InputDecoration(
                      hintText: 'Search guides and checklists',
                      hintStyle: const TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: AquaColors.muted,
                      ),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      prefixIcon: const Icon(
                        Icons.search,
                        size: 20,
                        color: AquaColors.muted,
                      ),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                      border: _guideFieldBorder,
                      enabledBorder: _guideFieldBorder,
                      focusedBorder: _guideFieldBorder.copyWith(
                        borderSide: const BorderSide(color: AquaColors.brand),
                      ),
                    ),
                  ),
                  onChanged: (value) => setState(() => search = value),
                ),
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                key: const ValueKey('guide-topics'),
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final label in topics.keys)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: SupportFilterChip(
                          label: label,
                          selected: topic == label,
                          onSelected: () => setState(() => topic = label),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              _GuideSection(
                'Farming guides',
                '${articles.length} ${articles.length == 1 ? 'article' : 'articles'}',
              ),
              const SizedBox(height: 10),
              for (final article in articles)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _GuideListCard(
                    key: ValueKey('guide-article-${article.id}'),
                    title: article.title,
                    subtitle: article.summary,
                    icon: switch (article.id) {
                      'pond-preparation' => Icons.waves_outlined,
                      'daily-water-checks' => Icons.water_drop_outlined,
                      'feed-tray-signals' => Icons.grain_outlined,
                      _ => Icons.health_and_safety_outlined,
                    },
                    onTap: () =>
                        context.push('/farmer/guide/article/${article.id}'),
                  ),
                ),
              if (articles.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('No matching articles.', style: _guideSecondary),
                ),
              const SizedBox(height: 14),
              const _GuideSection('Farm checklists', 'Published by your team'),
              const SizedBox(height: 10),
              ref
                  .watch(safetyEventsProvider)
                  .when(
                    loading: () => const LinearProgressIndicator(),
                    error: (_, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Checklists are unavailable right now.',
                          style: _guideSecondary,
                        ),
                        TextButton(
                          onPressed: () => ref.invalidate(safetyEventsProvider),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                    data: (events) {
                      // Published checklists have no topic metadata. Keep them
                      // available for every article topic, filtered by search only.
                      final visible = events
                          .where(
                            (event) =>
                                '${event.title} ${event.summary} ${event.dos.join(' ')} ${event.donts.join(' ')}'
                                    .toLowerCase()
                                    .contains(query),
                          )
                          .toList();
                      if (visible.isEmpty) {
                        return Text(
                          query.isEmpty
                              ? 'Published farm checklists will appear here.'
                              : 'No matching checklists.',
                          style: _guideSecondary,
                        );
                      }
                      return Material(
                        color: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                          side: const BorderSide(color: AquaColors.line),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (var i = 0; i < visible.length; i++) ...[
                              if (i > 0)
                                const Padding(
                                  padding: EdgeInsets.only(left: 48),
                                  child: Divider(
                                    height: 1,
                                    color: AquaColors.line,
                                  ),
                                ),
                              _GuideChecklistRow(
                                key: ValueKey(
                                  'guide-checklist-${visible[i].id}',
                                ),
                                event: visible[i],
                                onTap: () => context.push(
                                  '/farmer/events-safety/${visible[i].id}',
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

const _guideSecondary = SupportPageDesign.secondary;
const _guideFieldBorder = OutlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(8)),
  borderSide: BorderSide(color: AquaColors.line),
);

class _GuideSection extends StatelessWidget {
  const _GuideSection(this.title, this.meta);
  final String title, meta;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AquaColors.ink,
          ),
        ),
      ),
      const SizedBox(width: 8),
      Flexible(
        fit: FlexFit.tight,
        child: Text(
          meta,
          textAlign: TextAlign.end,
          style: _guideSecondary.copyWith(fontSize: 10),
        ),
      ),
    ],
  );
}

class _GuideListCard extends StatelessWidget {
  const _GuideListCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });
  final String title, subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: const BorderSide(color: AquaColors.line),
    ),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 85),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 38,
                decoration: BoxDecoration(
                  color: AquaColors.brandSoft.withValues(alpha: .65),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(icon, color: AquaColors.brand, size: 21),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: AquaColors.ink,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _guideSecondary.copyWith(fontSize: 11),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              const Icon(
                Icons.chevron_right,
                size: 19,
                color: AquaColors.muted,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _GuideChecklistRow extends StatelessWidget {
  const _GuideChecklistRow({
    super.key,
    required this.event,
    required this.onTap,
  });
  final SafetyEvent event;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(
        children: [
          const Icon(
            Icons.fact_check_outlined,
            size: 22,
            color: AquaColors.brand,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AquaColors.ink,
                  ),
                ),
                if (event.summary.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    event.summary,
                    style: _guideSecondary.copyWith(fontSize: 11),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 5),
          const Icon(Icons.chevron_right, size: 19, color: AquaColors.muted),
        ],
      ),
    ),
  );
}

class GuideArticleScreen extends StatelessWidget {
  const GuideArticleScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final article = guideArticles.where((item) => item.id == id).firstOrNull;
    return AquaPage(
      title: 'Guide article',
      eyebrow: 'Farm Guide',
      child: ColoredBox(
        color: Colors.white,
        child: article == null
            ? const Center(child: Text('Article unavailable.'))
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                children: [
                  Eyebrow(article.category),
                  const SizedBox(height: 8),
                  Text(
                    article.title,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    article.summary,
                    style: Theme.of(
                      context,
                    ).textTheme.bodyLarge?.copyWith(color: AquaColors.muted),
                  ),
                  const SizedBox(height: 24),
                  for (final section in article.sections) ...[
                    Text(
                      section.heading,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SelectableText(
                      section.body,
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.copyWith(height: 1.55),
                    ),
                    const SizedBox(height: 24),
                  ],
                  const Divider(color: AquaColors.line),
                  const SizedBox(height: 8),
                  Text('Source', style: Theme.of(context).textTheme.titleSmall),
                  TextButton.icon(
                    onPressed: () async {
                      try {
                        final opened = await launchUrl(
                          Uri.parse(article.sourceUrl),
                          mode: LaunchMode.externalApplication,
                        );
                        if (!opened && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Could not open source.'),
                            ),
                          );
                        }
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Could not open source.'),
                            ),
                          );
                        }
                      }
                    },
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(article.source),
                  ),
                  if (article.extraSource != null &&
                      article.extraSourceUrl != null)
                    TextButton.icon(
                      onPressed: () async {
                        try {
                          final opened = await launchUrl(
                            Uri.parse(article.extraSourceUrl!),
                            mode: LaunchMode.externalApplication,
                          );
                          if (!opened && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Could not open source.'),
                              ),
                            );
                          }
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Could not open source.'),
                              ),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: Text(article.extraSource!),
                    ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => context.push('/farmer/ask-expert/new'),
                    icon: const Icon(Icons.forum_outlined),
                    label: const Text('Ask Expert about this topic'),
                  ),
                ],
              ),
      ),
    );
  }
}

class SafetyEventScreen extends ConsumerWidget {
  const SafetyEventScreen({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) => AquaPage(
    title: 'Event checklist',
    eyebrow: 'Farm Guide',
    child: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        ref
            .watch(safetyEventsProvider)
            .when(
              loading: () => const LinearProgressIndicator(),
              error: (_, _) =>
                  _Retry(onRetry: () => ref.invalidate(safetyEventsProvider)),
              data: (events) {
                final event = events.where((e) => e.id == id).firstOrNull;
                if (event == null) {
                  return const EmptyState(
                    title: 'Event unavailable',
                    detail: 'This checklist may have been unpublished.',
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      event.title,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 10),
                    Text(event.summary),
                    const SizedBox(height: 24),
                    _Checklist(title: 'Do’s', items: event.dos, positive: true),
                    const SizedBox(height: 16),
                    _Checklist(
                      title: 'Don’ts',
                      items: event.donts,
                      positive: false,
                    ),
                    const SizedBox(height: 24),
                    OutlinedButton.icon(
                      onPressed: () => context.push('/farmer/ask-expert/new'),
                      icon: const Icon(Icons.forum_outlined),
                      label: const Text('Have a question? Ask Expert'),
                    ),
                  ],
                );
              },
            ),
      ],
    ),
  );
}

class _Checklist extends StatelessWidget {
  const _Checklist({
    required this.title,
    required this.items,
    required this.positive,
  });
  final String title;
  final List<String> items;
  final bool positive;
  @override
  Widget build(BuildContext context) {
    final color = positive ? AquaColors.success : AquaColors.danger;
    return Card(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AquaColors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  positive
                      ? Icons.check_circle_outline
                      : Icons.do_not_disturb_on_outlined,
                  color: color,
                ),
                const SizedBox(width: 10),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ],
            ),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text('Approved guidance has not been added yet.'),
              ),
            for (var i = 0; i < items.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${i + 1}.',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: SelectableText(items[i])),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Retry extends StatelessWidget {
  const _Retry({required this.onRetry});
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => EmptyState(
    title: 'Could not load this page',
    detail: 'Check your connection and try again.',
    action: OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
  );
}
