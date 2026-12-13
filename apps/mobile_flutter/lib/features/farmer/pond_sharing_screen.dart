import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/theme.dart';
import '../../core/data/pond_sharing_repository.dart';
import '../../core/models/models.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/page_navigation.dart';
import 'pond_page_design.dart';
import 'pond_history_tables.dart';
import 'pond_history_harvest.dart';
import 'shared_pond_design.dart';
import 'shared_pond_feed_records.dart';

String _sharingError(Object error) => switch (error) {
  FormatException() => error.message,
  PostgrestException() when error.code == '42501' =>
    'Only the pond owner can change viewing access.',
  _ => 'Could not load or update sharing. Please try again.',
};

class PondSharingScreen extends ConsumerStatefulWidget {
  const PondSharingScreen({super.key, required this.pondId});
  final String pondId;
  @override
  ConsumerState<PondSharingScreen> createState() => _PondSharingScreenState();
}

class _PondSharingScreenState extends ConsumerState<PondSharingScreen> {
  bool saving = false;
  String? error;
  Future<void> _save(bool shared) async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await ref
          .read(pondSharingRepositoryProvider)
          .setVisibility(widget.pondId, shared);
      if (!mounted) return;
      ref.invalidate(pondCycleSharingProvider(widget.pondId));
      // Discard any previously fetched view after changing access.
      ref.invalidate(sharedPondSearchProvider);
      ref.invalidate(sharedPondCycleProvider);
      await ref.read(pondCycleSharingProvider(widget.pondId).future);
    } catch (e) {
      if (mounted) setState(() => error = _sharingError(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(pondCycleSharingProvider(widget.pondId));
    return PondToolPage(
      title: 'Viewing access',
      child: settings.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EmptyState(
          title: 'Sharing unavailable',
          detail: _sharingError(e),
          action: TextButton(
            onPressed: () =>
                ref.invalidate(pondCycleSharingProvider(widget.pondId)),
            child: const Text('Retry'),
          ),
        ),
        data: (value) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Choose who can view this running cycle.',
              style: PondPageDesign.section,
            ),
            const SizedBox(height: 8),
            const Text(
              'Sharing includes farming records for this cycle. Costs, economics, contact details and Store inventory remain private. Viewers cannot add, edit or delete records.',
              style: PondPageDesign.secondary,
            ),
            const SizedBox(height: 18),
            if (value == null)
              const Text(
                'Sign in as the pond owner to share a running cycle.',
                style: PondPageDesign.secondary,
              )
            else ...[
              PondPageCard(
                child: Column(
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.lock_outline),
                      title: const Text('Private', style: PondPageDesign.label),
                      subtitle: const Text(
                        'Only your existing farm access applies.',
                        style: PondPageDesign.secondary,
                      ),
                      trailing: !value.shared
                          ? const Icon(
                              Icons.check_circle,
                              color: AquaColors.brand,
                            )
                          : null,
                      enabled: !saving,
                      onTap: () => _save(false),
                    ),
                    const Divider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.public),
                      title: const Text(
                        'Everyone on BlueTrace',
                        style: PondPageDesign.label,
                      ),
                      subtitle: const Text(
                        'Any signed-in user with the six-character ID can view.',
                        style: PondPageDesign.secondary,
                      ),
                      trailing: value.shared
                          ? const Icon(
                              Icons.check_circle,
                              color: AquaColors.brand,
                            )
                          : null,
                      enabled: !saving,
                      onTap: () => _save(true),
                    ),
                  ],
                ),
              ),
              if (value.code != null) ...[
                const SizedBox(height: 16),
                PondPageCard(
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text('Cycle ID', style: PondPageDesign.label),
                      ),
                      SelectableText(
                        value.code!,
                        style: PondPageDesign.section,
                      ),
                      IconButton(
                        tooltip: 'Copy cycle ID',
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: value.code!),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Cycle ID copied')),
                            );
                          }
                        },
                        icon: const Icon(Icons.copy, size: 18),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Making the cycle private stops access through this ID. Each new cycle starts private.',
                  style: PondPageDesign.secondary,
                ),
              ],
            ],
            const SizedBox(height: 18),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              enabled: false,
              leading: Icon(Icons.person_outline),
              title: Text('Selected users', style: PondPageDesign.label),
              subtitle: Text('Coming later', style: PondPageDesign.secondary),
              trailing: Icon(Icons.lock_clock_outlined),
            ),
            if (saving) const Center(child: CircularProgressIndicator()),
            if (error != null)
              Text(error!, style: const TextStyle(color: AquaColors.danger)),
          ],
        ),
      ),
    );
  }
}

/// This route never uses an owner repository or provides mutation actions.
class SharedPondScreen extends ConsumerStatefulWidget {
  const SharedPondScreen({super.key, required this.code});
  final String code;
  @override
  ConsumerState<SharedPondScreen> createState() => _SharedPondScreenState();
}

class _SharedPondScreenState extends ConsumerState<SharedPondScreen>
    with WidgetsBindingObserver {
  final scroll = ScrollController();
  int tab = 0;
  SharedPondRecord record = SharedPondRecord.feed;
  final _viewOffsets = <String, double>{};
  int _viewChange = 0;
  String get _viewKey => tab == 2 ? 'records-${record.name}' : 'tab-$tab';

  void _selectView({int? selectedTab, SharedPondRecord? selectedRecord}) {
    if ((selectedTab == null || selectedTab == tab) &&
        (selectedRecord == null || selectedRecord == record)) {
      return;
    }
    if (scroll.hasClients) _viewOffsets[_viewKey] = scroll.offset;
    setState(() {
      tab = selectedTab ?? tab;
      record = selectedRecord ?? record;
    });
    final nextOffset = _viewOffsets[_viewKey] ?? 0;
    final change = ++_viewChange;
    final code = widget.code;
    // Lay out a shorter view from its saved offset, rather than briefly using
    // a far-away Feed offset that could leave Insights outside the viewport.
    if (scroll.hasClients && nextOffset < scroll.offset) {
      scroll.jumpTo(nextOffset);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          change == _viewChange &&
          code == widget.code &&
          scroll.hasClients) {
        scroll.jumpTo(nextOffset.clamp(0.0, scroll.position.maxScrollExtent));
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Future<void> _refresh() async {
    final provider = sharedPondCycleProvider(widget.code);
    if (ref.read(provider).isLoading) return;
    try {
      ref.invalidate(provider);
      await ref.read(provider.future);
    } catch (_) {
      // The provider displays failed access checks without retaining old records.
    }
  }

  @override
  void didUpdateWidget(covariant SharedPondScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.code != widget.code) {
      tab = 0;
      record = SharedPondRecord.feed;
      _viewOffsets.clear();
      _viewChange++;
      if (scroll.hasClients) scroll.jumpTo(0);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  @override
  void dispose() {
    scroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(sharedPondCycleProvider(widget.code));
    // Never keep showing cached records after a failed access recheck.
    return Scaffold(
      appBar: AppBar(
        leading: pageBackButton(context),
        titleSpacing: 0,
        title: const Text(
          'Shared pond',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w400,
            color: AquaColors.ink,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh shared cycle',
            onPressed: result.isLoading ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: result.hasError
            ? EmptyState(
                title: 'Shared cycle unavailable',
                detail: _sharingError(result.error!),
                action: TextButton(
                  onPressed: _refresh,
                  child: const Text('Retry'),
                ),
              )
            : result.value != null
            ? _content(result.value!)
            : result.isLoading
            ? const Center(child: CircularProgressIndicator())
            : const EmptyState(
                title: 'Shared cycle unavailable',
                detail:
                    'Check the ID. The owner may have made this cycle private or closed it.',
              ),
      ),
    );
  }

  Widget _content(SharedPondCycle shared) {
    final pond = shared.pond;
    final history = shared.archive.history;
    final weeks = tab == 2 && record == SharedPondRecord.feed
        ? buildPondHistoryWeeks(history, [
            ...history.feedEntries.map((entry) => entry.date),
            ...history.feedDays.map((entry) => entry.date),
          ])
        : <PondHistoryWeek>[];
    String count(int value, String noun) =>
        '$value $noun${value == 1 ? '' : 's'}';
    final recordCount = switch (record) {
      SharedPondRecord.feed => count(weeks.length, 'week'),
      SharedPondRecord.treatments => count(
        history.applications.length,
        'record',
      ),
      SharedPondRecord.trays => count(history.trayChecks.length, 'record'),
      SharedPondRecord.sampling => count(history.counts.length, 'record'),
      SharedPondRecord.water => count(history.waterReports.length, 'report'),
      SharedPondRecord.microbiology => count(
        history.vibrioReports.length,
        'report',
      ),
      SharedPondRecord.harvests => count(
        history.harvestRecords.length,
        'record',
      ),
    };
    final totalFeedKg = shared.archive.totalFeedUsed;
    final totalFeedHeight = tab == 2
        ? SharedPondTotalFeed.heightFor(context, totalFeedKg)
        : 0.0;
    final filterHeight = tab == 2
        ? SharedPondTabsHeader.filterHeightFor(context, record, recordCount)
        : 0.0;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: CustomScrollView(
        key: PageStorageKey('shared-pond-${widget.code}'),
        controller: scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: SharedPondIdentity(pond: pond, code: shared.code),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: SharedPondTabsHeader(
              height:
                  SharedPondTabsHeader.heightFor(context) +
                  totalFeedHeight +
                  filterHeight,
              totalFeedKg: tab == 2 ? totalFeedKg : null,
              totalFeedHeight: totalFeedHeight,
              filterHeight: filterHeight,
              selected: tab,
              onChanged: (value) => _selectView(selectedTab: value),
              record: tab == 2 ? record : null,
              recordCount: recordCount,
              onRecordChanged: (value) => _selectView(selectedRecord: value),
            ),
          ),
          if (tab == 2 && record == SharedPondRecord.feed)
            SharedPondFeedRecords(
              key: ValueKey('shared-feed-${shared.code}'),
              history: history,
              code: shared.code,
              weeks: weeks,
            )
          else
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 21, 20, 28),
                child: switch (tab) {
                  1 => _SharedInsights(data: shared.viewerInsights),
                  2 => switch (record) {
                    SharedPondRecord.feed => const SizedBox.shrink(),
                    SharedPondRecord.treatments => PondTreatmentWeeklyTables(
                      history: history,
                    ),
                    SharedPondRecord.trays => PondTrayWeeklyTables(
                      history: history,
                      trayCount: pond.checkTrayCount,
                      viewStorageId: 'shared-${shared.code}',
                    ),
                    SharedPondRecord.sampling => PondSamplingTable(
                      history: history,
                    ),
                    SharedPondRecord.water => PondWaterMatrix(history: history),
                    SharedPondRecord.microbiology => PondMicrobiologyMatrix(
                      history: history,
                    ),
                    SharedPondRecord.harvests => PondHarvestRecords(
                      history: history,
                    ),
                  },
                  _ => _SharedOverview(shared: shared),
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _SharedOverview extends StatelessWidget {
  const _SharedOverview({required this.shared});
  final SharedPondCycle shared;

  @override
  Widget build(BuildContext context) {
    final pond = shared.pond;
    final total =
        (shared.cycleData['total_seed'] as num?)?.toInt() ??
        pond.purchasedPl + pond.bonusPl;
    final area = pond.areaSquareMeters;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SharedPondFeedSummary(
          todayKg: pond.todayFeedKg,
          totalKg: shared.archive.totalFeedUsed,
        ),
        const SizedBox(height: 23),
        const Text('Cycle details', style: SharedPondDesign.section),
        const SizedBox(height: 13),
        SharedPondFacts(
          rows: [
            ('Species', pond.species == Species.tiger ? 'Tiger' : 'Vannamei'),
            (
              'Stocked on',
              SharedPondDesign.date(shared.cycleData['stocking_date']),
            ),
            ('Stocked PL', SharedPondDesign.number(total, decimals: 0)),
            (
              'Pond area',
              area == null
                  ? '—'
                  : '${(area / 4046.8564224).toStringAsFixed(2)} acre',
            ),
            (
              'Stocking density',
              area == null || area <= 0
                  ? '—'
                  : '${(total / area).toStringAsFixed(1)} PL/m²',
            ),
            ('Check trays', '${pond.checkTrayCount}'),
          ],
        ),
        const SharedPondFooter(),
      ],
    );
  }
}

class _SharedInsights extends StatelessWidget {
  const _SharedInsights({required this.data});
  final Map<String, dynamic>? data;

  String value(String key, {String unit = '', int decimals = 1}) {
    final number = data?[key];
    return number is num && number.isFinite
        ? '${SharedPondDesign.number(number, decimals: decimals)}$unit'
        : '—';
  }

  String? get waitingMessage => switch (data?['waiting_for']) {
    'COUNT' =>
      'The owner needs to add a sampling record for a count-based estimate.',
    'FEED' =>
      'No feed was recorded today or yesterday. Available sampling data is shown below.',
    'HISTORICAL_FEED' =>
      'This sampling record is more than 5 days old. Feed for its estimate date is not available.',
    'GROWTH_MODEL' =>
      'A density estimate needs a supported species, pond area and stocking density.',
    'FEED_RULE' =>
      'A matching feed rule is needed to estimate biomass. Available sampling data is shown below.',
    'STOCK' =>
      'Complete stocking and transfer details are needed to estimate the available population.',
    _ => null,
  };

  @override
  Widget build(BuildContext context) => data == null
      ? const EmptyState(
          title: 'No current insights',
          detail:
              'The shared records do not contain enough cycle information to calculate an estimate yet.',
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Growth at a glance', style: SharedPondDesign.section),
            const SizedBox(height: 6),
            Text(
              'Estimate basis · ${SharedPondDesign.date(data?['estimate_basis_date'])}',
              style: SharedPondDesign.small,
            ),
            if (waitingMessage != null) ...[
              const SizedBox(height: 12),
              Text(waitingMessage!, style: SharedPondDesign.body),
            ],
            const SizedBox(height: 16),
            SharedPondMetrics(
              first: (
                'Average body weight',
                value('average_body_weight_g'),
                'g',
              ),
              second: (
                'Estimated biomass',
                value('estimated_biomass_kg'),
                'kg',
              ),
            ),
            const SizedBox(height: 20),
            SharedPondFacts(
              rows: [
                (
                  'Estimated population',
                  value('estimated_population', decimals: 0),
                ),
                (
                  'Estimated survival',
                  value('estimated_survival_percent', unit: '%'),
                ),
                (
                  'Daily growth',
                  value('daily_growth_g', unit: ' g', decimals: 2),
                ),
                (
                  'Weekly growth',
                  value('weekly_growth_g', unit: ' g', decimals: 2),
                ),
                (
                  'FCR',
                  data?['fcr'] is num && (data!['fcr'] as num).isFinite
                      ? (data!['fcr'] as num).toStringAsFixed(2)
                      : '—',
                ),
                (
                  'Count sampled on',
                  SharedPondDesign.date(data?['count_sample_date']),
                ),
              ],
            ),
            const SizedBox(height: 15),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: SharedPondDesign.tonal,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 16,
                    color: Color(0xFF355D66),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      data?['estimate_source'] == 'shared_records'
                          ? 'Estimates based on the owner’s shared farming records.'
                          : 'Estimates based on the owner’s saved farming records.',
                      style: SharedPondDesign.small.copyWith(
                        color: const Color(0xFF355D66),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SharedPondFooter(),
          ],
        );
}
