import '../../core/widgets/session_draft.dart';
import 'quick_cycle_screen.dart';
import '../../core/widgets/aqua_dropdown.dart';
import '../../core/domain/tray_observation.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../app/theme.dart';
import '../../core/config/app_config.dart';
import '../../core/data/app_repository.dart';
import '../../core/data/pond_overview_repository.dart';
import '../../core/data/pond_organization_repository.dart';
import '../../core/data/pond_list_preferences.dart';
import '../../core/data/ponds_provider.dart';
import '../../core/data/pond_sharing_repository.dart';
import '../../core/data/running_pond_cycle_provider.dart';
import '../../core/data/farmer_dashboard_repository.dart';
import '../../core/data/seed_repository.dart';
import '../../core/domain/calculations.dart';
import '../../core/domain/blind_feed.dart';
import '../../core/domain/count_protocol.dart';
import '../../core/domain/feed_rules.dart';
import '../../core/domain/pond_weight.dart';
import '../../core/domain/pond_economics.dart';
import '../../core/domain/pond_organization.dart';
import '../../core/domain/pond_list_sort.dart';
import '../../core/models/models.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/page_navigation.dart';
import '../../core/widgets/role_nav.dart';
import 'compact_record_controls.dart';
import 'compact_farmer_home.dart';
import 'create_pond_block_screen.dart';
import 'pond_block_success_dialog.dart';
import 'pond_page_design.dart';
import 'pond_list_controls.dart';
import 'pond_overview_content.dart';
import 'pond_edit_screen.dart';
import 'pond_sharing_screen.dart';
import '../../core/widgets/form_control_design.dart';

export 'add_pond_screen.dart';
export '../../core/data/ponds_provider.dart' show pondsProvider;

final activityProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).activity(),
);
final buyersProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).buyers(),
);
final hatcheriesProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).hatcheries(),
);
final farmerDealsProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).farmerDeals(),
);
final seedAgreementsProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).seedAgreements(),
);
final feedProductsProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(appRepositoryProvider).feedProducts(),
);
final applicationCatalogProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(appRepositoryProvider).applicationCatalog(),
);
final farmerHarvestsProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).harvests(),
);
final pondInsightsProvider = FutureProvider.autoDispose
    .family<PondInsightsData, String>((ref, pondId) async {
      final repository = ref.watch(appRepositoryProvider);
      // Refresh after crop, DOC, density or population changes as well as
      // direct record edits. Both pond pages consume this same result.
      await ref.watch(pondsProvider.future);
      return repository.pondInsights(pondId);
    });
final farmerIdentityProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).farmerIdentity(),
);
final pondHistoryProvider = FutureProvider.autoDispose
    .family<PondHistory, String>(
      (ref, pondId) => ref
          .watch(appRepositoryProvider)
          .pondHistory(pondId)
          .timeout(const Duration(seconds: 30)),
      retry: (_, _) => null,
    );
final farmOverviewProvider = FutureProvider.autoDispose((ref) async {
  final repository = ref.watch(appRepositoryProvider);
  final dashboard = ref.watch(farmerDashboardRepositoryProvider);
  final ponds = await ref.watch(pondsProvider.future);
  return dashboard.overview(ponds, repository);
}, retry: (count, error) => null);

class FarmerHomeScreen extends ConsumerWidget {
  const FarmerHomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final identity = ref.watch(farmerIdentityProvider);
    final overview = ref.watch(farmOverviewProvider);
    return CompactFarmerHome(
      identity: identity.asData?.value,
      totals: overview.asData?.value,
      loading: overview.isLoading,
      failed: overview.hasError,
      onRetry: () {
        ref.invalidate(pondsProvider);
        ref.invalidate(farmOverviewProvider);
      },
      onRefresh: () async {
        ref.invalidate(pondsProvider);
        ref.invalidate(farmOverviewProvider);
        ref.invalidate(farmerIdentityProvider);
        await ref.read(farmOverviewProvider.future);
      },
    );
  }
}

class FarmerPondsScreen extends ConsumerStatefulWidget {
  const FarmerPondsScreen({
    super.key,
    this.insightsOnly = false,
    this.historyOnly = false,
  }) : blockId = null,
       blockName = null;
  const FarmerPondsScreen.block({
    super.key,
    required this.blockId,
    this.blockName,
    this.historyOnly = false,
  }) : insightsOnly = false;

  final String? blockId, blockName;
  final bool insightsOnly, historyOnly;
  @override
  ConsumerState<FarmerPondsScreen> createState() => _FarmerPondsScreenState();
}

enum _PondListFilter { all, blocks, running, preparation, ready, starred }

enum _PondListAction { addPond, createBlock, editBlock }

String _pondFilterLabel(_PondListFilter filter) => switch (filter) {
  _PondListFilter.all => 'All ponds',
  _PondListFilter.blocks => 'Blocks',
  _PondListFilter.running => 'Running',
  _PondListFilter.preparation => 'Preparation',
  _PondListFilter.ready => 'Ready',
  _PondListFilter.starred => 'Starred',
};

bool _pondRunning(PondSummary pond) => pond.isStocked && !pond.cycleClosed;

const _pondSmall = TextStyle(
  fontFamily: 'Noto Sans',
  fontSize: 11,
  height: 1.4,
  color: AquaColors.muted,
  fontWeight: FontWeight.w400,
);

class _FarmerPondsScreenState extends ConsumerState<FarmerPondsScreen>
    with SingleTickerProviderStateMixin, SessionDraftMixin<FarmerPondsScreen> {
  @override
  String get sessionDraftKey =>
      'pond/list/${widget.blockId}/${widget.historyOnly}/${widget.insightsOnly}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'searchController': searchController,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String>(
      'search',
      () => search,
      (value) => search = value,
    ),
    SessionDraftValue<String>(
      'sharedSearch',
      () => sharedSearch,
      (value) => sharedSearch = value,
    ),
  ];

  static const _unassignedBlockId = 'unassigned';
  List<_PondListFilter> _primaryViews = [
    _PondListFilter.running,
    _PondListFilter.ready,
    _PondListFilter.all,
  ];
  bool _primaryDataKnown = false;
  List<_PondListFilter>? _restoredPrimaryViews;

  void _syncPrimaryViews(List<PondSummary> ponds) {
    final preparing = ponds.any((pond) => pond.isPreparing);
    final ready = ponds.any((pond) => !_pondRunning(pond) && !pond.isPreparing);
    final next = [
      _PondListFilter.running,
      preparing ? _PondListFilter.preparation : _PondListFilter.ready,
      preparing && ready ? _PondListFilter.ready : _PondListFilter.all,
    ];
    if (_primaryDataKnown &&
        _restoredPrimaryViews == null &&
        next.every((value) => _primaryViews[next.indexOf(value)] == value)) {
      return;
    }
    final previous = _restoredPrimaryViews ?? _primaryViews;
    final index = next.indexOf(filter);
    if (index >= 0) {
      _activeTab = index;
    } else if (previous.contains(filter)) {
      // A default view that disappears follows its physical slot. Explicit
      // filtered views (for example Starred or All) retain their chosen slot.
      filter = next[_activeTab];
    }
    _primaryViews = next;
    _primaryDataKnown = true;
    _restoredPrimaryViews = null;
  }

  String get _primaryLayout => _primaryViews.map((view) => view.name).join(',');
  bool get _unifiedPonds =>
      !widget.historyOnly && !widget.insightsOnly && widget.blockId == null;
  int _activeTab = 0;
  String? _filterBlockId;
  static const _blockViews = [
    _PondListFilter.all,
    _PondListFilter.running,
    _PondListFilter.preparation,
    _PondListFilter.ready,
  ];
  TabController? _blockTabs;
  final searchController = TextEditingController();
  final savingStars = <String>{};
  String search = '';
  String sharedSearch = '';
  Timer? searchDebounce;
  bool openingBlock = false;
  bool _filterLoaded = false;
  int _filterRevision = 0;
  int _sortRevision = 0;
  bool _sortSelected = false;
  PondListSort sort = PondListSort.doc;
  late final _listPreferences = ref.read(
    widget.historyOnly
        ? pondHistoryListPreferencesProvider
        : pondListPreferencesProvider,
  );
  _PondListFilter filter = _PondListFilter.all;

  @override
  void initState() {
    super.initState();
    if (_unifiedPonds) filter = _PondListFilter.running;
    if (widget.blockId != null) {
      _blockTabs = TabController(length: _blockViews.length, vsync: this)
        ..addListener(_blockTabChanged);
    }
    if (!widget.insightsOnly) {
      unawaited(_restoreFilter());
    }
  }

  Future<void> _restoreFilter() async {
    final revision = _filterRevision;
    final sortRevision = _sortRevision;
    String? saved;
    String? savedSort;
    int? savedSlot;
    String? savedBlock;
    String? savedLayout;
    try {
      saved = await _listPreferences.loadFilter();
      if (_unifiedPonds) {
        savedSlot = await _listPreferences.loadTabSlot();
        savedBlock = await _listPreferences.loadBlock();
        savedLayout = await _listPreferences.loadPrimaryLayout();
      }
    } catch (_) {
      // A missing local preference must not prevent opening the pond list.
    }
    if (!widget.historyOnly) {
      try {
        savedSort = await _listPreferences.loadSort();
      } catch (_) {
        // Sorting still works when local storage is unavailable.
      }
    }
    if (!mounted) return;
    setState(() {
      if (_filterRevision == revision && widget.blockId == null) {
        filter =
            _PondListFilter.values
                .where((value) => value.name == saved)
                .firstOrNull ??
            (_unifiedPonds ? _PondListFilter.running : _PondListFilter.all);
        if (_unifiedPonds) {
          // Preferences from 1.7.87 used the fixed Running/Preparation/All row.
          final previous = (savedLayout ?? 'running,preparation,all')
              .split(',')
              .map((name) => _PondListFilter.values.byName(name))
              .toList();
          _restoredPrimaryViews = previous;
          final primaryIndex = previous.indexOf(filter);
          _activeTab = primaryIndex < 0 ? savedSlot ?? 0 : primaryIndex;
          _filterBlockId = filter == _PondListFilter.blocks ? savedBlock : null;
          final ponds = ref.read(pondsProvider).asData?.value;
          if (ponds != null) _syncPrimaryViews(ponds);
        }
      }
      if (_sortRevision == sortRevision && !widget.historyOnly) {
        final restoredSort = PondListSort.values
            .where((value) => value.name == savedSort)
            .firstOrNull;
        sort = restoredSort ?? PondListSort.doc;
        _sortSelected = restoredSort != null;
      }
      _filterLoaded = true;
    });
  }

  Future<void> _selectSort(PondListSort value) async {
    setState(() {
      sort = value;
      _sortSelected = true;
      _sortRevision++;
    });
    try {
      await _listPreferences.saveSort(value.name);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not remember this sort order. Please select it again.',
          ),
        ),
      );
    }
  }

  List<PondSummary> _sortedPonds(Iterable<PondSummary> ponds) =>
      ponds.toList()..sort((a, b) => comparePondsForList(a, b, sort));

  Widget _sortControl() => AquaDropdownButton<PondListSort>(
    key: const ValueKey('pond-list-sort'),
    value: _sortSelected ? sort : null,
    hint: const Text('Sort By'),
    menuMinWidth: 160,
    style: CompactRecordControls.value.copyWith(fontSize: 13),
    selectedItemBuilder: (_) => [
      for (final value in PondListSort.values)
        Text(pondListSortLabel(value), maxLines: 3),
    ],
    items: [
      for (final value in PondListSort.values)
        DropdownMenuItem(
          value: value,
          child: Text(
            pondListSortLabel(value),
            key: ValueKey('pond-sort-${value.name}'),
          ),
        ),
    ],
    onChanged: (value) {
      if (value != null) unawaited(_selectSort(value));
    },
  );

  Future<void> _selectFilter(_PondListFilter value) async {
    setState(() {
      filter = value;
      if (_unifiedPonds) {
        final index = _primaryViews.indexOf(value);
        if (index >= 0) _activeTab = index;
        _filterBlockId = null;
      }
      _filterRevision++;
    });
    try {
      await Future.wait([
        _listPreferences.saveFilter(value.name),
        if (_unifiedPonds) ...[
          _listPreferences.saveTabSlot(_activeTab),
          _listPreferences.saveBlock(_filterBlockId),
          _listPreferences.savePrimaryLayout(_primaryLayout),
        ],
      ]);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not remember this filter. Please select it again.',
          ),
        ),
      );
    }
  }

  void _blockTabChanged() {
    final next = _blockViews[_blockTabs!.index];
    if (filter != next) setState(() => filter = next);
  }

  @override
  void dispose() {
    _blockTabs?.dispose();
    searchDebounce?.cancel();
    searchController.dispose();
    super.dispose();
  }

  void _search(String value) {
    searchDebounce?.cancel();
    final query = value.trim().toLowerCase();
    setState(() {
      search = query;
      sharedSearch = '';
    });
    if (widget.blockId == null &&
        !widget.insightsOnly &&
        !widget.historyOnly &&
        isPondShareCode(query)) {
      searchDebounce = Timer(const Duration(milliseconds: 500), () {
        if (mounted) setState(() => sharedSearch = query);
      });
    }
  }

  Future<void> _createBlock() async {
    if (openingBlock) return;
    setState(() => openingBlock = true);
    try {
      final ponds = await ref.read(pondsProvider.future);
      final organization = await ref.read(pondOrganizationProvider.future);
      if (!mounted) return;
      final created = await openCreatePondBlockPage(
        context,
        ponds: ponds,
        blocks: organization.blocks,
        onCreate: (name, pondIds) async {
          await ref
              .read(pondOrganizationRepositoryProvider)
              .createBlock(name: name, pondIds: pondIds);
          ref.invalidate(pondOrganizationProvider);
        },
      );
      if (created == true && mounted) {
        await showPondBlockSuccessDialog(context, edited: false);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not load ponds and blocks. Try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => openingBlock = false);
    }
  }

  Future<void> _toggleStar({String? pondId, String? sharedCode}) async {
    final organization = ref.read(pondOrganizationProvider).asData?.value;
    final target = sharedCode ?? pondId!;
    if (organization == null || savingStars.contains(target)) return;
    final starred = sharedCode == null
        ? organization.starredPondIds.contains(pondId)
        : organization.starredSharedCodes.contains(sharedCode);
    setState(() => savingStars.add(target));
    try {
      await ref
          .read(pondOrganizationRepositoryProvider)
          .setStarred(
            pondId: pondId,
            sharedCode: sharedCode,
            starred: !starred,
          );
      if (!mounted) return;
      ref.invalidate(pondOrganizationProvider);
      await ref.read(pondOrganizationProvider.future);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is FormatException
                ? error.message
                : 'Could not update your starred ponds. Try again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => savingStars.remove(target));
    }
  }

  Widget _card(
    PondSummary pond,
    PondOrganization? organization, {
    String? sharedCode,
  }) {
    if (widget.historyOnly) {
      final block = organization?.blocks
          .where((block) => block.pondIds.contains(pond.id))
          .firstOrNull;
      return _PondHistoryCard(pond: pond, blockName: block?.name);
    }
    final target = sharedCode ?? pond.id;
    return _PondCard(
      pond,
      sharedCode: sharedCode,
      starred: sharedCode == null
          ? organization?.starredPondIds.contains(pond.id) ?? false
          : organization?.starredSharedCodes.contains(sharedCode) ?? false,
      starSaving: savingStars.contains(target),
      onStar: organization == null || savingStars.contains(target)
          ? null
          : () => _toggleStar(
              pondId: sharedCode == null ? pond.id : null,
              sharedCode: sharedCode,
            ),
    );
  }

  Widget _sharedResult(PondOrganization? organization) {
    if (sharedSearch != search) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(),
        ),
      );
    }
    return ref
        .watch(sharedPondSearchProvider(sharedSearch))
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => EmptyState(
            title: 'Could not search shared cycles',
            detail: error is FormatException
                ? error.message
                : 'Check your connection and try again.',
            action: TextButton(
              onPressed: () =>
                  ref.invalidate(sharedPondSearchProvider(sharedSearch)),
              child: const Text('Retry'),
            ),
          ),
          data: (shared) => shared == null
              ? const EmptyState(
                  title: 'No shared cycle found',
                  detail:
                      'Check the six-character ID. The cycle must be running and shared by its owner.',
                )
              : _card(shared.pond, organization, sharedCode: shared.code),
        );
  }

  Widget _organizationError() => EmptyState(
    title: widget.historyOnly
        ? 'Could not load blocks'
        : 'Could not load blocks and stars',
    detail: 'Check your connection and try again.',
    action: TextButton(
      onPressed: () => ref.invalidate(pondOrganizationProvider),
      child: const Text('Retry'),
    ),
  );

  List<Widget> _pondGroups(
    List<PondSummary> ponds,
    Map<String, String> farmNames,
    PondOrganization? organization,
  ) {
    if (!widget.historyOnly && !widget.insightsOnly) {
      return [
        for (final pond in _sortedPonds(ponds)) ...[
          _card(pond, organization),
          const SizedBox(height: 10),
        ],
      ];
    }
    final groups = <({String farmId, bool running}), List<PondSummary>>{};
    // Keep running ponds ahead of ready ponds, with farms separate per status.
    for (final pond in [
      ...ponds.where(_pondRunning),
      ...ponds.where((pond) => !_pondRunning(pond)),
    ]) {
      groups
          .putIfAbsent((
            farmId: pond.farmId ?? '',
            running: _pondRunning(pond),
          ), () => [])
          .add(pond);
    }
    return [
      for (final group in groups.entries) ...[
        if (widget.insightsOnly) ...[
          Row(
            children: [
              const Icon(
                Icons.location_on_outlined,
                size: 15,
                color: AquaColors.brand,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  farmNames[group.key.farmId] ?? 'Your farm',
                  style: CompactRecordControls.label.copyWith(
                    color: AquaColors.brandStrong,
                  ),
                ),
              ),
              if (widget.insightsOnly)
                Text(_pondCount(group.value.length), style: _pondSmall),
            ],
          ),
          const SizedBox(height: 10),
        ],
        for (final pond in group.value) ...[
          if (widget.insightsOnly)
            _PondInsightsChoice(pond)
          else
            _card(pond, organization),
          const SizedBox(height: 10),
        ],
        if (widget.insightsOnly) const SizedBox(height: 8),
      ],
    ];
  }

  PondBlock _unassignedBlock(
    List<PondSummary> ponds,
    PondOrganization organization,
  ) {
    final assigned = organization.blocks
        .expand((block) => block.pondIds)
        .toSet();
    return PondBlock(
      id: _unassignedBlockId,
      name: 'Unassigned',
      pondIds: ponds
          .where((pond) => !assigned.contains(pond.id))
          .map((pond) => pond.id)
          .toSet(),
    );
  }

  List<PondBlock> _displayBlocks(
    List<PondSummary> ponds,
    PondOrganization organization,
  ) {
    final unassigned = _unassignedBlock(ponds, organization);
    return [
      ...organization.blocks.where(
        (block) =>
            (!_unifiedPonds ||
                ponds.any((p) => block.pondIds.contains(p.id))) &&
            _blockMatchesSearch(block, ponds),
      ),
      if (!widget.historyOnly &&
          organization.blocks.isNotEmpty &&
          unassigned.pondIds.isNotEmpty &&
          _blockMatchesSearch(unassigned, ponds))
        unassigned,
    ];
  }

  Widget _blocks(
    List<PondSummary> ponds,
    AsyncValue<PondOrganization> organization,
  ) => organization.when(
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (_, _) => _organizationError(),
    data: (saved) {
      final blocks = _displayBlocks(ponds, saved);
      if (blocks.isEmpty) {
        return EmptyState(
          title: search.isEmpty ? 'No blocks yet' : 'No matching blocks',
          detail: search.isEmpty
              ? widget.historyOnly
                    ? 'Blocks created in Your Ponds will appear here.'
                    : 'Group your ponds into blocks to keep your farm organized.'
              : 'Try another block or pond name.',
          action: search.isEmpty && !widget.historyOnly
              ? FilledButton.icon(
                  onPressed: _createBlock,
                  icon: const Icon(Icons.add),
                  label: const Text('Create Block'),
                )
              : null,
        );
      }
      return Column(
        children: [
          for (final block in blocks) ...[
            Material(
              key: ValueKey('pond-block-${block.id}'),
              clipBehavior: Clip.antiAlias,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: AquaColors.line),
              ),
              child: ListTile(
                onTap: () => context.push(
                  widget.historyOnly
                      ? '/farmer/pond-history/blocks/${Uri.encodeComponent(block.id)}'
                      : '/farmer/blocks/${Uri.encodeComponent(block.id)}',
                  extra: block.name,
                ),
                leading: const Icon(
                  Icons.grid_view_outlined,
                  color: AquaColors.brand,
                ),
                title: Text(block.name, style: CompactRecordControls.label),
                subtitle: Text(
                  _pondCount(
                    ponds.where((p) => block.pondIds.contains(p.id)).length,
                  ),
                  style: _pondSmall,
                ),
                trailing: const Icon(Icons.chevron_right),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
      );
    },
  );

  Widget _unavailableSharedStar(String code, {bool failed = false}) =>
      Container(
        key: ValueKey('starred-shared-unavailable-$code'),
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AquaColors.line),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ID $code', style: CompactRecordControls.label),
                  const SizedBox(height: 4),
                  Text(
                    failed
                        ? 'Could not load this public pond.'
                        : 'This cycle is no longer public or running.',
                    style: _pondSmall,
                  ),
                  if (failed)
                    TextButton(
                      onPressed: () =>
                          ref.invalidate(starredSharedPondProvider(code)),
                      child: const Text('Retry'),
                    ),
                ],
              ),
            ),
            IconButton(
              key: ValueKey('pond-star-$code'),
              tooltip: 'Unstar pond',
              onPressed: savingStars.contains(code)
                  ? null
                  : () => _toggleStar(sharedCode: code),
              icon: const Icon(Icons.star_rounded, color: AquaColors.brand),
            ),
          ],
        ),
      );

  Widget _starred(
    List<PondSummary> ponds,
    Map<String, String> farmNames,
    AsyncValue<PondOrganization> organization, {
    required bool ownPondsLoading,
    required bool ownPondsFailed,
  }) => organization.when(
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (_, _) => _organizationError(),
    data: (saved) {
      final own = ponds.where((p) => _pondMatchesFilter(p, saved)).toList();
      // Resolve bookmarks only in Starred and recheck public access each time.
      final shared = {
        for (final code in saved.starredSharedCodes)
          code: ref.watch(starredSharedPondProvider(code)),
      };
      final matches =
          shared.entries
              .where(
                (entry) => _sharedStarMatchesSearch(entry.key, entry.value),
              )
              .toList()
            ..sort((a, b) {
              final left = a.value.asData?.value?.pond,
                  right = b.value.asData?.value?.pond;
              if (left != null && right != null) {
                return comparePondsForList(left, right, sort);
              }
              if (left != null) return -1;
              if (right != null) return 1;
              return a.key.compareTo(b.key);
            });
      if (own.isEmpty &&
          matches.isEmpty &&
          !ownPondsLoading &&
          !ownPondsFailed) {
        return EmptyState(
          title: search.isEmpty
              ? 'No starred ponds yet'
              : 'No matching starred ponds',
          detail: search.isEmpty
              ? 'Tap the star on your ponds or find a public pond by its shared cycle ID.'
              : 'Try another pond name or shared cycle ID.',
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ownPondsLoading)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (ownPondsFailed)
            EmptyState(
              title: 'Could not load your ponds',
              detail: 'Check your connection and try again.',
              action: TextButton(
                onPressed: () => ref.invalidate(pondsProvider),
                child: const Text('Retry'),
              ),
            ),
          ..._pondGroups(own, farmNames, saved),
          if (matches.isNotEmpty) ...[
            Text(
              'Public ponds',
              style: CompactRecordControls.label.copyWith(
                color: AquaColors.brandStrong,
              ),
            ),
            const SizedBox(height: 10),
            for (final entry in matches) ...[
              entry.value.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) =>
                    _unavailableSharedStar(entry.key, failed: true),
                data: (shared) => shared == null
                    ? _unavailableSharedStar(entry.key)
                    : _card(shared.pond, saved, sharedCode: entry.key),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ],
      );
    },
  );

  String _pondCount(int count) => '$count ${count == 1 ? 'pond' : 'ponds'}';

  bool _pondMatchesFilter(
    PondSummary pond,
    PondOrganization? organization, {
    _PondListFilter? view,
  }) {
    if (!pond.name.toLowerCase().contains(search)) return false;
    if (widget.insightsOnly) return _pondRunning(pond);
    return switch (view ?? filter) {
      _PondListFilter.running => _pondRunning(pond),
      _PondListFilter.preparation => pond.isPreparing,
      _PondListFilter.ready => !_pondRunning(pond) && !pond.isPreparing,
      _PondListFilter.starred =>
        organization?.starredPondIds.contains(pond.id) ?? false,
      _PondListFilter.blocks when _unifiedPonds && _filterBlockId != null =>
        organization?.blocks
                .where((b) => b.id == _filterBlockId)
                .firstOrNull
                ?.pondIds
                .contains(pond.id) ??
            false,
      _ => true,
    };
  }

  bool _blockMatchesSearch(PondBlock block, List<PondSummary> ponds) =>
      block.name.toLowerCase().contains(search) ||
      ponds.any(
        (pond) =>
            block.pondIds.contains(pond.id) &&
            pond.name.toLowerCase().contains(search),
      );

  bool _sharedStarMatchesSearch(
    String code,
    AsyncValue<SharedPondCycle?> shared,
  ) =>
      search.isEmpty ||
      code.contains(search) ||
      shared.isLoading ||
      (shared.asData?.value?.pond.name.toLowerCase().contains(search) ?? false);

  List<PondBlock> _populatedBlocks(
    List<PondSummary>? ponds,
    PondOrganization? saved,
  ) =>
      saved?.blocks
          .where((b) => ponds?.any((p) => b.pondIds.contains(p.id)) ?? false)
          .toList() ??
      [];

  PondBlock? _selectedFilterBlock(
    List<PondSummary>? ponds,
    PondOrganization? saved,
  ) => _populatedBlocks(
    ponds,
    saved,
  ).where((b) => b.id == _filterBlockId).firstOrNull;

  String _unifiedViewName(
    _PondListFilter view,
    List<PondSummary>? ponds,
    PondOrganization? saved,
  ) => switch (view) {
    _PondListFilter.all => 'All Ponds',
    _PondListFilter.preparation => 'Pond Preparation',
    _PondListFilter.blocks =>
      _selectedFilterBlock(ponds, saved)?.name ?? 'Blocks',
    _ => _pondFilterLabel(view),
  };

  int? _unifiedViewCount(
    _PondListFilter view,
    List<PondSummary>? ponds,
    PondOrganization? saved, {
    bool searchingPublic = false,
  }) {
    if (searchingPublic) {
      if (sharedSearch != search) return null;
      final shared = ref.watch(sharedPondSearchProvider(sharedSearch));
      return shared.asData == null
          ? null
          : shared.asData!.value == null
          ? 0
          : 1;
    }
    if (view == _PondListFilter.blocks &&
        _selectedFilterBlock(ponds, saved) == null) {
      return ponds == null || saved == null
          ? null
          : _displayBlocks(ponds, saved).length;
    }
    if (view == _PondListFilter.starred) {
      if (saved == null) return null;
      final shared = {
        for (final code in saved.starredSharedCodes)
          code: ref.watch(starredSharedPondProvider(code)),
      };
      if ((ponds == null && saved.starredPondIds.isNotEmpty) ||
          shared.values.any((v) => v.isLoading)) {
        return null;
      }
      return (ponds ?? <PondSummary>[])
              .where((p) => _pondMatchesFilter(p, saved, view: view))
              .length +
          shared.entries
              .where(
                (e) =>
                    e.value.asData?.value != null &&
                    _sharedStarMatchesSearch(e.key, e.value),
              )
              .length;
    }
    return ponds?.where((p) => _pondMatchesFilter(p, saved, view: view)).length;
  }

  Future<void> _openUnifiedFilter(
    List<PondSummary>? ponds,
    PondOrganization? saved,
  ) async {
    final blocks = _populatedBlocks(ponds, saved);
    final result = await showPondListFilterSheet<_PondListFilter>(
      context: context,
      currentName: _unifiedViewName(filter, ponds, saved),
      initial: PondFilterSelection(
        filter,
        sort,
        _selectedFilterBlock(ponds, saved)?.id,
      ),
      primaryView: _primaryViews[_activeTab],
      blocksView: _PondListFilter.blocks,
      choices: [
        for (final entry in [
          (_PondListFilter.starred, Icons.star_outline),
          for (final view in [
            _PondListFilter.all,
            _PondListFilter.preparation,
            _PondListFilter.ready,
          ])
            if (!_primaryViews.contains(view) ||
                (!_primaryViews.contains(filter) &&
                    view == _primaryViews[_activeTab]))
              (
                view,
                switch (view) {
                  _PondListFilter.all => Icons.water_outlined,
                  _PondListFilter.preparation => Icons.construction_outlined,
                  _ => Icons.check_circle_outline,
                },
              ),
          if (blocks.isNotEmpty)
            (_PondListFilter.blocks, Icons.grid_view_outlined),
        ])
          PondFilterChoice(
            entry.$1,
            entry.$1.name,
            entry.$1 == _PondListFilter.blocks
                ? 'Blocks'
                : _unifiedViewName(entry.$1, ponds, saved),
            entry.$2,
            entry.$1 == _PondListFilter.blocks
                ? '${blocks.length} ${blocks.length == 1 ? 'block' : 'blocks'}'
                : null,
          ),
      ],
      blocks: {for (final block in blocks) block.id: block.name},
    );
    if (result == null || !mounted) return;
    setState(() {
      filter = result.view;
      final primaryIndex = _primaryViews.indexOf(filter);
      if (primaryIndex >= 0) _activeTab = primaryIndex;
      sort = result.sort;
      _sortSelected = true;
      _filterBlockId = result.blockId;
      _filterRevision++;
      _sortRevision++;
    });
    try {
      await Future.wait([
        _listPreferences.saveFilter(result.view.name),
        _listPreferences.saveSort(result.sort.name),
        _listPreferences.saveTabSlot(_activeTab),
        _listPreferences.saveBlock(result.blockId),
        _listPreferences.savePrimaryLayout(_primaryLayout),
      ]);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not remember these filters. Please select them again.',
            ),
          ),
        );
      }
    }
  }

  Widget _unifiedControls(
    List<PondSummary>? ponds,
    PondOrganization? saved,
    List<FarmChoice> farms, {
    required bool searchingPublic,
  }) {
    final count = _unifiedViewCount(
      filter,
      ponds,
      saved,
      searchingPublic: searchingPublic,
    );
    final blockView =
        filter == _PondListFilter.blocks &&
        _selectedFilterBlock(ponds, saved) == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CompactPondListTabs(
          tabs: [
            for (var i = 0; i < _primaryViews.length; i++)
              PondListTabData(
                _unifiedViewName(
                  i == _activeTab ? filter : _primaryViews[i],
                  ponds,
                  saved,
                ),
                i == _activeTab
                    ? count
                    : _unifiedViewCount(_primaryViews[i], ponds, saved),
                unit: i == _activeTab && blockView ? 'blocks' : 'ponds',
              ),
          ],
          selected: _activeTab,
          onSelected: (index) {
            if (index != _activeTab) {
              unawaited(_selectFilter(_primaryViews[index]));
            }
          },
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Icon(
              Icons.location_on_outlined,
              size: 15,
              color: AquaColors.brand,
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                farms.length == 1
                    ? farms.single.name
                    : farms.isEmpty
                    ? 'Your farm'
                    : 'Your farms',
                style: CompactRecordControls.label.copyWith(
                  color: AquaColors.brandStrong,
                ),
              ),
            ),
            Semantics(
              key: const ValueKey('pond-result-count'),
              value: count == null
                  ? 'Loading ponds'
                  : blockView
                  ? '$count ${count == 1 ? 'group' : 'groups'}'
                  : _pondCount(count),
              liveRegion: true,
              child: IconButton(
                key: const ValueKey('pond-list-filter'),
                tooltip: 'Filter and sort ponds',
                constraints: const BoxConstraints.tightFor(
                  width: 28,
                  height: 28,
                ),
                padding: const EdgeInsets.all(5),
                style: IconButton.styleFrom(
                  fixedSize: const Size(28, 28),
                  minimumSize: const Size(28, 28),
                  maximumSize: const Size(28, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.standard,
                ),
                color: AquaColors.brand,
                iconSize: 18,
                onPressed: () => _openUnifiedFilter(ponds, saved),
                icon: Badge(
                  smallSize: 5,
                  isLabelVisible:
                      !_primaryViews.contains(filter) ||
                      sort != PondListSort.doc,
                  backgroundColor: AquaColors.brand,
                  child: const Icon(Icons.tune),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _filter(
    List<PondSummary>? ponds,
    PondOrganization? organization, {
    required bool searchingPublic,
  }) {
    final options = _PondListFilter.values
        .where(
          (value) => !widget.historyOnly || value != _PondListFilter.starred,
        )
        .toList();
    String label(_PondListFilter value) =>
        widget.historyOnly && value == _PondListFilter.all
        ? 'All'
        : _pondFilterLabel(value);
    final groupUnit = widget.historyOnly ? 'block' : 'group';
    int? count;
    if (searchingPublic) {
      if (sharedSearch == search) {
        final result = ref.watch(sharedPondSearchProvider(sharedSearch));
        if (result.asData != null) count = result.asData!.value == null ? 0 : 1;
      }
    } else if (filter == _PondListFilter.blocks) {
      if (ponds != null && organization != null) {
        count = _displayBlocks(ponds, organization).length;
      }
    } else if (filter == _PondListFilter.starred) {
      if (organization != null) {
        final shared = {
          for (final code in organization.starredSharedCodes)
            code: ref.watch(starredSharedPondProvider(code)),
        };
        // Only report a total once the ponds and shared results are known.
        // Unavailable bookmarks remain removable but are not visible ponds.
        if ((ponds != null || organization.starredPondIds.isEmpty) &&
            !shared.values.any((value) => value.isLoading)) {
          count =
              (ponds ?? <PondSummary>[])
                  .where((p) => _pondMatchesFilter(p, organization))
                  .length +
              shared.entries
                  .where(
                    (entry) =>
                        entry.value.asData?.value != null &&
                        _sharedStarMatchesSearch(entry.key, entry.value),
                  )
                  .length;
        }
      }
    } else if (ponds != null) {
      count = ponds.where((p) => _pondMatchesFilter(p, organization)).length;
    }
    Widget resultCount() => Text(
      filter == _PondListFilter.blocks
          ? '$count $groupUnit${count == 1 ? '' : 's'}'
          : _pondCount(count!),
      key: const ValueKey('pond-result-count'),
      style: _pondSmall,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final showSort = !widget.historyOnly;
        final compact =
            showSort &&
            (constraints.maxWidth < 340 ||
                MediaQuery.textScalerOf(context).scale(14) > 18);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: AquaDropdownButton<_PondListFilter>(
                    key: const ValueKey('pond-list-filter'),
                    value: filter,
                    menuMinWidth: 200,
                    style: CompactRecordControls.value.copyWith(fontSize: 14),
                    selectedItemBuilder: (_) => [
                      for (final value in options) Text(label(value)),
                    ],
                    items: [
                      for (final value in options)
                        DropdownMenuItem(
                          value: value,
                          child: Text(
                            label(value),
                            key: ValueKey('pond-filter-${value.name}'),
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) unawaited(_selectFilter(value));
                    },
                  ),
                ),
                const SizedBox(width: 14),
                if (count != null && !compact) resultCount(),
                if (showSort) ...[
                  const SizedBox(width: 10),
                  Flexible(flex: compact ? 1 : 2, child: _sortControl()),
                ],
              ],
            ),
            if (compact && count != null)
              Align(alignment: Alignment.centerRight, child: resultCount()),
          ],
        );
      },
    );
  }

  Future<void> _refreshBlock() async {
    try {
      await Future.wait([
        ref.refresh(pondsProvider.future),
        ref.refresh(pondOrganizationProvider.future),
      ]);
    } catch (_) {
      // The providers render the error and Retry action on this page.
    }
  }

  Widget _blockPage(
    AsyncValue<List<PondSummary>> ponds,
    AsyncValue<PondOrganization> organization,
  ) {
    final saved = organization.asData?.value;
    final allPonds = ponds.asData?.value;
    final unassigned = widget.blockId == _unassignedBlockId;
    final block = unassigned && saved != null && allPonds != null
        ? _unassignedBlock(allPonds, saved)
        : saved?.blocks
              .where((block) => block.id == widget.blockId)
              .firstOrNull;
    final members = block == null || allPonds == null
        ? <PondSummary>[]
        : [
            ...allPonds.where(
              (pond) => block.pondIds.contains(pond.id) && _pondRunning(pond),
            ),
            ...allPonds.where(
              (pond) => block.pondIds.contains(pond.id) && !_pondRunning(pond),
            ),
          ];
    if (!widget.historyOnly) {
      members.sort((a, b) => comparePondsForList(a, b, sort));
    }
    final failed = ponds.hasError || organization.hasError;
    final ready =
        !failed &&
        saved != null &&
        allPonds != null &&
        block != null &&
        (widget.historyOnly || _filterLoaded);
    final matches = [
      for (final view in _blockViews)
        members
            .where((pond) => _pondMatchesFilter(pond, saved, view: view))
            .toList(),
    ];
    Widget content(int index) {
      final visible = matches[index];
      final view = _blockViews[index];
      Widget message;
      if (!widget.historyOnly && !_filterLoaded) {
        message = const _PondSkeletons();
      } else if (failed) {
        message = EmptyState(
          title: 'Could not load this block',
          detail: 'Check your connection and try again.',
          action: TextButton(
            onPressed: _refreshBlock,
            child: const Text('Retry'),
          ),
        );
      } else if (saved == null || allPonds == null) {
        message = const _PondSkeletons();
      } else if (block == null) {
        message = EmptyState(
          title: 'Block unavailable',
          detail: widget.historyOnly
              ? 'This block is no longer available. Go back to Pond History.'
              : 'This block is no longer available. Go back to Your Ponds.',
        );
      } else {
        message = EmptyState(
          title: search.isNotEmpty
              ? 'No matching ponds'
              : members.isEmpty
              ? unassigned
                    ? 'No unassigned ponds'
                    : 'No ponds in this block yet'
              : view == _PondListFilter.running
              ? 'No running ponds'
              : view == _PondListFilter.preparation
              ? 'No ponds in preparation'
              : 'No ready ponds',
          detail: search.isNotEmpty
              ? 'Try another pond name or tab.'
              : members.isEmpty
              ? unassigned
                    ? 'All of your ponds are assigned to blocks.'
                    : 'Ponds added to this block will appear here.'
              : view == _PondListFilter.running
              ? 'Start a cycle in a ready pond.'
              : 'Ponds ready for a new crop will appear here.',
        );
      }
      return RefreshIndicator(
        onRefresh: _refreshBlock,
        child: ready && visible.isNotEmpty
            ? ListView.separated(
                key: PageStorageKey('block-pond-list-${view.name}'),
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                itemCount: visible.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, item) => _card(visible[item], saved),
              )
            : ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                children: [message],
              ),
      );
    }

    return Scaffold(
      key: const ValueKey('pond-block-screen'),
      appBar: AppBar(
        leading: KeyedSubtree(
          key: const ValueKey('pond-block-back'),
          child:
              pageBackButton(context) ??
              BackButton(
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go(
                      widget.historyOnly
                          ? '/farmer/pond-history'
                          : '/farmer/ponds',
                    );
                  }
                },
              ),
        ),
        titleSpacing: 0,
        title: Text(
          block?.name ??
              widget.blockName ??
              (unassigned ? 'Unassigned' : 'Block'),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        bottom: TabBar(
          controller: _blockTabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: AquaColors.brand,
          unselectedLabelColor: AquaColors.muted,
          labelStyle: CompactRecordControls.label.copyWith(fontSize: 14),
          unselectedLabelStyle: CompactRecordControls.value.copyWith(
            fontSize: 14,
          ),
          indicatorColor: AquaColors.brand,
          indicatorSize: TabBarIndicatorSize.label,
          dividerColor: AquaColors.line,
          tabs: const [
            Tab(key: ValueKey('block-filter-all'), text: 'All'),
            Tab(key: ValueKey('block-filter-running'), text: 'Running'),
            Tab(key: ValueKey('block-filter-preparation'), text: 'Preparation'),
            Tab(key: ValueKey('block-filter-ready'), text: 'Ready'),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              child: TextField(
                key: const ValueKey('block-pond-search'),
                controller: searchController,
                style: CompactRecordControls.value,
                decoration: FormControlDesign.search(
                  CompactRecordControls.input(
                    'Search ponds',
                  ).copyWith(prefixIcon: const Icon(Icons.search, size: 20)),
                ),
                onChanged: _search,
              ),
            ),
            if (ready)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    _pondCount(matches[_blockTabs!.index].length),
                    key: const ValueKey('block-pond-result-count'),
                    style: _pondSmall,
                  ),
                ),
              ),
            Expanded(
              child: TabBarView(
                key: const ValueKey('block-pond-tabs'),
                controller: _blockTabs,
                children: [
                  for (var index = 0; index < _blockViews.length; index++)
                    content(index),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ponds = ref.watch(pondsProvider);
    if (_unifiedPonds && ponds.asData != null) {
      _syncPrimaryViews(ponds.asData!.value);
    }
    final organization = widget.insightsOnly
        ? const AsyncData(PondOrganization.empty())
        : ref.watch(pondOrganizationProvider);
    if (widget.blockId != null) return _blockPage(ponds, organization);
    final farms = widget.historyOnly
        ? <FarmChoice>[]
        : ref.watch(seedFarmsProvider).asData?.value ?? <FarmChoice>[];
    final farmNames = {for (final farm in farms) farm.id: farm.name};
    final saved = organization.asData?.value;
    final ownNameMatch =
        ponds.asData?.value.any((p) => p.name.toLowerCase().contains(search)) ??
        false;
    final searchingPublic =
        !widget.insightsOnly &&
        !widget.historyOnly &&
        filter == _PondListFilter.all &&
        isPondShareCode(search) &&
        !ownNameMatch;
    return Scaffold(
      appBar: AppBar(
        leading: pageBackButton(context),
        titleSpacing: 0,
        title: Text(
          widget.historyOnly
              ? 'Pond History'
              : widget.insightsOnly
              ? 'Pond insights'
              : 'Your Ponds',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        actions: [
          if (widget.insightsOnly)
            TextButton.icon(
              onPressed: () => context.push('/farmer/add-pond'),
              icon: const Icon(Icons.add, size: 18),
              label: Text('Add pond', style: CompactRecordControls.label),
            )
          else if (!widget.historyOnly)
            PopupMenuButton<_PondListAction>(
              key: const ValueKey('your-ponds-menu'),
              tooltip: 'Pond options',
              icon: const Icon(Icons.more_vert),
              onSelected: (action) {
                switch (action) {
                  case _PondListAction.addPond:
                    context.push('/farmer/add-pond');
                  case _PondListAction.createBlock:
                    _createBlock();
                  case _PondListAction.editBlock:
                    context.push('/farmer/edit-blocks');
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: _PondListAction.addPond,
                  child: Text('Create Pond'),
                ),
                PopupMenuItem(
                  value: _PondListAction.createBlock,
                  child: Text('Create Block'),
                ),
                PopupMenuItem(
                  value: _PondListAction.editBlock,
                  child: Text('Edit Block'),
                ),
              ],
            ),
          const SizedBox(width: 7),
        ],
      ),
      bottomNavigationBar: widget.historyOnly
          ? null
          : const RoleNav(role: 'farmer', index: 0),
      body: SafeArea(
        child: !widget.insightsOnly && !_filterLoaded
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(pondsProvider);
                  ref.invalidate(seedFarmsProvider);
                  if (!widget.insightsOnly) {
                    for (final code
                        in saved?.starredSharedCodes ?? <String>{}) {
                      ref.invalidate(starredSharedPondProvider(code));
                    }
                    ref.invalidate(pondOrganizationProvider);
                  }
                  if (sharedSearch.isNotEmpty) {
                    ref.invalidate(sharedPondSearchProvider(sharedSearch));
                  }
                  await ref.read(pondsProvider.future);
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  children: [
                    TextField(
                      key: ValueKey(
                        widget.historyOnly
                            ? 'pond-history-search'
                            : 'pond-search',
                      ),
                      controller: searchController,
                      style: CompactRecordControls.value,
                      decoration: FormControlDesign.search(
                        CompactRecordControls.input(
                          filter == _PondListFilter.blocks
                              ? 'Block or pond name'
                              : widget.historyOnly
                              ? 'Pond name'
                              : 'Pond name or shared cycle ID',
                        ).copyWith(
                          prefixIcon: const Icon(Icons.search, size: 20),
                        ),
                      ),
                      onChanged: _search,
                    ),
                    const SizedBox(height: 8),
                    if (!widget.insightsOnly) ...[
                      if (_unifiedPonds)
                        _unifiedControls(
                          ponds.asData?.value,
                          saved,
                          farms,
                          searchingPublic: searchingPublic,
                        )
                      else
                        _filter(
                          ponds.asData?.value,
                          saved,
                          searchingPublic: searchingPublic,
                        ),
                      const SizedBox(height: 12),
                      if (organization.hasError &&
                          filter != _PondListFilter.blocks &&
                          filter != _PondListFilter.starred)
                        _organizationError(),
                    ],
                    if (searchingPublic)
                      _sharedResult(saved)
                    else if (!widget.insightsOnly &&
                        filter == _PondListFilter.starred)
                      // Public bookmarks remain available even when own ponds fail.
                      _starred(
                        ponds.asData?.value ?? [],
                        farmNames,
                        organization,
                        ownPondsLoading: ponds.isLoading && !ponds.hasValue,
                        ownPondsFailed: ponds.hasError,
                      )
                    else
                      ponds.when(
                        loading: () => const _PondSkeletons(),
                        error: (_, _) => EmptyState(
                          title: 'Could not load ponds',
                          detail: 'Check your connection and try again.',
                          action: FilledButton(
                            onPressed: () => ref.invalidate(pondsProvider),
                            child: const Text('Retry'),
                          ),
                        ),
                        data: (allPonds) {
                          if (!widget.insightsOnly &&
                              filter == _PondListFilter.blocks &&
                              (!_unifiedPonds ||
                                  _selectedFilterBlock(allPonds, saved) ==
                                      null)) {
                            return _blocks(allPonds, organization);
                          }
                          if (allPonds.isEmpty) {
                            return EmptyState(
                              title: 'No ponds yet',
                              detail:
                                  'Create your first pond to start tracking it.',
                              action: widget.historyOnly
                                  ? null
                                  : FilledButton.icon(
                                      onPressed: () =>
                                          context.push('/farmer/add-pond'),
                                      icon: const Icon(Icons.add),
                                      label: const Text('Create pond'),
                                    ),
                            );
                          }
                          final visible = allPonds
                              .where((pond) => _pondMatchesFilter(pond, saved))
                              .toList();
                          if (visible.isEmpty) {
                            return EmptyState(
                              title: search.isNotEmpty
                                  ? 'No matching ponds'
                                  : widget.insightsOnly ||
                                        filter == _PondListFilter.running
                                  ? 'No running ponds'
                                  : filter == _PondListFilter.preparation
                                  ? 'No ponds in preparation'
                                  : 'No ready ponds',
                              detail: search.isNotEmpty
                                  ? 'Try another pond name.'
                                  : widget.insightsOnly
                                  ? 'Pond insights are available during a crop.'
                                  : filter == _PondListFilter.running
                                  ? 'Start a cycle in a ready pond.'
                                  : filter == _PondListFilter.preparation
                                  ? 'Open a ready pond to add preparation data.'
                                  : 'Your ponds currently have running cycles.',
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: _pondGroups(visible, farmNames, saved),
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

class _PondInsightsChoice extends StatelessWidget {
  const _PondInsightsChoice(this.pond);
  final PondSummary pond;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: const BorderSide(color: AquaColors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: const Icon(Icons.insights_outlined, color: AquaColors.brand),
      title: Text(pond.name, style: CompactRecordControls.label),
      subtitle: Text(
        pond.doc < PondCalculations.insightsStartDoc
            ? 'Insights begin at DOC ${PondCalculations.insightsStartDoc}'
            : '${pond.species == Species.tiger ? 'Tiger' : 'Vannamei'} · DOC ${pond.doc}',
        style: _pondSmall,
      ),
      trailing: const Icon(Icons.chevron_right, size: 20),
      onTap: () => context.push('/farmer/pond/${pond.id}/insights'),
    ),
  );
}

String _pondFeedPath(String pondId) => Uri(
  path: '/farmer/quick-input/feed',
  queryParameters: {'pond': pondId},
).toString();

class _PondHistoryCard extends StatelessWidget {
  const _PondHistoryCard({required this.pond, this.blockName});
  final PondSummary pond;
  final String? blockName;

  @override
  Widget build(BuildContext context) {
    final running = _pondRunning(pond);
    return Material(
      key: ValueKey('pond-card-${pond.id}'),
      clipBehavior: Clip.antiAlias,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: AquaColors.line),
      ),
      child: ListTile(
        key: ValueKey('pond-history-pond-${pond.id}'),
        minTileHeight: 72,
        onTap: () => context.push('/farmer/pond/${pond.id}/cycles'),
        title: Text(pond.name, style: CompactRecordControls.label),
        subtitle: blockName == null
            ? null
            : Text(blockName!, style: _pondSmall),
        trailing: _PondStateLabel(
          running ? 'Running' : 'Ready',
          running ? AquaColors.success : AquaColors.brand,
        ),
      ),
    );
  }
}

class _PondCard extends StatelessWidget {
  const _PondCard(
    this.p, {
    this.sharedCode,
    this.starred = false,
    this.starSaving = false,
    this.onStar,
  });
  final PondSummary p;
  final String? sharedCode;
  final bool starred, starSaving;
  final VoidCallback? onStar;

  @override
  Widget build(BuildContext context) {
    final running = _pondRunning(p);
    final needsAttention = PondCountProtocol.needsAttention(p.status);
    final buttonStyle = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(34),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: CompactRecordControls.label,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      side: const BorderSide(color: AquaColors.line),
    );
    return Container(
      key: ValueKey('pond-card-${p.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AquaColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      p.name,
                      style: CompactRecordControls.label.copyWith(fontSize: 14),
                    ),
                    _PondStateLabel(
                      sharedCode != null
                          ? 'View only'
                          : running
                          ? 'Running'
                          : p.isPreparing
                          ? 'Pond Preparation'
                          : 'Ready',
                      running
                          ? AquaColors.success
                          : p.isPreparing
                          ? const Color(0xFF755512)
                          : AquaColors.muted,
                    ),
                  ],
                ),
              ),
              if (running || p.areaSquareMeters != null) ...[
                const SizedBox(width: 8),
                Text(
                  running
                      ? 'DOC ${p.doc}'
                      : '${(p.areaSquareMeters! / 4046.8564224).toStringAsFixed(1)} acres',
                  style: running ? CompactRecordControls.label : _pondSmall,
                ),
              ],
              const SizedBox(width: 4),
              IconButton(
                key: ValueKey('pond-star-${sharedCode ?? p.id}'),
                tooltip: starred ? 'Unstar pond' : 'Star pond',
                isSelected: starred,
                onPressed: onStar,
                iconSize: 23,
                color: starred ? AquaColors.brand : AquaColors.muted,
                icon: starSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        starred
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                      ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          if (running) ...[
            Row(
              children: [
                Text(
                  '${p.species == Species.tiger ? 'Tiger' : 'Vannamei'}  ·  ',
                  style: _pondSmall,
                ),
                if (sharedCode == null)
                  Expanded(
                    child: Text(
                      switch (p.status) {
                        DataStatus.unstocked => 'Daily records ready',
                        DataStatus.countNotDue => 'Daily records ready',
                        DataStatus.countOptional =>
                          p.latestCount == null
                              ? 'Count optional until DOC ${PondCountProtocol.requiredFromDoc}'
                              : 'Count update optional until DOC ${PondCountProtocol.requiredFromDoc}',
                        DataStatus.stale => 'Count ${p.countAgeDays} days old',
                        DataStatus.missing => 'No count recorded yet',
                        DataStatus.warning => 'Check records',
                        DataStatus.good => 'Data current · updated today',
                      },
                      style: _pondSmall.copyWith(
                        color: needsAttention
                            ? AquaColors.warning
                            : AquaColors.muted,
                      ),
                    ),
                  ),
                if (needsAttention)
                  const Icon(
                    Icons.info_outline,
                    size: 14,
                    color: AquaColors.warning,
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                _PondInlineMetric(
                  'Today feed',
                  p.todayFeedKg > 0
                      ? '${p.todayFeedKg.toStringAsFixed(1)} kg'
                      : '— kg',
                ),
                _PondInlineMetric(
                  'Latest count',
                  p.latestCount?.toStringAsFixed(0) ??
                      switch (p.status) {
                        DataStatus.unstocked || DataStatus.countNotDue => '—',
                        DataStatus.countOptional => 'Optional',
                        _ => 'Missing',
                      },
                ),
                _PondInlineMetric(
                  'Biomass',
                  p.estimatedBiomassKg == null
                      ? '—'
                      : '${p.estimatedBiomassKg!.toStringAsFixed(0)} kg Est',
                ),
              ],
            ),
            const SizedBox(height: 11),
            const Divider(height: 1, thickness: 1, color: AquaColors.line),
            const SizedBox(height: 8),
            Row(
              children: [
                if (sharedCode == null)
                  Expanded(
                    child: OutlinedButton(
                      style: buttonStyle,
                      onPressed: () => context.push(_pondFeedPath(p.id)),
                      child: Text(
                        needsAttention ? 'Update records' : '+ Add feed',
                      ),
                    ),
                  ),
                if (sharedCode == null) const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    key: ValueKey('pond-open-running-${p.id}'),
                    style: buttonStyle.copyWith(
                      backgroundColor: const WidgetStatePropertyAll(
                        AquaColors.brand,
                      ),
                      foregroundColor: const WidgetStatePropertyAll(
                        Colors.white,
                      ),
                    ),
                    onPressed: () => context.push(
                      sharedCode == null
                          ? '/farmer/pond/${p.id}'
                          : '/farmer/shared-cycle/$sharedCode',
                    ),
                    child: const Text('Open Pond'),
                  ),
                ),
              ],
            ),
          ] else ...[
            Text(
              p.isPreparing
                  ? '${p.preparationRecordCount} preparation ${p.preparationRecordCount == 1 ? 'record' : 'records'}'
                        '${p.preparationCostRupees == null ? '' : ' · ₹${NumberFormat('#,##,##0.##', 'en_IN').format(p.preparationCostRupees)}'}'
                  : 'No preparation records yet.',
              style: _pondSmall,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: ValueKey('pond-start-cycle-${p.id}'),
                    style: buttonStyle.copyWith(
                      backgroundColor: const WidgetStatePropertyAll(
                        Colors.white,
                      ),
                      foregroundColor: const WidgetStatePropertyAll(
                        AquaColors.ink,
                      ),
                    ),
                    onPressed: () => context.push(
                      '/farmer/quick-input/start-cycle?pond=${p.id}',
                    ),
                    child: const Text('Start Cycle'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    key: ValueKey('pond-open-preparation-${p.id}'),
                    style: buttonStyle.copyWith(
                      backgroundColor: const WidgetStatePropertyAll(
                        Color(0xFFFFF0C2),
                      ),
                      foregroundColor: const WidgetStatePropertyAll(
                        Color(0xFF614A10),
                      ),
                      side: const WidgetStatePropertyAll(
                        BorderSide(color: Color(0xFFE3C879)),
                      ),
                    ),
                    onPressed: () => context.push('/farmer/pond/${p.id}'),
                    child: const Text('Open Pond'),
                  ),
                ),
              ],
            ),
          ],
          if (sharedCode == null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: ValueKey('pond-cycle-history-${p.id}'),
                style: TextButton.styleFrom(
                  foregroundColor: AquaColors.muted,
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.only(top: 8, left: 8),
                  textStyle: _pondSmall,
                ),
                onPressed: () => context.push('/farmer/pond/${p.id}/cycles'),
                icon: const Icon(Icons.history_outlined, size: 14),
                label: const Text('Cycle History'),
              ),
            ),
        ],
      ),
    );
  }
}

class _PondStateLabel extends StatelessWidget {
  const _PondStateLabel(this.text, this.color);
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .07),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(text, style: _pondSmall.copyWith(fontSize: 10, color: color)),
  );
}

class _PondInlineMetric extends StatelessWidget {
  const _PondInlineMetric(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _pondSmall),
        const SizedBox(height: 2),
        Text(value, style: CompactRecordControls.label),
      ],
    ),
  );
}

class _PondSkeletons extends StatelessWidget {
  const _PondSkeletons();
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (int i = 0; i < 3; i++)
        Container(
          height: 180,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AquaColors.line),
          ),
        ),
    ],
  );
}

class PondDetailScreen extends ConsumerWidget {
  const PondDetailScreen({super.key, required this.pondId});
  final String pondId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ponds = ref.watch(pondsProvider);
    final pond = ponds.asData?.value
        .where((item) => item.id == pondId)
        .firstOrNull;
    final active = pond != null && !pond.cycleClosed && pond.isStocked;
    final insights = active ? ref.watch(pondInsightsProvider(pondId)) : null;
    final cropFeed = active
        ? ref.watch(pondCropFeedBreakdownProvider(pondId))
        : null;
    final farms = pond?.farmId == null ? null : ref.watch(seedFarmsProvider);
    final farmName = farms?.asData?.value
        .where((farm) => farm.id == pond!.farmId)
        .firstOrNull
        ?.name;
    final owner =
        AppConfig.demoMode ||
        (farms?.asData?.value.any((farm) => farm.id == pond?.farmId) ?? false);
    final sharing = active && owner
        ? ref.watch(pondCycleSharingProvider(pondId))
        : null;

    void refreshOverview() {
      ref.invalidate(pondsProvider);
      ref.invalidate(pondCropFeedBreakdownProvider(pondId));
      ref.invalidate(pondInsightsProvider(pondId));
      ref.invalidate(pondCycleSharingProvider(pondId));
      invalidateRunningPondCycle(ref, pondId);
    }

    final base = Theme.of(context);
    return Theme(
      data: base.copyWith(
        scaffoldBackgroundColor: PondOverviewStyle.surface,
        textTheme: base.textTheme.apply(fontFamily: 'Manrope'),
        primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'Manrope'),
      ),
      child: Scaffold(
        backgroundColor: PondOverviewStyle.surface,
        appBar: AppBar(
          backgroundColor: PondOverviewStyle.surface,
          surfaceTintColor: Colors.transparent,
          leading: pageBackButton(context),
          titleSpacing: 0,
          title: Text(
            'Pond Overview',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PondOverviewStyle.text(18, weight: FontWeight.w800),
          ),
          actions: [
            if (active && owner)
              PopupMenuButton<String>(
                key: const ValueKey('pond-overview-menu'),
                tooltip: 'Pond options',
                color: PondOverviewStyle.surface,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(PondOverviewStyle.radius),
                  side: const BorderSide(color: PondOverviewStyle.line),
                ),
                icon: const Icon(Icons.more_vert),
                onSelected: (action) async {
                  final page = switch (action) {
                    'cycle' => QuickCycleScreen(
                      pondId: pondId,
                      editCycle: true,
                    ),
                    'pond' => EditPondScreen(pondId: pondId),
                    _ => PondSharingScreen(pondId: pondId),
                  };
                  await Navigator.of(
                    context,
                  ).push(MaterialPageRoute<bool>(builder: (_) => page));
                  if (context.mounted) refreshOverview();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'cycle', child: Text('Edit Cycle')),
                  PopupMenuItem(value: 'pond', child: Text('Edit Pond')),
                  PopupMenuItem(
                    value: 'sharing',
                    child: Text('Viewing access'),
                  ),
                ],
              ),
          ],
        ),
        body: SafeArea(
          child: switch (ponds) {
            AsyncError() => Center(
              child: EmptyState(
                title: 'Pond details unavailable',
                detail: 'Check your connection and try again.',
                action: FilledButton(
                  onPressed: () => ref.invalidate(pondsProvider),
                  child: const Text('Retry'),
                ),
              ),
            ),
            _ when pond == null && ponds.isLoading => const Center(
              child: CircularProgressIndicator(),
            ),
            _ when pond == null => const Center(
              child: EmptyState(
                title: 'Pond not found',
                detail: 'Return to Your Ponds to select an available pond.',
              ),
            ),
            _ => PondOverviewContent(
              pond: pond,
              shareCode: sharing?.asData?.value?.code,
              farmName: farmName,
              farmLoading: farms?.isLoading ?? false,
              cropFeed: cropFeed?.value,
              cropFeedLoading: cropFeed?.isLoading ?? false,
              cropFeedError: cropFeed?.hasError ?? false,
              growth:
                  insights != null &&
                      !insights.hasError &&
                      insights.value != null
                  ? PondWeightReading.fromInsights(insights.value!, pond)
                  : null,
              growthLoading:
                  (insights?.isLoading ?? false) &&
                  !(insights?.hasValue ?? false),
              growthError: insights?.hasError ?? false,
              summaryRefreshing:
                  ((insights?.isLoading ?? false) &&
                      (insights?.hasValue ?? false)) ||
                  ((cropFeed?.isLoading ?? false) &&
                      (cropFeed?.hasValue ?? false)),
              onStartCycle: () async {
                await context.push(
                  '/farmer/quick-input/start-cycle?pond=$pondId',
                );
                if (context.mounted) refreshOverview();
              },
              onDailyRecords: () async {
                await context.push(
                  active
                      ? _pondFeedPath(pondId)
                      : '/farmer/quick-input/treatment?pond=$pondId',
                );
                if (!context.mounted) return;
                refreshOverview();
              },
              onHarvest: () async {
                await context.push('/farmer/quick-input/harvest?pond=$pondId');
                if (context.mounted) refreshOverview();
              },
              onInsights: () async {
                await context.push('/farmer/pond/$pondId/insights');
                if (!context.mounted) return;
                refreshOverview();
              },
              onNurseryShifting: () async {
                await context.push('/farmer/pond/$pondId/nursery-shifting');
                if (!context.mounted) return;
                refreshOverview();
              },
            ),
          },
        ),
      ),
    );
  }
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({
    required this.title,
    required this.detail,
    required this.value,
    this.last = false,
  });
  final String title, detail, value;
  final bool last;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14),
    decoration: BoxDecoration(
      border: Border(
        bottom: last
            ? BorderSide.none
            : const BorderSide(color: AquaColors.line),
      ),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final description = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(detail, style: Theme.of(context).textTheme.bodyMedium),
          ],
        );
        final amount = Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.w700),
        );
        if (constraints.maxWidth < 280 ||
            MediaQuery.textScalerOf(context).scale(14) > 18) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [description, const SizedBox(height: 6), amount],
          );
        }
        return Row(
          children: [
            Expanded(child: description),
            const SizedBox(width: 12),
            Flexible(child: amount),
          ],
        );
      },
    ),
  );
}

class PondInsightsScreen extends ConsumerWidget {
  const PondInsightsScreen({super.key, required this.pondId});
  final String pondId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pond = ref
        .watch(pondsProvider)
        .asData
        ?.value
        .where((item) => item.id == pondId)
        .firstOrNull;
    final farmName = pond?.farmId == null
        ? null
        : ref
              .watch(seedFarmsProvider)
              .asData
              ?.value
              .where((farm) => farm.id == pond!.farmId)
              .firstOrNull
              ?.name;
    if (pond != null && !pond.isStocked) {
      return PondToolPage(
        title: 'Pond Insights',
        subtitle: pond.name,
        child: const EmptyState(
          title: 'Start this pond’s cycle first',
          detail: 'Stock the crop to see its pond insights.',
        ),
      );
    }
    final cropFeed = ref.watch(pondCropFeedBreakdownProvider(pondId));
    final totalFeedKg = cropFeed.asData?.value?.actualFeedKg;
    final insights = ref.watch(pondInsightsProvider(pondId));
    return PondToolPage(
      title: 'Pond Insights',
      actions: [
        if (insights.asData?.value case final data?)
          IconButton(
            tooltip: 'How calculated?',
            onPressed: () => _explain(context, data, pond),
            icon: const Icon(Icons.info_outline, size: 20),
          ),
      ],
      child: insights.when(
        skipLoadingOnRefresh: false,
        skipLoadingOnReload: false,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => EmptyState(
          title: 'Insights unavailable',
          detail: _pondInsightsLoadError(error),
          action: FilledButton(
            onPressed: () => ref.invalidate(pondInsightsProvider(pondId)),
            child: const Text('Retry'),
          ),
        ),
        data: (data) {
          final feedKg = data.totalFeedKg ?? totalFeedKg;
          final assumedBiomass = data.estimateMethod == 'DENSITY_DOC';
          final modeled =
              assumedBiomass || data.estimateMethod == 'DENSITY_FEED';
          final countUpdateNeeded =
              data.fcrFrozen ||
              (!modeled && (pond?.countAgeDays ?? 0) > 5) ||
              ((pond?.doc ?? 0) >= PondCountProtocol.requiredFromDoc &&
                  data.countSampleDate == null &&
                  pond?.latestCount == null);
          final needsAttention =
              countUpdateNeeded || data.estimatedBiomassKg == null;
          final growth = PondWeightReading.fromInsights(data, pond);
          final weight = growth.grams;
          final hasBiologicalValues =
              weight != null ||
              data.estimatedBiomassKg != null ||
              data.estimatedSurvivalPercent != null ||
              data.fcr != null;
          final estimateDate = hasBiologicalValues
              ? data.estimateBasisDate ?? data.calculatedAt?.toLocal()
              : null;
          final stockedPl =
              data.totalStockedPl ??
              (pond == null ? 0 : pond.purchasedPl + pond.bonusPl);
          final shiftedPl = data.shiftedPl ?? 0;
          final availablePl =
              data.availablePl ??
              (stockedPl - shiftedPl).clamp(0, stockedPl).toInt();
          final blindFeed = pond == null
              ? null
              : BlindFeedCalculator.forInsights(
                  totalShrimp: availablePl,
                  doc: pond.doc,
                );
          final showBlindFeed =
              pond != null &&
              pond.doc >= 0 &&
              pond.doc <= BlindFeedCalculator.lastInsightsDoc;
          return RefreshIndicator(
            onRefresh: () async {
              try {
                await Future.wait([
                  ref.refresh(pondsProvider.future),
                  ref.refresh(pondInsightsProvider(pondId).future),
                  ref.refresh(pondCropFeedBreakdownProvider(pondId).future),
                ]);
              } catch (_) {
                // Each provider renders its own error state, including
                // a failed optional feed-breakdown fallback.
              }
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                if (pond != null) ...[
                  PondPageHeader(
                    name: pond.name,
                    farmName: farmName,
                    doc: pond.doc,
                    detail: [
                      if (pond.areaSquareMeters != null &&
                          pond.areaSquareMeters! > 0)
                        '${NumberFormat('0.##').format(pond.areaSquareMeters! / 4046.8564224)} acres',
                      pond.species == Species.vannamei ? 'Vannamei' : 'Tiger',
                      if (pond.cultureStartDate != null)
                        'Stocked ${DateFormat('d MMM yyyy').format(pond.cultureStartDate!)}',
                    ].join(' · '),
                    status: pond.cycleClosed ? 'Cycle closed' : 'Running',
                  ),
                  const SizedBox(height: 12),
                ],
                // Keep the first month focused on the overview. The
                // calculation assumptions remain in the explanation sheet.
                if (pond == null || pond.doc > 30)
                  Container(
                    key: const ValueKey('insights-estimate-notice'),
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: needsAttention
                          ? AquaColors.warningSoft
                          : modeled
                          ? AquaColors.brandSoft
                          : AquaColors.successSoft,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AquaColors.line),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          needsAttention
                              ? Icons.info_outline
                              : Icons.insights_outlined,
                          color: needsAttention
                              ? AquaColors.warning
                              : modeled
                              ? AquaColors.brand
                              : AquaColors.success,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Update Count for Accurate Values',
                                style: PondPageDesign.label,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Last Updated on ${estimateDate == null ? '—' : DateFormat('d MMM yyyy').format(estimateDate)}',
                                style: PondPageDesign.secondary,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (pond == null || pond.doc > 30) const SizedBox(height: 16),
                const PondPageSection('Overview'),
                const SizedBox(height: 8),
                _metricPair(
                  MetricCard(
                    compact: true,
                    outlined: true,
                    label: 'Available PL',
                    value: availablePl <= 0
                        ? '—'
                        : NumberFormat.decimalPattern(
                            'en_IN',
                          ).format(availablePl),
                    detail: shiftedPl > 0
                        ? 'Available · ${NumberFormat.decimalPattern('en_IN').format(shiftedPl)} PL shifted'
                        : 'Recorded at stocking',
                  ),
                  MetricCard(
                    compact: true,
                    outlined: true,
                    label: 'Total feed used',
                    value: feedKg == null
                        ? '—'
                        : '${feedKg.toStringAsFixed(1)} kg',
                    detail: data.totalFeedKg != null
                        ? data.totalFeedComplete
                              ? 'Recorded this crop'
                              : 'Previous feed unknown'
                        : cropFeed.isLoading
                        ? 'Loading feed…'
                        : cropFeed.hasError
                        ? 'Feed unavailable'
                        : data.totalFeedComplete
                        ? 'Recorded this crop'
                        : 'Previous feed unknown',
                  ),
                ),
                const SizedBox(height: 8),
                _metricPair(
                  MetricCard(
                    compact: true,
                    outlined: true,
                    label: 'Average shrimp weight',
                    value: weight == null
                        ? '—'
                        : '${NumberFormat.decimalPattern('en_IN').format((1000 / weight).round())} Count',
                    secondaryValue: weight == null
                        ? null
                        : '${NumberFormat('0.##').format(weight)}g',
                    detail: growth.detail,
                    emphasis: true,
                  ),
                  MetricCard(
                    compact: true,
                    outlined: true,
                    label: 'FCR',
                    value: data.fcr?.toStringAsFixed(2) ?? '—',
                    detail: _fcrDetail(data),
                  ),
                ),
                const SizedBox(height: 8),
                _metricPair(
                  MetricCard(
                    compact: true,
                    outlined: true,
                    label: 'Biomass',
                    value: _biomass(data.estimatedBiomassKg),
                    detail: assumedBiomass
                        ? '95% of available PL'
                        : data.feedDate == null
                        ? 'Feed-based estimate'
                        : 'Feed from ${DateFormat('d MMM').format(data.feedDate!)}',
                  ),
                  showBlindFeed
                      ? MetricCard(
                          compact: true,
                          outlined: true,
                          label: 'Today Blind Feed',
                          value: blindFeed == null
                              ? '—'
                              : '${NumberFormat('0.###').format(blindFeed.totalFeedKg)} kg',
                          detail: 'Daily requirement · DOC ${pond.doc}',
                        )
                      : MetricCard(
                          compact: true,
                          outlined: true,
                          label: 'Estimated survival',
                          value: data.estimatedPopulation == null
                              ? '—'
                              : NumberFormat.decimalPattern(
                                  'en_IN',
                                ).format(data.estimatedPopulation),
                          secondaryValue:
                              data.estimatedPopulation == null ||
                                  data.estimatedSurvivalPercent == null
                              ? null
                              : '${data.estimatedSurvivalPercent!.toStringAsFixed(1)}%',
                        ),
                ),
                if ((pond == null || pond.doc > 30) &&
                    pond?.cycleClosed != true) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      if (pond != null &&
                          pond.doc < PondCountProtocol.requiredFromDoc)
                        const Text(
                          'Count optional until DOC ${PondCountProtocol.requiredFromDoc}',
                          style: PondPageDesign.secondary,
                        ),
                      TextButton.icon(
                        key: const ValueKey('insights-update-count'),
                        onPressed: () => context.push(
                          Uri(
                            path: '/farmer/quick-input/sampling',
                            queryParameters: {'pond': pondId},
                          ).toString(),
                        ),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          foregroundColor: AquaColors.brand,
                          textStyle: PondPageDesign.label.copyWith(
                            fontSize: 12,
                          ),
                        ),
                        icon: const Icon(Icons.add, size: 15),
                        label: const Text('Update count'),
                      ),
                    ],
                  ),
                ],
                TextButton.icon(
                  onPressed: () => _explain(context, data, pond),
                  style: TextButton.styleFrom(
                    foregroundColor: AquaColors.brand,
                    minimumSize: const Size(0, 40),
                    textStyle: PondPageDesign.label.copyWith(fontSize: 12),
                  ),
                  icon: const Icon(Icons.info_outline, size: 17),
                  label: const Text('How is biomass calculated?'),
                ),
                const SizedBox(height: 10),
                const PondPageSection('Growth', meta: 'From sampling'),
                const SizedBox(height: 8),
                PondPageCard(
                  child: Column(
                    children: [
                      PondPageLine(
                        'Daily growth',
                        data.dailyGrowthG == null
                            ? 'Unavailable'
                            : '${data.dailyGrowthG!.toStringAsFixed(2)} g/day',
                        detail: 'From last two valid samples',
                      ),
                      PondPageLine(
                        'Weekly growth',
                        data.weeklyGrowthG == null
                            ? 'Unavailable'
                            : '${data.weeklyGrowthG!.toStringAsFixed(2)} g/week',
                        detail: 'Normalized from sampling interval',
                        last: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const PondPageSection('Financials', meta: 'Recorded costs'),
                const SizedBox(height: 8),
                PondPageCard(
                  child: Column(
                    children: [
                      PondPageLine(
                        'Feed cost',
                        _money(data.feedCost),
                        detail: 'Prices saved with your records',
                      ),
                      PondPageLine(
                        'Applications',
                        _money(data.applicationCost),
                        detail: 'Recorded amounts',
                      ),
                      PondPageLine(
                        'PL, transport & other expenses',
                        _money(data.otherExpenses),
                        detail: 'Recorded costs',
                      ),
                      PondPageLine(
                        'Total costs',
                        _money(data.totalExpenditure),
                        detail: 'Recorded costs',
                        emphasize: true,
                      ),
                      PondPageLine(
                        'Estimated stock value',
                        _money(data.estimatedStockValue),
                        detail: 'Estimate · not guaranteed revenue',
                        last: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _metricPair(Widget first, Widget second) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: first),
        const SizedBox(width: 8),
        Expanded(child: second),
      ],
    ),
  );

  String _biomass(double? value) => value == null
      ? '—'
      : '${NumberFormat('#,##,##0.0', 'en_IN').format(value)} kg';

  String _fcrDetail(PondInsightsData data) {
    if (data.fcrFrozen) {
      return data.fcr == null || data.fcrBasisDate == null
          ? 'Update count for current FCR'
          : 'Calculated on ${DateFormat.yMMMd().format(data.fcrBasisDate!)}';
    }
    if (!data.totalFeedComplete) return 'Previous feed unknown';
    if (data.fcr != null) return 'Total feed ÷ biomass';
    if (data.estimatedBiomassKg == null) return 'Biomass required for FCR';
    if (data.estimatedBiomassKg! <= 0) return 'FCR needs positive biomass';
    return 'Total feed unavailable';
  }

  String _money(double? value) => value == null
      ? '—'
      : NumberFormat.currency(
          locale: 'en_IN',
          symbol: '₹',
          decimalDigits: 0,
        ).format(value);

  void _explain(
    BuildContext context,
    PondInsightsData data,
    PondSummary? pond,
  ) => showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: DefaultTextStyle.merge(
        style: PondPageDesign.value,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('How calculated?', style: PondPageDesign.title),
              const SizedBox(height: 12),
              Text(
                data.estimateMethod == 'DENSITY_DOC'
                    ? 'Through DOC 25, biomass assumes 95% survival. Density = 95% of available PL ÷ pond area in m². Estimated biomass = 95% of available PL × estimated shrimp weight ÷ 1,000. Weight uses this density and the original crop DOC.'
                    : data.estimateMethod == 'DENSITY_FEED'
                    ? 'Shrimp weight uses the growth model at 95%-adjusted available density and the original crop DOC. Biomass = selected daily feed ÷ feed percentage for that weight. Use today’s recorded feed first; use yesterday’s when today has no entry. Survival = estimated surviving shrimp ÷ available PL × 100.'
                    : data.estimateMethod == 'FEED_DERIVED'
                    ? 'This retained estimate used the recorded feed window and feed rule saved with its calculation. Its original calculation date remains visible. A new count updates it using the current protocol.'
                    : 'Estimated biomass = selected daily feed ÷ feed percentage for the sampled shrimp weight. Use today’s recorded feed first; use yesterday’s when today has no entry. Estimated surviving shrimp = biomass × 1,000 ÷ shrimp weight. Survival compares these shrimp with the PL available in this pond. Older values stay visible with their calculation date.',
              ),
              if ((data.shiftedPl ?? 0) > 0) ...[
                const SizedBox(height: 12),
                Text(
                  'Originally stocked: ${NumberFormat.decimalPattern('en_IN').format(data.totalStockedPl ?? 0)} PL · Available: ${NumberFormat.decimalPattern('en_IN').format(data.availablePl ?? 0)} PL · Shifted: ${NumberFormat.decimalPattern('en_IN').format(data.shiftedPl)} PL. Transfers are recorded separately from mortality.',
                ),
              ],
              const SizedBox(height: 12),
              Text(
                data.estimateMethod == 'DENSITY_DOC' ||
                        data.estimateMethod == 'DENSITY_FEED'
                    ? 'Weight estimated from density and DOC'
                    : pond?.latestCount == null
                    ? switch (pond?.status) {
                        DataStatus.unstocked => 'Size data unavailable',
                        DataStatus.countNotDue => 'Size data unavailable',
                        DataStatus.countOptional =>
                          'Count optional until DOC ${PondCountProtocol.requiredFromDoc}',
                        _ => 'Current count required',
                      }
                    : 'Count ${pond!.latestCount!.toStringAsFixed(0)} · ${pond.countAgeDays} days ago',
              ),
              const SizedBox(height: 8),
              Text(
                data.estimateMethod == 'DENSITY_DOC'
                    ? 'Blind feed uses available PL through DOC 25'
                    : data.averageDailyFeedKg == null
                    ? 'Today’s recorded feed is used first; yesterday’s is the fallback'
                    : 'Recorded feed used · ${data.averageDailyFeedKg!.toStringAsFixed(1)} kg${data.feedDate == null ? '' : ' on ${DateFormat.yMMMd().format(data.feedDate!)}'}',
              ),
              const SizedBox(height: 8),
              const Text(
                'FCR = (previous feed + recorded cycle feed) ÷ estimated biomass.',
              ),
              if (data.fcrFrozen) ...[
                const SizedBox(height: 8),
                Text(
                  'FCR is kept at its last calculation${data.fcrBasisDate == null ? '' : ' on ${DateFormat.yMMMd().format(data.fcrBasisDate!)}'} until count is updated. Total Feed continues to update.',
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

String _pondInsightsLoadError(Object error) {
  if (error is PostgrestException && error.code == '42501') {
    return 'You do not have access to this pond’s insights.';
  }
  return 'Could not load pond insights. Check your connection and tap Retry.';
}

String _pondHistoryLoadError(Object error) {
  if (error is TimeoutException) {
    return 'Pond history took too long to load. Check your connection and tap Retry.';
  }
  if (error is FormatException) return error.message;
  if (error is PostgrestException) {
    if (error.code == 'PGRST116') {
      return 'Pond not found or you no longer have access to it.';
    }
    if (error.code == '42501') {
      return 'You do not have access to this pond history.';
    }
    return error.message;
  }
  return 'Could not load pond history. Check your connection and try again.';
}

class PondHistoryScreen extends ConsumerStatefulWidget {
  const PondHistoryScreen({super.key, required this.pondId});
  final String pondId;

  @override
  ConsumerState<PondHistoryScreen> createState() => _PondHistoryScreenState();
}

class _PondHistoryScreenState extends ConsumerState<PondHistoryScreen> {
  Timer? _dayRefresh;

  @override
  void initState() {
    super.initState();
    _scheduleDayRefresh();
  }

  @override
  void didUpdateWidget(covariant PondHistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pondId != widget.pondId) {
      _dayRefresh?.cancel();
      _scheduleDayRefresh();
    }
  }

  void _scheduleDayRefresh() {
    final now = DateTime.now().toUtc();
    final farmNow = now.add(const Duration(hours: 5, minutes: 30));
    final nextDayUtc = DateTime.utc(
      farmNow.year,
      farmNow.month,
      farmNow.day + 1,
    ).subtract(const Duration(hours: 5, minutes: 30));
    _dayRefresh = Timer(nextDayUtc.difference(now), () {
      if (!mounted) return;
      ref.invalidate(pondHistoryProvider(widget.pondId));
      _scheduleDayRefresh();
    });
  }

  @override
  void dispose() {
    _dayRefresh?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ponds = ref.watch(pondsProvider);
    final pond = ponds.asData?.value
        .where((item) => item.id == widget.pondId)
        .firstOrNull;
    final history = ref.watch(pondHistoryProvider(widget.pondId));
    return AquaPage(
      title: 'Pond history',
      eyebrow: pond == null ? 'Loading pond' : pond.name,
      child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(pondsProvider);
          ref.invalidate(pondHistoryProvider(widget.pondId));
          try {
            await Future.wait([
              ref.read(pondsProvider.future),
              ref.read(pondHistoryProvider(widget.pondId).future),
            ]);
          } catch (_) {
            // Provider error states render their retry actions below.
          }
        },
        child: history.when(
          skipLoadingOnRefresh: false,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              EmptyState(
                title: 'Pond history unavailable',
                detail: _pondHistoryLoadError(error),
                action: FilledButton(
                  onPressed: () =>
                      ref.invalidate(pondHistoryProvider(widget.pondId)),
                  child: const Text('Retry'),
                ),
              ),
            ],
          ),
          data: (data) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              Text(
                'Your complete crop record, from stocking through harvest. Tap a section to see every saved entry.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              if (data.unavailableSections.isNotEmpty) ...[
                _PondHistoryNotice(
                  'Some history sections could not load: ${data.unavailableSections.join(', ')}. Update the database to restore these records.',
                ),
                const SizedBox(height: 12),
              ],
              if (pond == null)
                EmptyState(
                  title: ponds.hasError
                      ? 'Pond details unavailable'
                      : ponds.hasValue
                      ? 'Pond unavailable'
                      : 'Pond details are loading',
                  detail: ponds.hasError
                      ? 'Pull down to retry loading this pond.'
                      : ponds.hasValue
                      ? 'This pond is no longer available in your account.'
                      : 'Pull down to refresh if this takes too long.',
                )
              else ...[
                _PondFeedRecords(pond: pond, history: data),
                _PondTreatmentRecords(history: data),
                _PondTrayRecords(history: data),
                _PondSamplingRecords(history: data),
                _PondWaterRecords(history: data),
                _PondVibrioRecords(history: data),
                _PondCropRecords(pond: pond, history: data),
                _PondEconomicsRecords(pond: pond, history: data),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PondRecordSection extends StatelessWidget {
  const _PondRecordSection({
    required this.title,
    required this.icon,
    required this.records,
    required this.emptyMessage,
    this.description,
    this.initiallyExpanded = false,
    this.showAllInline = false,
  });
  final String title, emptyMessage;
  final String? description;
  final IconData icon;
  final List<Widget> records;
  final bool initiallyExpanded, showAllInline;
  static const previewCount = 8;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey('pond-history-$title'),
        initiallyExpanded: initiallyExpanded,
        leading: Icon(icon, color: AquaColors.brandStrong),
        title: Text(title, style: Theme.of(context).textTheme.titleMedium),
        subtitle: Text(
          records.isEmpty
              ? 'No records yet'
              : description ?? '${records.length} saved entries',
          style: const TextStyle(color: AquaColors.muted, fontSize: 13),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        children: records.isEmpty
            ? [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(emptyMessage),
                  ),
                ),
              ]
            : [
                ...records.take(showAllInline ? records.length : previewCount),
                if (!showAllInline && records.length > previewCount)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => _PondAllRecordsScreen(
                            title: title,
                            records: records,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.list_alt_outlined),
                      label: Text('View all ${records.length} records'),
                    ),
                  ),
              ],
      ),
    ),
  );
}

class _PondAllRecordsScreen extends StatelessWidget {
  const _PondAllRecordsScreen({required this.title, required this.records});
  final String title;
  final List<Widget> records;

  @override
  Widget build(BuildContext context) => AquaPage(
    title: title,
    eyebrow: 'Pond history',
    child: ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: records.length,
      itemBuilder: (context, index) => records[index],
    ),
  );
}

class _PondRecordCard extends StatelessWidget {
  const _PondRecordCard({
    required this.title,
    required this.fields,
    this.date,
    this.badge,
  });
  final String title;
  final DateTime? date;
  final String? badge;
  final List<(String, String)> fields;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AquaColors.surfaceLow,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AquaColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 8),
              StatusChip(badge!),
            ],
          ],
        ),
        if (date != null) ...[
          const SizedBox(height: 3),
          Text(
            DateFormat('EEE, dd MMM yyyy').format(date!),
            style: const TextStyle(color: AquaColors.muted, fontSize: 13),
          ),
        ],
        if (fields.isNotEmpty) ...[
          const SizedBox(height: 9),
          for (final (label, value) in fields)
            _PondRecordValue(label: label, value: value),
        ],
      ],
    ),
  );
}

class _PondRecordValue extends StatelessWidget {
  const _PondRecordValue({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: Text(label, style: const TextStyle(color: AquaColors.muted)),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 4,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

int? _pondRecordDoc(PondSummary pond, PondHistory history, DateTime date) {
  final eligibleCycles =
      history.cropCycles
          .where((cycle) => !cycle.stockingDate.isAfter(date))
          .toList()
        ..sort((a, b) => b.stockingDate.compareTo(a.stockingDate));
  if (eligibleCycles.isEmpty) return _historyDoc(pond, date);
  final start = eligibleCycles.first.stockingDate;
  return DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
}

String _pondRecordDate(DateTime? value) =>
    value == null ? 'Not recorded' : DateFormat('dd MMM yyyy').format(value);

String _pondRecordNumber(num value, {int digits = 2}) =>
    value.toStringAsFixed(digits).replaceFirst(RegExp(r'\.?0+$'), '');

String _pondRecordMeasure(num? value, String unit, {int digits = 2}) =>
    value == null
    ? 'Not recorded'
    : '${_pondRecordNumber(value, digits: digits)} $unit'.trim();

String _pondRecordMoney(num? value) => value == null
    ? 'Not recorded'
    : NumberFormat.currency(
        locale: 'en_IN',
        symbol: '₹',
        decimalDigits: 2,
      ).format(value);

String _pondRecordTime(String? time) {
  if (time == null || time.isEmpty) return 'Not recorded';
  return time.length >= 5 ? time.substring(0, 5) : time;
}

class _PondFeedRecords extends StatelessWidget {
  const _PondFeedRecords({required this.pond, required this.history});
  final PondSummary pond;
  final PondHistory history;

  @override
  Widget build(BuildContext context) {
    final byDay = <String, List<PondFeedHistoryEntry>>{};
    for (final entry in history.feedEntries) {
      byDay.putIfAbsent(_historyDay(entry.date), () => []).add(entry);
    }
    final feedDays = {
      for (final day in history.feedDays) _historyDay(day.date): day,
    };
    final dates = {...byDay.keys, ...feedDays.keys}.toList()
      ..sort((a, b) => b.compareTo(a));
    final records = <Widget>[
      for (final day in dates)
        Builder(
          builder: (context) {
            final entries = [...?byDay[day]]
              ..sort((a, b) => a.session.compareTo(b.session));
            final metadata = feedDays[day];
            final total = entries.fold<double>(
              0,
              (sum, item) => sum + item.quantityKg,
            );
            final date = DateTime.parse(day);
            final doc = _pondRecordDoc(pond, history, date);
            return _PondRecordCard(
              title: metadata?.fasting == true ? 'Fasting day' : 'Daily feed',
              date: date,
              badge: metadata?.fasting == true
                  ? 'Fasting'
                  : '${_pondRecordNumber(total)} kg',
              fields: [
                if (doc != null) ('Culture day', 'DOC $doc'),
                if (metadata?.feedingTime != null)
                  ('Feeding time', _pondRecordTime(metadata!.feedingTime)),
                for (final entry in entries) ...[
                  (
                    entry.productName == null
                        ? entry.displayLabel
                        : '${entry.displayLabel} · ${entry.productName}',
                    _pondRecordMeasure(entry.quantityKg, 'kg'),
                  ),
                  if (history.financials != null && entry.costRupees != null)
                    (
                      '${entry.displayLabel} cost',
                      _pondRecordMoney(entry.costRupees),
                    ),
                ],
                if (entries.isNotEmpty)
                  ('Total feed', _pondRecordMeasure(total, 'kg')),
                if (history.financials != null &&
                    entries.isNotEmpty &&
                    entries.every((entry) => entry.costRupees != null))
                  (
                    'Day feed cost',
                    _pondRecordMoney(
                      entries.fold<double>(
                        0,
                        (sum, entry) => sum + (entry.costRupees ?? 0),
                      ),
                    ),
                  ),
                if (metadata != null && metadata.notes.trim().isNotEmpty)
                  ('Notes', metadata.notes.trim()),
              ],
            );
          },
        ),
    ];
    return _PondRecordSection(
      title: 'Feed',
      icon: Icons.grass_outlined,
      initiallyExpanded: true,
      records: records,
      description: '${dates.length} feeding days',
      emptyMessage: 'Saved daily feed and fasting days will appear here.',
    );
  }
}

class _PondTreatmentRecords extends StatelessWidget {
  const _PondTreatmentRecords({required this.history});
  final PondHistory history;

  @override
  Widget build(BuildContext context) {
    final treatments = [...history.applications]
      ..sort((a, b) => b.date.compareTo(a.date));
    return _PondRecordSection(
      title: 'Treatments',
      icon: Icons.medical_services_outlined,
      records: [
        for (final treatment in treatments)
          _PondRecordCard(
            title: treatment.name,
            date: treatment.date,
            fields: [
              ('Product and quantity', treatment.detailLabel),
              if (history.financials != null && treatment.amount != null)
                ('Cost', _pondRecordMoney(treatment.amount)),
              if (treatment.notes?.trim().isNotEmpty == true)
                ('Notes', treatment.notes!.trim()),
            ],
          ),
      ],
      emptyMessage:
          'Saved treatment and pond application details will appear here.',
    );
  }
}

class _PondTrayRecords extends StatelessWidget {
  const _PondTrayRecords({required this.history});
  final PondHistory history;

  @override
  Widget build(BuildContext context) {
    final checks = [...history.trayChecks]
      ..sort((a, b) => b.date.compareTo(a.date));
    return _PondRecordSection(
      title: 'Feeding trays',
      icon: Icons.grid_view_outlined,
      records: [
        for (final check in checks)
          _PondRecordCard(
            title: check.feedNumber == null
                ? 'Tray check'
                : 'Feed ${check.feedNumber} tray check',
            date: check.date,
            fields: [
              if (check.feedingAt != null)
                (
                  'Feed placed',
                  DateFormat(
                    'dd MMM, h:mm a',
                  ).format(check.feedingAt!.toLocal()),
                ),
              if (check.checkingAt != null)
                (
                  'Trays checked',
                  DateFormat(
                    'dd MMM, h:mm a',
                  ).format(check.checkingAt!.toLocal()),
                ),
              if (check.checkAfterMinutes != null)
                (
                  'Check Tray Time',
                  trayCheckTimeLabel(check.checkAfterMinutes!),
                ),
              for (var i = 0; i < check.readings.length; i++)
                ('Tray ${i + 1}', _pondTrayReading(check.readings[i])),
            ],
          ),
      ],
      emptyMessage:
          'Feeding tray checks will appear here after they are saved.',
    );
  }
}

String _pondTrayReading(String code) => switch (code.toUpperCase()) {
  'EMPTY' => 'Empty (<10% left)',
  'FEW' => 'A few left (10–35%)',
  'LOT' => 'A lot left (>35%)',
  _ => code,
};

class _PondSamplingRecords extends StatelessWidget {
  const _PondSamplingRecords({required this.history});
  final PondHistory history;

  @override
  Widget build(BuildContext context) {
    final samples = [...history.counts]
      ..sort((a, b) => b.date.compareTo(a.date));
    return _PondRecordSection(
      title: 'Sampling',
      icon: Icons.science_outlined,
      records: [
        for (final sample in samples)
          _PondRecordCard(
            title: 'Shrimp sample',
            date: sample.date,
            badge: '${_pondRecordNumber(sample.count)} count',
            fields: [
              ('Count', _pondRecordMeasure(sample.count, 'shrimp/kg')),
              (
                'Average weight',
                _pondRecordMeasure(sample.averageBodyWeightG, 'g', digits: 3),
              ),
              if (sample.sampleWeight != null)
                (
                  'Recorded sample weight',
                  _pondRecordNumber(sample.sampleWeight!),
                ),
              if (sample.sampleQuantity != null)
                ('Sample quantity', _pondRecordNumber(sample.sampleQuantity!)),
              if (sample.notes?.trim().isNotEmpty == true)
                ('Notes', sample.notes!.trim()),
            ],
          ),
      ],
      emptyMessage:
          'Sampling dates, weights and shrimp counts will appear here.',
    );
  }
}

class _PondWaterRecords extends StatelessWidget {
  const _PondWaterRecords({required this.history});
  final PondHistory history;

  @override
  Widget build(BuildContext context) {
    final reports = [...history.waterReports]
      ..sort((a, b) => b.date.compareTo(a.date));
    return _PondRecordSection(
      title: 'Water reports',
      icon: Icons.water_drop_outlined,
      records: [
        for (final report in reports)
          _PondRecordCard(
            title: 'Water report',
            date: report.date,
            fields: [
              if (report.daysOfCulture != null)
                ('Culture day', 'DOC ${report.daysOfCulture}'),
              for (final key in report.measurements.keys.toList()..sort())
                (
                  _pondWaterLabel(key),
                  _pondRecordMeasure(
                    report.measurements[key],
                    _pondWaterUnit(key),
                  ),
                ),
              if (report.shrimpDistress == true)
                ('Shrimp condition', 'Distress observed'),
              if (report.notes.trim().isNotEmpty)
                ('Notes', report.notes.trim()),
            ],
          ),
      ],
      emptyMessage: 'Saved water readings and reports will appear here.',
    );
  }
}

String _pondWaterLabel(String key) => switch (key) {
  'ph' => 'pH',
  'ph_morning' => 'Morning pH',
  'ph_evening' => 'Evening pH',
  'salinity' => 'Salinity',
  'total_alkalinity' => 'Total alkalinity',
  'bicarbonates' => 'Bicarbonates',
  'calcium' => 'Calcium',
  'magnesium' => 'Magnesium',
  'total_hardness' => 'Total hardness',
  'potassium' => 'Potassium',
  'sodium' => 'Sodium',
  'total_ammonia' => 'Total ammonia',
  'ionised_ammonia' => 'Ionised ammonia',
  'un_ionised_ammonia' => 'Un-ionised ammonia',
  'nitrites' => 'Nitrites (NO₂)',
  'dissolved_oxygen' => 'Dissolved oxygen',
  'temperature' => 'Water temperature',
  'chloride' => 'Chloride',
  'water_depth_feet' => 'Water depth',
  'pond_area_acres' => 'Pond area',
  'nitrates' => 'Nitrates',
  'total_green_colonies' => 'Green colonies',
  'total_yellow_colonies' => 'Yellow colonies',
  _ => key.replaceAll('_', ' '),
};

String _pondWaterUnit(String key) => switch (key) {
  'ph' || 'ph_morning' || 'ph_evening' => '',
  'salinity' => 'ppt',
  'temperature' => '°C',
  'water_depth_feet' => 'ft',
  'pond_area_acres' => 'acres',
  'total_green_colonies' || 'total_yellow_colonies' => 'CFU/ml',
  'total_alkalinity' || 'total_hardness' => 'mg/L as CaCO₃',
  'bicarbonates' => 'mg/L as HCO₃',
  'chloride' => 'mg/L as Cl',
  _ => 'mg/L',
};

class _PondVibrioRecords extends StatelessWidget {
  const _PondVibrioRecords({required this.history});
  final PondHistory history;

  @override
  Widget build(BuildContext context) {
    final reports = [...history.vibrioReports]
      ..sort((a, b) => b.date.compareTo(a.date));
    return _PondRecordSection(
      title: 'Vibrio reports',
      icon: Icons.biotech_outlined,
      records: [
        for (final report in reports)
          _PondRecordCard(
            title: 'Vibrio report',
            date: report.date,
            fields: [
              (
                'Yellow colonies',
                _pondRecordMeasure(report.yellowColonies, 'CFU/ml'),
              ),
              (
                'Green colonies',
                _pondRecordMeasure(report.greenColonies, 'CFU/ml'),
              ),
              (
                'Total vibrio',
                _pondRecordMeasure(report.totalVibrioCount, 'CFU/ml'),
              ),
              (
                'Total bacteria / plate count',
                _pondRecordMeasure(report.totalBacteriaCount, 'CFU/ml'),
              ),
              if (report.notes.trim().isNotEmpty)
                ('Notes', report.notes.trim()),
            ],
          ),
      ],
      emptyMessage: 'Saved Vibrio tests will appear here.',
    );
  }
}

class _PondCropRecords extends StatelessWidget {
  const _PondCropRecords({required this.pond, required this.history});
  final PondSummary pond;
  final PondHistory history;

  @override
  Widget build(BuildContext context) {
    final harvests = [...history.harvestRecords]
      ..sort((a, b) => b.date.compareTo(a.date));
    final records = <Widget>[
      for (final cycle in history.cropCycles) ...[
        _PondRecordCard(
          title: 'Crop start',
          date: cycle.stockingDate,
          fields: [
            ('Stocking date', _pondRecordDate(cycle.stockingDate)),
            ('Cycle status', cycle.closedAt == null ? 'Active' : 'Closed'),
            if (cycle.closedAt != null)
              ('Closed on', _pondRecordDate(cycle.closedAt)),
          ],
        ),
        for (final stocking in cycle.stockings)
          _PondRecordCard(
            title: 'Seed stocked',
            date: stocking.stockingDate,
            fields: [
              (
                'Purchased seed',
                _pondRecordMeasure(stocking.purchasedPl, 'PL', digits: 0),
              ),
              (
                'Bonus seed',
                _pondRecordMeasure(stocking.bonusPl, 'PL', digits: 0),
              ),
              if (stocking.supplierName.isNotEmpty)
                ('Supplier', stocking.supplierName),
              if (stocking.sourceKind.isNotEmpty)
                ('Source', stocking.sourceKind),
            ],
          ),
      ],
      for (final harvest in harvests)
        _PondRecordCard(
          title: harvest.isPartial ? 'Partial harvest' : 'Full harvest',
          date: harvest.date,
          fields: [
            ('Source', _pondHarvestSource(harvest.source)),
            if (harvest.status?.isNotEmpty == true) ('Status', harvest.status!),
            ('Harvest weight', _pondRecordMeasure(harvest.weightKg, 'kg')),
            (
              'Shrimp count',
              _pondRecordMeasure(harvest.countPerKg, 'shrimp/kg'),
            ),
            if (history.financials != null && harvest.pricePerKg != null)
              ('Price per kg', _pondRecordMoney(harvest.pricePerKg)),
            if (history.financials != null && harvest.totalPriceRupees != null)
              ('Harvest revenue', _pondRecordMoney(harvest.totalPriceRupees)),
            if (harvest.buyerName?.trim().isNotEmpty == true)
              ('Buyer', harvest.buyerName!.trim()),
            if (harvest.revenueExcludedFromEstimate)
              (
                'Revenue total',
                'Excluded: overlaps with a pond harvest on this date',
              ),
            if (harvest.notes.trim().isNotEmpty)
              ('Notes', harvest.notes.trim()),
          ],
        ),
    ];
    return _PondRecordSection(
      title: 'Crop start & harvest',
      icon: Icons.agriculture_outlined,
      records: records,
      description:
          '${history.cropCycles.length} crop cycles · ${harvests.length} harvests',
      emptyMessage: 'Stocking and harvest events will appear here.',
    );
  }
}

class _PondEconomicsRecords extends StatelessWidget {
  const _PondEconomicsRecords({required this.pond, required this.history});
  final PondSummary pond;
  final PondHistory history;

  @override
  Widget build(BuildContext context) {
    final financials = history.financials;
    if (financials == null) {
      final message =
          history.financialError ??
          'Financial details are unavailable for this account.';
      return _PondRecordSection(
        title: 'Economics',
        icon: Icons.account_balance_wallet_outlined,
        description: 'Financial details unavailable',
        records: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Align(alignment: Alignment.centerLeft, child: Text(message)),
          ),
        ],
        emptyMessage: message,
      );
    }
    var cropStartDate = history.currentCropStartDate;
    for (final cycle in history.cropCycles) {
      if (cropStartDate == null || cycle.stockingDate.isAfter(cropStartDate)) {
        cropStartDate = cycle.stockingDate;
      }
    }
    final cropStartKey = cropStartDate == null
        ? null
        : _historyDay(cropStartDate);
    bool inCurrentCrop(DateTime date) =>
        cropStartKey == null || _historyDay(date).compareTo(cropStartKey) >= 0;
    final latestSamples =
        history.counts.where((sample) => inCurrentCrop(sample.date)).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    final latest = latestSamples.firstOrNull;
    // PondSummary is a useful fallback for legacy ponds without crop records.
    // Once a crop is known, an old summary count must not value the new crop.
    final count =
        latest?.count ?? (cropStartKey == null ? pond.latestCount : null);
    final latestCountDate =
        latest?.date ??
        (cropStartKey != null || pond.countAgeDays == null
            ? null
            : DateTime.now().subtract(Duration(days: pond.countAgeDays!)));
    final currentCropFeed = history.feedEntries
        .where((entry) => inCurrentCrop(entry.date))
        .toList();
    final feedDaysWithFeed = currentCropFeed
        .where((entry) => entry.quantityKg > 0)
        .map((entry) => _historyDay(entry.date))
        .toSet();
    final dailyFeed = <DailyPondFeed>[
      for (final feed in currentCropFeed)
        DailyPondFeed(date: feed.date, kilograms: feed.quantityKg),
      for (final day in history.feedDays)
        if (inCurrentCrop(day.date) &&
            day.fasting &&
            !feedDaysWithFeed.contains(_historyDay(day.date)))
          DailyPondFeed(date: day.date, kilograms: 0, fasting: true),
    ];
    final feedPercent =
        financials.approvedFeedPercent ??
        (!AppConfig.demoMode || count == null
            ? null
            : ShrimpFeedRules.percentFor(
                species: pond.species,
                averageBodyWeightG: 1000 / count,
              ));
    final estimate = PondEconomics.calculate(
      today: DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)),
      latestCountPerKg: count,
      latestCountDate: latestCountDate,
      recentDailyFeed: dailyFeed,
      countPrices: financials.countPrices,
      approvedFeedPercent: feedPercent,
      seedAndTransportRupees: financials.seedAndTransportRupees,
      totalFeedCostRupees: financials.totalFeedCostRupees,
      applicationExpensesRupees: financials.applicationExpensesRupees,
      otherManualExpensesRupees: financials.otherManualExpensesRupees,
      realizedHarvestRevenueRupees: financials.realizedHarvestRevenueRupees,
      isCropClosed: pond.cycleClosed,
    );
    final expenseEntries = [...financials.expenses]
      ..sort((a, b) => b.date.compareTo(a.date));
    final harvests = [...history.harvestRecords]
      ..sort((a, b) => b.date.compareTo(a.date));
    return _PondRecordSection(
      title: 'Economics',
      icon: Icons.account_balance_wallet_outlined,
      description: 'Life-to-date expenses and receipts · current value',
      showAllInline: true,
      records: [
        const SizedBox(height: 4),
        const Eyebrow('Expenses'),
        _PondRecordCard(
          title: 'Total pond expenses',
          badge: _pondRecordMoney(estimate.totalExpensesRupees),
          fields: [
            (
              'Seed & transport',
              _pondRecordMoney(financials.seedAndTransportRupees),
            ),
            ('Total feed', _pondRecordMeasure(financials.totalFeedKg, 'kg')),
            (
              'Total feed cost',
              _pondRecordMoney(financials.totalFeedCostRupees),
            ),
            (
              'Application expenses',
              _pondRecordMoney(financials.applicationExpensesRupees),
            ),
            (
              'Other recorded expenses',
              _pondRecordMoney(financials.otherManualExpensesRupees),
            ),
            (
              'Recorded expense subtotal',
              _pondRecordMoney(estimate.baseExpensesRupees),
            ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Partner seed purchases count when they are recorded as a pond expense.',
            style: TextStyle(color: AquaColors.muted, fontSize: 12),
          ),
        ),
        if (expenseEntries.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Eyebrow('Recorded expense entries'),
          for (final expense in expenseEntries.take(3))
            _PondExpenseCard(expense),
          if (expenseEntries.length > 3)
            _PondViewAllRecordsButton(
              title: 'Recorded expenses',
              label: 'View all ${expenseEntries.length} expense entries',
              records: [
                for (final expense in expenseEntries) _PondExpenseCard(expense),
              ],
            ),
        ],
        const SizedBox(height: 18),
        const Eyebrow('Harvest revenue'),
        _PondRecordCard(
          title: 'Recorded harvest receipts',
          badge: _pondRecordMoney(estimate.realizedHarvestRevenueRupees),
          fields: [
            ('Harvest records', '${harvests.length} records'),
            if (financials.revenueReconciliationNote?.trim().isNotEmpty == true)
              ('Revenue note', financials.revenueReconciliationNote!.trim()),
          ],
        ),
        for (final harvest in harvests.take(3))
          _PondHarvestRevenueCard(harvest),
        if (harvests.length > 3)
          _PondViewAllRecordsButton(
            title: 'Harvest revenue',
            label: 'View all ${harvests.length} harvest records',
            records: [
              for (final harvest in harvests) _PondHarvestRevenueCard(harvest),
            ],
          ),
        const SizedBox(height: 18),
        const Eyebrow('Current pond value'),
        if (estimate.warning != null && !pond.cycleClosed)
          _PondHistoryNotice(estimate.warning!),
        if (estimate.feedCoverageWarning != null && !pond.cycleClosed)
          _PondHistoryNotice(estimate.feedCoverageWarning!),
        _PondRecordCard(
          title: pond.cycleClosed
              ? 'Pond value at crop close'
              : 'Estimated standing pond value',
          badge: _pondRecordMoney(estimate.pondValueRupees),
          fields: [
            (
              'Latest shrimp count',
              count == null
                  ? 'Not recorded'
                  : _pondRecordMeasure(count, 'shrimp/kg'),
            ),
            ('Count recorded', _pondRecordDate(latestCountDate)),
            ('Feed records', '${estimate.recordedFeedDays} of 3 days recorded'),
            (
              '3-day average feed',
              _pondRecordMeasure(estimate.averageDailyFeedKg, 'kg/day'),
            ),
            ('Feed rate used', _pondRecordMeasure(feedPercent, '%')),
            ('Estimated biomass', _pondRecordMeasure(estimate.biomassKg, 'kg')),
            (
              'Current count price',
              estimate.pricePerKg == null
                  ? 'No admin price for this count'
                  : '${_pondRecordMoney(estimate.pricePerKg)} per kg',
            ),
            if (financials.priceAsOf != null)
              ('Price updated', _pondRecordDate(financials.priceAsOf)),
            if (financials.priceMarket?.trim().isNotEmpty == true)
              ('Price market', financials.priceMarket!.trim()),
          ],
        ),
        const SizedBox(height: 18),
        const Eyebrow('Estimated position'),
        _PondRecordCard(
          title: estimate.isProfit == null
              ? 'Estimate unavailable'
              : estimate.isBreakEven == true
              ? 'Currently break-even'
              : estimate.isProfit!
              ? 'Currently in profit'
              : 'Currently in loss',
          badge: _pondRecordMoney(estimate.projectedProfitRupees),
          fields: [
            (
              'Harvest receipts',
              _pondRecordMoney(estimate.realizedHarvestRevenueRupees),
            ),
            (
              '+ Standing pond value',
              _pondRecordMoney(estimate.pondValueRupees),
            ),
            (
              '= Total estimated return',
              _pondRecordMoney(estimate.totalReturnRupees),
            ),
            (
              '− Total pond expenses',
              _pondRecordMoney(estimate.totalExpensesRupees),
            ),
            (
              '= Estimated profit / loss',
              _pondRecordMoney(estimate.projectedProfitRupees),
            ),
          ],
        ),
        if (estimate.projectedProfitRupees == null)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              'A recorded count, recent feed, an approved feed rate and an admin count price are needed to estimate the standing value.',
              style: TextStyle(color: AquaColors.muted),
            ),
          ),
      ],
      emptyMessage: 'Financial details are unavailable for this account.',
    );
  }
}

class _PondExpenseCard extends StatelessWidget {
  const _PondExpenseCard(this.expense);
  final PondExpenseHistoryEntry expense;

  @override
  Widget build(BuildContext context) => _PondRecordCard(
    title: expense.description?.trim().isNotEmpty == true
        ? expense.description!.trim()
        : _pondExpenseCategory(expense.category),
    date: expense.date,
    fields: [
      ('Category', _pondExpenseCategory(expense.category)),
      ('Amount', _pondRecordMoney(expense.amountRupees)),
    ],
  );
}

class _PondHarvestRevenueCard extends StatelessWidget {
  const _PondHarvestRevenueCard(this.harvest);
  final PondHarvestHistoryEntry harvest;

  @override
  Widget build(BuildContext context) => _PondRecordCard(
    title: harvest.isPartial ? 'Partial harvest' : 'Full harvest',
    date: harvest.date,
    fields: [
      ('Source', _pondHarvestSource(harvest.source)),
      if (harvest.status?.isNotEmpty == true) ('Status', harvest.status!),
      ('Harvest weight', _pondRecordMeasure(harvest.weightKg, 'kg')),
      ('Shrimp count', _pondRecordMeasure(harvest.countPerKg, 'shrimp/kg')),
      if (harvest.pricePerKg != null)
        ('Price per kg', _pondRecordMoney(harvest.pricePerKg)),
      ('Recorded amount', _pondRecordMoney(harvest.totalPriceRupees)),
      if (harvest.revenueExcludedFromEstimate)
        (
          'Revenue total',
          'Excluded: overlaps with a pond harvest on this date',
        ),
    ],
  );
}

class _PondViewAllRecordsButton extends StatelessWidget {
  const _PondViewAllRecordsButton({
    required this.title,
    required this.label,
    required this.records,
  });
  final String title, label;
  final List<Widget> records;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _PondAllRecordsScreen(title: title, records: records),
        ),
      ),
      icon: const Icon(Icons.list_alt_outlined),
      label: Text(label),
    ),
  );
}

class _PondHistoryNotice extends StatelessWidget {
  const _PondHistoryNotice(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AquaColors.warningSoft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.warning_amber_rounded,
          color: AquaColors.warning,
          size: 20,
        ),
        const SizedBox(width: 9),
        Expanded(child: Text(message)),
      ],
    ),
  );
}

String _pondExpenseCategory(String category) =>
    switch (category.toUpperCase()) {
      'SEED' || 'SEED_PURCHASE' => 'Seed',
      'TRANSPORT' || 'TRANSPORTATION' => 'Transportation',
      'FEED' => 'Feed',
      'APPLICATION' || 'TREATMENT' => 'Treatment',
      _ => category.replaceAll('_', ' '),
    };

String _pondHarvestSource(String source) => switch (source) {
  'DEAL_FINALIZATION' => 'Finalized harvest deal',
  'POND_RECORD' => 'Pond harvest record',
  _ => source.replaceAll('_', ' '),
};

String _historyDay(DateTime date) =>
    DateUtils.dateOnly(date).toIso8601String().substring(0, 10);

int? _historyDoc(PondSummary pond, DateTime date) {
  if (!pond.isStocked) return null;
  final ago = DateUtils.dateOnly(
    DateTime.now(),
  ).difference(DateUtils.dateOnly(date)).inDays;
  final value = pond.doc - ago;
  return value >= 0 ? value : null;
}

class FarmerProfileScreen extends ConsumerStatefulWidget {
  const FarmerProfileScreen({super.key});

  @override
  ConsumerState<FarmerProfileScreen> createState() =>
      _FarmerProfileScreenState();
}

class _FarmerProfileScreenState extends ConsumerState<FarmerProfileScreen> {
  bool signingOut = false;

  Future<void> _editName() async {
    final current = ref.read(farmerIdentityProvider).asData?.value.name ?? '';
    final updatedName = await showDialog<String>(
      context: context,
      builder: (_) => _EditProfileNameDialog(initialName: current),
    );
    if (updatedName == null || !mounted) return;
    try {
      await ref.read(appRepositoryProvider).updateProfileName(updatedName);
      ref.read(sessionDraftStoreProvider).remove('profile/name');
      ref.invalidate(farmerIdentityProvider);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Your name could not be updated. Try again.'),
          ),
        );
      }
    }
  }

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out of BlueTrace?'),
        content: const Text(
          'Your farm and pond records will stay saved. Sign in again with the same credentials to see them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => signingOut = true);
    try {
      if (AppConfig.hasSupabase) {
        await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
      }
      ref.read(sessionDraftStoreProvider).expire();
      ref.invalidate(sessionDraftStoreProvider);
      // Drop account-scoped Riverpod results before another person signs in.
      // This does not delete any persisted local or server farm records.
      ref.invalidate(appRepositoryProvider);
      ref.invalidate(seedRepositoryProvider);
      ref.invalidate(seedFarmsProvider);
      ref.invalidate(seedPurchasesProvider);
      ref.invalidate(seedStocksProvider);
      if (mounted) context.go('/login');
    } on AuthException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not log out: ${error.message}')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not log out. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final identity = ref.watch(farmerIdentityProvider);
    return Scaffold(
      appBar: AppBar(
        leading: pageBackButton(context),
        titleSpacing: 0,
        title: const Text('Profile', style: PondPageDesign.title),
      ),
      bottomNavigationBar: const RoleNav(role: 'farmer', index: 4),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          children: [
            const Text(
              'Your account and farm preferences.',
              style: PondPageDesign.secondary,
            ),
            const SizedBox(height: 14),
            identity.when(
              loading: () => const PondPageCard(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: LinearProgressIndicator(),
                ),
              ),
              error: (_, _) => PondPageCard(
                child: Row(
                  children: [
                    const Icon(
                      Icons.person_outline,
                      size: 22,
                      color: AquaColors.brand,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Could not load account details',
                        style: PondPageDesign.value,
                      ),
                    ),
                    IconButton(
                      onPressed: () => ref.invalidate(farmerIdentityProvider),
                      tooltip: 'Retry',
                      icon: const Icon(Icons.refresh, size: 20),
                    ),
                  ],
                ),
              ),
              data: (farmer) => PondPageCard(
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: AquaColors.brandSoft,
                      child: Text(
                        _profileInitials(farmer.name),
                        style: const TextStyle(
                          fontFamily: 'Noto Sans',
                          fontSize: 16,
                          color: AquaColors.brand,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            farmer.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: PondPageDesign.section,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            farmer.farmName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: PondPageDesign.value,
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Farm workspace',
                            style: PondPageDesign.secondary,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _editName,
                      tooltip: 'Edit your name',
                      icon: const Icon(
                        Icons.edit_outlined,
                        size: 19,
                        color: AquaColors.brand,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            const PondPageSection('Farm & access'),
            const SizedBox(height: 10),
            PondPageCard(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                children: [
                  _SettingsRow(
                    'Farm settings',
                    Icons.water_outlined,
                    () => context.push('/farmer/farm-settings'),
                  ),
                  _SettingsRow(
                    'Team & permissions',
                    Icons.groups_outlined,
                    () => context.push('/farmer/team'),
                  ),
                  _SettingsRow(
                    'Price & privacy settings',
                    Icons.lock_outline,
                    () {},
                    last: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const PondPageSection('Preferences'),
            const SizedBox(height: 10),
            PondPageCard(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                children: [
                  _SettingsRow('Units', Icons.straighten_outlined, () {}),
                  _SettingsRow('Language', Icons.translate, () {}),
                  _SettingsRow(
                    'Notifications',
                    Icons.notifications_none,
                    () {},
                    last: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            OutlinedButton.icon(
              onPressed: signingOut ? null : _signOut,
              style: PondPageDesign.outlined.copyWith(
                minimumSize: const WidgetStatePropertyAll(Size.fromHeight(44)),
                foregroundColor: const WidgetStatePropertyAll(
                  AquaColors.danger,
                ),
                side: WidgetStatePropertyAll(
                  BorderSide(color: AquaColors.danger.withValues(alpha: .5)),
                ),
                textStyle: const WidgetStatePropertyAll(PondPageDesign.label),
              ),
              icon: signingOut
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.logout, size: 18),
              label: Text(signingOut ? 'Logging out…' : 'Log out'),
            ),
          ],
        ),
      ),
    );
  }
}

String _profileInitials(String name) {
  final words = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList();
  if (words.isEmpty) return 'F';
  if (words.length == 1) {
    return words.first.substring(0, 1).toUpperCase();
  }
  return '${words.first.substring(0, 1)}${words.last.substring(0, 1)}'
      .toUpperCase();
}

class _EditProfileNameDialog extends StatefulWidget {
  const _EditProfileNameDialog({required this.initialName});
  final String initialName;
  @override
  State<_EditProfileNameDialog> createState() => _EditProfileNameDialogState();
}

class _EditProfileNameDialogState extends State<_EditProfileNameDialog>
    with SessionDraftMixin<_EditProfileNameDialog> {
  @override
  String get sessionDraftKey => 'profile/name';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'controller': controller,
  };

  late final controller = TextEditingController(text: widget.initialName);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _save() {
    final name = controller.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit your name'),
    titleTextStyle: PondPageDesign.section.copyWith(fontSize: 16),
    content: TextField(
      controller: controller,
      autofocus: true,
      style: PondPageDesign.value,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _save(),
      textCapitalization: TextCapitalization.words,
      autofillHints: const [AutofillHints.name],
      decoration: PondPageDesign.input(
        'Your name',
      ).copyWith(labelText: 'Your name', labelStyle: PondPageDesign.label),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow(this.title, this.icon, this.onTap, {this.last = false});
  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final bool last;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(
        border: Border(
          bottom: last
              ? BorderSide.none
              : const BorderSide(color: AquaColors.line),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AquaColors.brand),
          const SizedBox(width: 10),
          Expanded(child: Text(title, style: PondPageDesign.value)),
          const Icon(Icons.chevron_right, size: 20, color: AquaColors.muted),
        ],
      ),
    ),
  );
}

class TeamScreen extends ConsumerWidget {
  const TeamScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => AquaPage(
    title: 'Team & permissions',
    eyebrow: 'Farm access',
    actions: [
      IconButton(
        onPressed: () => showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (c) => const _InviteMemberSheet(),
        ),
        icon: const Icon(Icons.person_add_alt),
        tooltip: 'Invite member',
      ),
    ],
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const AttentionCard(
          title: 'Privacy by default',
          detail:
              'Managers can record operations, but financial dashboards and buyer data stay hidden unless the owner explicitly grants access.',
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Invite managers and workers securely',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 5),
                Text(
                  'Invitation codes expire after 7 days and only work for the mobile number selected by the owner.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 14),
                FilledButton.tonalIcon(
                  onPressed: () => showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    showDragHandle: true,
                    builder: (c) => const _InviteMemberSheet(),
                  ),
                  icon: const Icon(Icons.group_add_outlined),
                  label: const Text('Create invitation'),
                ),
              ],
            ),
          ),
        ),
        const SectionTitle('Access model'),
        const Card(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                _TeamRow('Owner', 'All ponds', 'Financials + market'),
                _TeamRow(
                  'Manager',
                  'Assigned/all ponds',
                  'Operations by default',
                ),
                _TeamRow('Worker', 'Assigned ponds', 'Entry only', last: true),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _TeamRow extends StatelessWidget {
  const _TeamRow(this.name, this.detail, this.permission, {this.last = false});
  final String name, detail, permission;
  final bool last;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 15),
    decoration: BoxDecoration(
      border: Border(
        bottom: last
            ? BorderSide.none
            : const BorderSide(color: AquaColors.line),
      ),
    ),
    child: Row(
      children: [
        CircleAvatar(
          backgroundColor: AquaColors.brandSoft,
          child: Text(
            name[0],
            style: const TextStyle(
              color: AquaColors.brand,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(detail, style: Theme.of(context).textTheme.bodyMedium),
            ],
          ),
        ),
        Flexible(
          child: Text(
            permission,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AquaColors.muted,
            ),
          ),
        ),
      ],
    ),
  );
}

class _InviteMemberSheet extends ConsumerStatefulWidget {
  const _InviteMemberSheet();
  @override
  ConsumerState<_InviteMemberSheet> createState() => _InviteMemberSheetState();
}

class _InviteMemberSheetState extends ConsumerState<_InviteMemberSheet>
    with SessionDraftMixin<_InviteMemberSheet> {
  @override
  String get sessionDraftKey => 'farm/invitation';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'mobile': mobile,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String>('role', () => role, (value) => role = value),
    SessionDraftValue<bool>(
      'financials',
      () => financials,
      (value) => financials = value,
    ),
    SessionDraftValue<bool>('market', () => market, (value) => market = value),
  ];

  final mobile = TextEditingController();
  String role = 'MANAGER';
  bool financials = false, market = false, busy = false;
  String? code, error;
  Future<void> create() async {
    setState(() => busy = true);
    try {
      final c = await submitSessionDraft(
        () => ref
            .read(appRepositoryProvider)
            .createFarmInvitation(
              mobile: mobile.text.trim(),
              role: role,
              canViewFinancials: financials,
              canViewMarket: market,
            ),
      );
      clearSessionDraft();
      if (mounted) setState(() => code = c);
    } catch (e) {
      if (mounted) {
        setState(() => error = 'Invitation could not be created: $e');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      0,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 24,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          code == null ? 'Invite team member' : 'Invitation ready',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 8),
        if (code != null) ...[
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AquaColors.successSoft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                const Text(
                  'Share this code with the invited person',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  code!,
                  style: const TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'They must sign in with the invited mobile number. Code expires in 7 days.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AquaColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ] else ...[
          TextField(
            style: FormControlDesign.value,
            controller: mobile,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Member mobile number',
              hintText: '+91 98765 43210',
            ),
          ),
          const SizedBox(height: 12),
          AquaDropdownFormField<String>(
            initialValue: role,
            decoration: const InputDecoration(labelText: 'Role'),
            items: const [
              DropdownMenuItem(value: 'MANAGER', child: Text('Manager')),
              DropdownMenuItem(value: 'WORKER', child: Text('Worker')),
            ],
            onChanged: (v) => setState(() => role = v ?? role),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Can view farm financials'),
            subtitle: const Text('Off by default'),
            value: financials,
            onChanged: (v) => setState(() => financials = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Can use buyer marketplace'),
            subtitle: const Text('Off by default'),
            value: market,
            onChanged: (v) => setState(() => market = v),
          ),
          if (error != null)
            Text(
              error!,
              style: const TextStyle(
                color: AquaColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy ? null : create,
            child: Text(busy ? 'Creating…' : 'Create 7-day invitation'),
          ),
        ],
        if (code != null) ...[
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ],
    ),
  );
}

class FarmerDealScreen extends ConsumerStatefulWidget {
  const FarmerDealScreen({super.key, required this.buyerId});
  final String buyerId;
  @override
  ConsumerState<FarmerDealScreen> createState() => _FarmerDealScreenState();
}

class _FarmerDealScreenState extends ConsumerState<FarmerDealScreen>
    with SessionDraftMixin<FarmerDealScreen> {
  @override
  String get sessionDraftKey => 'farmer/deal/${widget.buyerId}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'count': count,
    'price': price,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String?>(
      'pondId',
      () => pondId,
      (value) => pondId = value,
    ),
    SessionDraftValue<String>(
      'paymentType',
      () => paymentType,
      (value) => paymentType = value,
    ),
  ];

  final count = TextEditingController(text: '40');
  final price = TextEditingController();
  String? pondId;
  String paymentType = 'SPOT';
  bool sent = false;
  bool busy = false;
  String? error;

  Future<void> send() async {
    final countValue = double.tryParse(count.text);
    final priceValue = double.tryParse(price.text);
    if (pondId == null ||
        countValue == null ||
        countValue <= 0 ||
        priceValue == null ||
        priceValue <= 0) {
      setState(
        () => error = 'Choose a pond and enter a valid count and price.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await submitSessionDraft(
        () => ref
            .read(appRepositoryProvider)
            .createDeal(
              pondId: pondId!,
              buyerId: widget.buyerId,
              expectedCount: countValue,
              indicativePrice: priceValue,
              paymentType: paymentType,
            ),
      );
      clearSessionDraft();
      ref.invalidate(farmerDealsProvider);
      if (mounted) setState(() => sent = true);
    } catch (exception) {
      if (mounted) {
        setState(() => error = 'Deal request could not be sent: $exception');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ponds =
        ref.watch(pondsProvider).asData?.value ?? const <PondSummary>[];
    final buyers =
        ref.watch(buyersProvider).asData?.value ?? const <BuyerSummary>[];
    final buyer = buyers.where((item) => item.id == widget.buyerId).firstOrNull;
    pondId ??= ponds.firstOrNull?.id;
    if (price.text.isEmpty && buyer?.prices.isNotEmpty == true) {
      price.text = buyer!.prices.values.first.toStringAsFixed(0);
    }
    return AquaPage(
      title: sent ? 'Request sent' : 'Request buyer',
      eyebrow:
          '${buyer?.companyName ?? 'Verified buyer'} · ${buyer == null ? 'Marketplace' : '${buyer.rating.toStringAsFixed(1)} ★'}',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (sent) ...[
            AttentionCard(
              title: 'Waiting for buyer confirmation',
              detail:
                  '${ponds.where((pond) => pond.id == pondId).firstOrNull?.name ?? 'The pond'} is now protected by the single-active-buyer rule. You can still browse other offers.',
            ),
            const SizedBox(height: 12),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AquaDropdownFormField<String>(
                    initialValue: pondId,
                    decoration: const InputDecoration(labelText: 'Pond'),
                    items: ponds
                        .map(
                          (pond) => DropdownMenuItem(
                            value: pond.id,
                            child: Text('${pond.name} · DOC ${pond.doc}'),
                          ),
                        )
                        .toList(),
                    onChanged: sent
                        ? null
                        : (value) => setState(() => pondId = value),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    style: FormControlDesign.value,
                    controller: count,
                    enabled: !sent,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Expected count',
                      suffixText: 'shrimp/kg',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    style: FormControlDesign.value,
                    controller: price,
                    enabled: !sent,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Indicative price',
                      prefixText: '₹ ',
                      suffixText: '/kg',
                      helperText: 'Stored as an immutable deal snapshot',
                    ),
                  ),
                  const SizedBox(height: 12),
                  AquaDropdownFormField<String>(
                    initialValue: paymentType,
                    decoration: const InputDecoration(
                      labelText: 'Payment terms',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'SPOT',
                        child: Text('Spot payment'),
                      ),
                      DropdownMenuItem(
                        value: 'DELAYED',
                        child: Text('Delayed payment'),
                      ),
                      DropdownMenuItem(
                        value: 'BOTH',
                        child: Text('Both / to be finalized'),
                      ),
                    ],
                    onChanged: sent
                        ? null
                        : (value) => setState(
                            () => paymentType = value ?? paymentType,
                          ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      error!,
                      style: const TextStyle(
                        color: AquaColors.danger,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (!sent)
                    FilledButton(
                      onPressed: busy || ponds.isEmpty ? null : send,
                      child: Text(busy ? 'Sending…' : 'Send deal request'),
                    )
                  else
                    OutlinedButton(
                      onPressed: () => context.go('/farmer/harvest-support'),
                      child: const Text('Contact harvest support'),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class HarvestScreen extends ConsumerStatefulWidget {
  const HarvestScreen({super.key, required this.harvestId});
  final String harvestId;
  @override
  ConsumerState<HarvestScreen> createState() => _HarvestScreenState();
}

class _HarvestScreenState extends ConsumerState<HarvestScreen>
    with SessionDraftMixin<HarvestScreen> {
  @override
  String get sessionDraftKey => 'farmer/harvest/${widget.harvestId}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'count': count,
    'weight': weight,
    'price': price,
    'notes': notes,
  };

  final count = TextEditingController();
  final weight = TextEditingController();
  final price = TextEditingController();
  final notes = TextEditingController();
  bool busy = false;
  bool submitted = false;
  String? message;

  Future<void> submit() async {
    final countValue = double.tryParse(count.text);
    final weightValue = double.tryParse(weight.text);
    final priceValue = double.tryParse(price.text);
    if (countValue == null ||
        countValue <= 0 ||
        weightValue == null ||
        weightValue <= 0 ||
        priceValue == null ||
        priceValue <= 0) {
      setState(
        () => message = 'Count, weight and price must all be positive numbers.',
      );
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await submitSessionDraft(
        () => ref
            .read(appRepositoryProvider)
            .submitHarvest(
              harvestId: widget.harvestId,
              count: countValue,
              weightKg: weightValue,
              pricePerKg: priceValue,
              notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
            ),
      );
      clearSessionDraft();
      ref.invalidate(farmerHarvestsProvider);
      if (mounted) {
        setState(() {
          submitted = true;
          message =
              'Your measurement is saved. The server will compare both parties independently.';
        });
      }
    } catch (exception) {
      if (mounted) setState(() => message = 'Submission failed: $exception');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> accept() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await ref
          .read(appRepositoryProvider)
          .acceptHarvest(harvestId: widget.harvestId);
      clearSessionDraft();
      ref.invalidate(farmerHarvestsProvider);
      if (mounted) {
        setState(
          () => message =
              'Finalization accepted. Revenue posts only after both parties confirm.',
        );
      }
    } catch (exception) {
      if (mounted) setState(() => message = 'Finalization failed: $exception');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final harvests =
        ref.watch(farmerHarvestsProvider).asData?.value ??
        const <HarvestSummary>[];
    final harvest = harvests
        .where((item) => item.id == widget.harvestId)
        .firstOrNull;
    final canFinalize =
        harvest?.status == 'MATCHED' ||
        harvest?.status == 'AWAITING_FINAL_ACCEPTANCE';
    return AquaPage(
      title: 'Harvest reconciliation',
      eyebrow: harvest == null
          ? 'Independent farmer measurement'
          : '${harvest.pondName} · ${harvest.counterparty}',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AttentionCard(
            title: canFinalize
                ? 'Measurements match'
                : 'Enter only your measured values',
            detail: canFinalize
                ? 'Review the matched submission, then accept finalization. Revenue posts after both confirmations.'
                : 'The buyer cannot edit your submission and you cannot edit theirs. The server reconciles both records.',
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextField(
                    style: FormControlDesign.value,
                    controller: count,
                    enabled: !canFinalize,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Count',
                      suffixText: 'shrimp/kg',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    style: FormControlDesign.value,
                    controller: weight,
                    enabled: !canFinalize,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Total harvested weight',
                      suffixText: 'kg',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    style: FormControlDesign.value,
                    controller: price,
                    enabled: !canFinalize,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Agreed price',
                      prefixText: '₹ ',
                      suffixText: '/kg',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    style: FormControlDesign.value,
                    controller: notes,
                    enabled: !canFinalize,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Notes (optional)',
                    ),
                  ),
                  if (message != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      message!,
                      style: TextStyle(
                        color:
                            message!.contains('failed') ||
                                message!.startsWith('Count')
                            ? AquaColors.danger
                            : AquaColors.success,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: busy
                          ? null
                          : canFinalize
                          ? accept
                          : submit,
                      child: Text(
                        busy
                            ? 'Saving…'
                            : canFinalize
                            ? 'Accept finalization'
                            : submitted
                            ? 'Update my submission'
                            : 'Submit harvest details',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SeedAgreementScreen extends ConsumerStatefulWidget {
  const SeedAgreementScreen({super.key, required this.agreementId});
  final String agreementId;
  @override
  ConsumerState<SeedAgreementScreen> createState() =>
      _SeedAgreementScreenState();
}

class _SeedAgreementScreenState extends ConsumerState<SeedAgreementScreen> {
  bool busy = false;
  String? message;

  Future<void> confirm() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await ref
          .read(appRepositoryProvider)
          .confirmSeedAgreement(agreementId: widget.agreementId);
      ref.invalidate(seedAgreementsProvider);
      if (mounted) {
        setState(
          () => message =
              'Your confirmation was recorded. The agreement locks after both parties confirm.',
        );
      }
    } catch (exception) {
      if (mounted) setState(() => message = 'Confirmation failed: $exception');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final agreements =
        ref.watch(seedAgreementsProvider).asData?.value ??
        const <SeedAgreementSummary>[];
    final agreement = agreements
        .where((item) => item.id == widget.agreementId)
        .firstOrNull;
    final total = (agreement?.purchasedSeed ?? 0) + (agreement?.bonusSeed ?? 0);
    return AquaPage(
      title: 'PL purchase',
      eyebrow: agreement?.counterparty ?? 'Verified hatchery purchase',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  _RecordRow(
                    title: 'Species',
                    detail: 'Confirmed source',
                    value: agreement == null
                        ? '—'
                        : agreement.species == Species.vannamei
                        ? 'Vannamei'
                        : 'Tiger',
                  ),
                  _RecordRow(
                    title: 'Purchased PL',
                    detail: 'PL',
                    value: NumberFormat.decimalPattern(
                      'en_IN',
                    ).format(agreement?.purchasedSeed ?? 0),
                  ),
                  _RecordRow(
                    title: 'Bonus PL',
                    detail: 'PL',
                    value: NumberFormat.decimalPattern(
                      'en_IN',
                    ).format(agreement?.bonusSeed ?? 0),
                  ),
                  _RecordRow(
                    title: 'Total received',
                    detail: 'Derived',
                    value: NumberFormat.decimalPattern('en_IN').format(total),
                  ),
                  _RecordRow(
                    title: 'Status',
                    detail: 'Both parties confirm independently',
                    value: agreement?.status ?? '—',
                    last: true,
                  ),
                ],
              ),
            ),
          ),
          if (message != null) ...[
            const SizedBox(height: 12),
            Text(
              message!,
              style: TextStyle(
                color: message!.startsWith('Confirmation failed')
                    ? AquaColors.danger
                    : AquaColors.success,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy || agreement?.status == 'CONFIRMED'
                ? null
                : confirm,
            child: Text(
              busy
                  ? 'Confirming…'
                  : agreement?.status == 'CONFIRMED'
                  ? 'Agreement confirmed'
                  : 'Confirm agreement',
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: agreement?.status == 'CONFIRMED'
                ? () => _allocateSeed(context, agreement!, total)
                : null,
            child: const Text('Stock a pond'),
          ),
        ],
      ),
    );
  }

  void _allocateSeed(
    BuildContext context,
    SeedAgreementSummary agreement,
    int total,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SeedAllocationSheet(agreement: agreement, total: total),
    );
  }
}

class _SeedAllocationSheet extends ConsumerStatefulWidget {
  const _SeedAllocationSheet({required this.agreement, required this.total});
  final SeedAgreementSummary agreement;
  final int total;
  @override
  ConsumerState<_SeedAllocationSheet> createState() =>
      _SeedAllocationSheetState();
}

class _SeedAllocationSheetState extends ConsumerState<_SeedAllocationSheet>
    with SessionDraftMixin<_SeedAllocationSheet> {
  @override
  String get sessionDraftKey => 'seed/allocate/${widget.agreement.id}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'quantity': quantity,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String?>(
      'pondId',
      () => pondId,
      (value) => pondId = value,
    ),
  ];

  final quantity = TextEditingController();
  String? pondId;
  bool busy = false;
  String? error;

  Future<void> allocate() async {
    final amount = int.tryParse(quantity.text);
    if (pondId == null ||
        amount == null ||
        amount <= 0 ||
        amount > widget.total) {
      setState(
        () =>
            error = 'Choose a pond and enter a quantity up to ${widget.total}.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await submitSessionDraft(
        () => ref
            .read(appRepositoryProvider)
            .allocateSeed(
              agreementId: widget.agreement.id,
              pondId: pondId!,
              quantity: amount,
            ),
      );
      clearSessionDraft();
      if (mounted) Navigator.pop(context);
    } catch (exception) {
      if (mounted) setState(() => error = 'Allocation failed: $exception');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ponds =
        ref.watch(pondsProvider).asData?.value ?? const <PondSummary>[];
    pondId ??= ponds.firstOrNull?.id;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Allocate seed to pond',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'You can split a confirmed agreement across several ponds. The server prevents over-allocation.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 18),
          AquaDropdownFormField<String>(
            initialValue: pondId,
            decoration: const InputDecoration(labelText: 'Pond'),
            items: ponds
                .map(
                  (pond) =>
                      DropdownMenuItem(value: pond.id, child: Text(pond.name)),
                )
                .toList(),
            onChanged: (value) => setState(() => pondId = value),
          ),
          const SizedBox(height: 12),
          TextField(
            style: FormControlDesign.value,
            controller: quantity,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'PL for this pond',
              helperText:
                  "Agreement total: ${NumberFormat.decimalPattern('en_IN').format(widget.total)}",
            ),
          ),
          if (error != null) ...[
            const SizedBox(height: 10),
            Text(
              error!,
              style: const TextStyle(
                color: AquaColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: busy || ponds.isEmpty ? null : allocate,
            child: Text(busy ? 'Allocating…' : 'Allocate seed'),
          ),
        ],
      ),
    );
  }
}
