import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/data/nursery_shifting_repository.dart';
import '../../core/data/pond_cycle_history_repository.dart';
import '../../core/data/pond_preparation_provider.dart';
import '../../core/data/pond_preparation_history_model.dart';
import '../../core/data/pond_overview_repository.dart';
import '../../core/data/running_pond_cycle_provider.dart';
import '../../core/data/quick_input_repository.dart';
import '../../core/data/seed_repository.dart';
import '../../core/data/pond_expenses_repository.dart';
import '../../core/data/reports_repository.dart';
import 'cycle_overview_content.dart';
import '../../core/models/models.dart';
import '../../core/domain/pond_history_phase.dart';
import '../../core/widgets/page_navigation.dart';
import 'farmer_screens.dart' as farmer;
import 'pond_history_tables.dart';
import 'pond_history_harvest.dart';
import 'pond_history_other_expenses.dart';
import 'pond_history_nursery.dart';
import 'quick_input_screen.dart'
    show
        QuickInputScreen,
        QuickInputKind,
        PondInputStockingLock,
        refreshQuickRecords;

const _historyBrand = AquaColors.brand;
const _historySoft = AquaColors.brandSoft;
const _historyLine = AquaColors.line;
const _historyInk = AquaColors.ink;

class _HistoryDestination {
  const _HistoryDestination(this.title, this.description);
  final String title, description;
}

String _recordTitle(int index) => switch (index) {
  0 => 'Feed',
  1 => 'Treatment',
  3 => 'Sampling',
  5 => 'Microbiology Reports',
  6 => 'Harvest',
  _ => _destinations[index].title,
};

const _destinations = <_HistoryDestination>[
  _HistoryDestination('Feed Record', 'Daily feed and weekly totals'),
  _HistoryDestination(
    'Medicine Records',
    'Total applications used in the pond',
  ),
  _HistoryDestination(
    'Check Tray Records',
    'Every day check tray observations',
  ),
  _HistoryDestination(
    'Shrimp Count Record',
    'Shrimp counts and DOC from the start',
  ),
  _HistoryDestination('Water Reports', 'Pond water reports'),
  _HistoryDestination('Microbiology Reports', 'Pond microbiology reports'),
  _HistoryDestination('Harvest', 'Full and partial harvest details'),
  _HistoryDestination('Nursery Shifting', 'Nursery-to-pond transfer records'),
  _HistoryDestination('Expenses', 'Other expenses saved for this cycle'),
];

const _historyRecordOrder = [0, 1, 8, 2, 3, 4, 5, 6, 7];
int _historyTabIndex(int record) =>
    _historyRecordOrder.indexOf(record.clamp(0, _destinations.length - 1));

/// Opens the feed record immediately; users swipe or tap the tabs for the
/// other pond records.
class PondHistoryScreen extends ConsumerStatefulWidget {
  const PondHistoryScreen({super.key, required this.pondId});
  final String pondId;
  @override
  ConsumerState<PondHistoryScreen> createState() => _PondHistoryScreenState();
}

class _PondHistoryScreenState extends ConsumerState<PondHistoryScreen> {
  @override
  Widget build(BuildContext context) {
    final pond = ref
        .watch(farmer.pondsProvider)
        .asData
        ?.value
        .where((p) => p.id == widget.pondId)
        .firstOrNull;
    final running = pond == null
        ? ref.watch(runningPondCycleProvider(widget.pondId))
        : null;
    final inactive = pond != null
        ? pond.cycleClosed || !pond.isStocked
        : running?.asData != null && running!.asData!.value == null;
    if (inactive) {
      return _PreparationHistoryTabs(pondId: widget.pondId, pond: pond);
    }
    return PondHistoryDetailScreen(pondId: widget.pondId);
  }
}

/// Pending preparation uses the same record pages as a running pond, without
/// inventing a crop or reading the previous closed crop's records.
class _PreparationHistoryTabs extends ConsumerStatefulWidget {
  const _PreparationHistoryTabs({required this.pondId, required this.pond});
  final String pondId;
  final PondSummary? pond;

  @override
  ConsumerState<_PreparationHistoryTabs> createState() =>
      _PreparationHistoryTabsState();
}

class _PreparationHistoryTabsState
    extends ConsumerState<_PreparationHistoryTabs>
    with WidgetsBindingObserver {
  static const available = {1, 8, 4, 5};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(pondPreparationHistoryProvider(widget.pondId));
      ref.invalidate(farmer.pondsProvider);
    }
  }

  Future<void> _edit(QuickInputKind kind, DateTime date, {String? id}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PageNavigation(
          path: '/farmer/quick-input/${kind.name}',
          child: QuickInputScreen(
            kind: kind,
            initialPondId: widget.pondId,
            initialDate: date,
            initialRecordId: id,
            returnAfterSave: true,
          ),
        ),
      ),
    );
    if (!mounted) return;
    ref.invalidate(pondPreparationHistoryProvider(widget.pondId));
    refreshQuickRecords(ref, widget.pondId);
  }

  Widget? _editMenu(int index, Map<String, dynamic>? data) {
    if (data?['can_write_records'] != true || index == 1) return null;
    final (section, dateKey, kind) = switch (index) {
      8 => ('expenses', 'expense_date', QuickInputKind.expenses),
      4 => ('water_reports', 'report_date', QuickInputKind.water),
      _ => ('microbiology_reports', 'report_date', QuickInputKind.vibrio),
    };
    final rows = (data?[section] as List? ?? const []).whereType<Map>().toList()
      ..sort((a, b) => '${b[dateKey]}'.compareTo('${a[dateKey]}'));
    if (rows.isEmpty) return null;
    return Align(
      alignment: Alignment.centerRight,
      child: PopupMenuButton<int>(
        tooltip: 'Edit record',
        onSelected: (i) => _edit(
          kind,
          DateTime.parse(rows[i][dateKey] as String),
          id: rows[i]['id'] as String?,
        ),
        itemBuilder: (_) => [
          for (final (i, row) in rows.indexed)
            PopupMenuItem(
              value: i,
              child: Text(
                '${DateFormat('dd MMM yyyy').format(DateTime.parse(row[dateKey] as String))}'
                '${index == 8 ? ' · ${row['daily_input_type'] ?? 'Expense'}' : ''}',
              ),
            ),
        ],
        child: const Padding(
          padding: EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.edit_outlined, size: 16, color: AquaColors.brand),
              SizedBox(width: 6),
              Text(
                'Edit record',
                style: TextStyle(color: AquaColors.brand, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = pondPreparationHistoryProvider(widget.pondId);
    final result = ref.watch(provider);
    final data = result.asData?.value;
    final preparing =
        (data?['preparation_record_count'] as num?)?.toInt() ??
        widget.pond?.preparationRecordCount ??
        0;
    final subtitle =
        '${widget.pond?.name ?? 'Pond'} · ${preparing > 0 ? 'Pond Preparation' : 'Ready'}';
    final history = result.whenData(preparationRecordHistory);
    void retry() => ref.invalidate(provider);
    Future<void> refresh() async {
      retry();
      try {
        await ref.read(provider.future);
      } catch (_) {
        /* The page shows retry. */
      }
    }

    return DefaultTabController(
      length: _historyRecordOrder.length,
      initialIndex: _historyTabIndex(1),
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: _historyAppBar(context, subtitle),
        body: Column(
          children: [
            Container(
              width: double.infinity,
              color: AquaColors.background,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: const Text(
                'Start: —  ·  Harvest: —',
                style: TextStyle(fontSize: 11, color: AquaColors.muted),
              ),
            ),
            Material(
              color: Colors.white,
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                indicatorColor: _historyBrand,
                indicatorWeight: 3,
                labelColor: _historyBrand,
                unselectedLabelColor: AquaColors.muted,
                labelStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
                unselectedLabelStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
                dividerColor: _historyLine,
                tabs: [
                  for (final index in _historyRecordOrder)
                    Tab(
                      key: ValueKey('preparation-history-tab-$index'),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_recordTitle(index)),
                          if (!available.contains(index)) ...[
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.lock_outline_rounded,
                              size: 14,
                              semanticLabel: 'Available after stocking',
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  for (final index in _historyRecordOrder)
                    if (!available.contains(index))
                      PondInputStockingLock(
                        name: _recordTitle(index),
                        onStartCycle: () => context.push(
                          '/farmer/quick-input/start-cycle?pond=${widget.pondId}',
                        ),
                      )
                    else
                      _HistoryDetailTab(
                        index: index,
                        pondId: widget.pondId,
                        feedViewStorageId: '${widget.pondId}:preparation',
                        pond: widget.pond,
                        preparation: true,
                        editRecords: _editMenu(index, data),
                        history: history,
                        onRefresh: refresh,
                        onRetry: retry,
                        onEditTreatment:
                            data?['can_write_records'] == true &&
                                history.asData?.value.applications.isNotEmpty ==
                                    true
                            ? (entry) => _edit(
                                QuickInputKind.treatment,
                                entry.date,
                                id: entry.id,
                              )
                            : null,
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

PreferredSizeWidget _historyAppBar(BuildContext context, String pondName) =>
    AppBar(
      leading: pageBackButton(context),
      backgroundColor: _historyBrand,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      toolbarHeight: 78,
      titleSpacing: 8,
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarColor: _historyBrand,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Pond History',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            pondName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );

/// Detail pages share one horizontal tab controller, so both the tab strip and
/// the page body can be swiped to reach every record area.
class PondHistoryDetailScreen extends ConsumerStatefulWidget {
  const PondHistoryDetailScreen({
    super.key,
    required this.pondId,
    this.initialIndex = 0,
    this.cycleId,
    this.initialOverview = false,
  });
  final String pondId;
  final String? cycleId;
  final int initialIndex;
  final bool initialOverview;

  @override
  ConsumerState<PondHistoryDetailScreen> createState() =>
      _PondHistoryDetailScreenState();
}

class _PondHistoryDetailScreenState
    extends ConsumerState<PondHistoryDetailScreen>
    with WidgetsBindingObserver {
  bool _harvestBusy = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (widget.cycleId != null) {
        ref.invalidate(
          pondCycleHistoryProvider((
            pondId: widget.pondId,
            cycleId: widget.cycleId!,
          )),
        );
      } else {
        invalidateRunningPondCycle(ref, widget.pondId);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _editRecord({
    required String cycleId,
    required DateTime date,
    required QuickInputKind kind,
    String? recordId,
  }) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PageNavigation(
          path: '/farmer/quick-input/${kind.name}',
          child: QuickInputScreen(
            initialPondId: widget.pondId,
            initialCycleId: cycleId,
            initialDate: date,
            initialRecordId: recordId,
            kind: kind,
            returnAfterSave: true,
          ),
        ),
      ),
    );
    if (saved != true || !mounted) return;
    refreshQuickRecords(ref, widget.pondId);
    ref.invalidate(runningPondCycleProvider(widget.pondId));
    ref.invalidate(runningPondValuationProvider(widget.pondId));
    if (kind == QuickInputKind.harvest) {
      ref.invalidate(pondExpensesProvider(widget.pondId));
      ref.invalidate(reportsRepositoryProvider);
    }
    // Preserve this route's controller and PageStorage while its data refreshes.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: kind == QuickInputKind.harvest
            ? SnackBarBehavior.floating
            : SnackBarBehavior.fixed,
        margin: kind == QuickInputKind.harvest
            ? const EdgeInsets.fromLTRB(16, 0, 16, 130)
            : null,
        content: Text(switch (kind) {
          QuickInputKind.feed => 'Feed updated',
          QuickInputKind.tray => 'Check tray observations updated',
          QuickInputKind.harvest => 'Harvest updated',
          _ => 'Treatment updated',
        }),
      ),
    );
  }

  Future<void> _deleteHarvest(
    PondHarvestHistoryEntry harvest,
    String cycleId,
  ) async {
    if (_harvestBusy) return;
    setState(() => _harvestBusy = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Delete Harvest Record?'),
          content: const Text(
            'This removes the harvest record and updates the cycle’s harvest weight and revenue.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey('confirm-delete-history-harvest'),
              style: FilledButton.styleFrom(backgroundColor: AquaColors.danger),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Okay'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final ponds = await ref.read(quickPondsProvider.future);
      if (!mounted) return;
      final pond = ponds
          .where((p) => p.id == widget.pondId && p.active)
          .firstOrNull;
      if (pond == null) {
        throw const FormatException(
          'This pond cycle is unavailable. Refresh History.',
        );
      }
      await ref.read(quickInputRepositoryProvider).deleteHarvest(
        QuickPond({...pond.data, 'current_crop_id': cycleId}),
        {
          'id': harvest.id,
          'crop_id': harvest.cropId ?? cycleId,
          'pond_id': pond.id,
          'updated_at': harvest.revision,
          'harvest_date': seedDate(harvest.date),
          'is_partial': harvest.isPartial,
          'weight_kg': harvest.weightKg,
          'count_per_kg': harvest.countPerKg,
          'notes': harvest.notes,
          'source': harvest.source,
        },
      );
      if (!mounted) return;
      refreshQuickRecords(ref, widget.pondId);
      invalidateRunningPondCycle(ref, widget.pondId);
      ref.invalidate(pondExpensesProvider(widget.pondId));
      ref.invalidate(reportsRepositoryProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(16, 0, 16, 130),
          content: Text('Harvest record deleted'),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 130),
            content: Text(e is FormatException ? e.message : '$e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _harvestBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pond = ref
        .watch(farmer.pondsProvider)
        .asData
        ?.value
        .where((item) => item.id == widget.pondId)
        .firstOrNull;
    final cycleKey = widget.cycleId == null
        ? null
        : (pondId: widget.pondId, cycleId: widget.cycleId!);
    final archive = cycleKey == null
        ? null
        : ref.watch(pondCycleHistoryProvider(cycleKey));
    final running = cycleKey == null
        ? ref.watch(runningPondCycleProvider(widget.pondId))
        : null;
    final savedCycle = archive?.asData?.value ?? running?.asData?.value;
    if (running?.asData != null && savedCycle == null) {
      return Scaffold(
        appBar: _historyAppBar(context, pond?.name ?? 'Pond'),
        body: const Center(
          child: Text('No running cycle. Start a cycle to see its records.'),
        ),
      );
    }
    final history = archive != null
        ? archive.whenData((data) => data.history)
        : running!.whenData(
            (data) =>
                data?.history ??
                const PondHistory(
                  feedEntries: [],
                  applications: [],
                  counts: [],
                ),
          );
    Future<void> refresh() async {
      if (cycleKey == null) {
        invalidateRunningPondCycle(ref, widget.pondId);
        await ref.read(runningPondCycleProvider(widget.pondId).future);
      } else {
        ref.invalidate(pondCyclesProvider(widget.pondId));
        ref.invalidate(pondCycleHistoryProvider(cycleKey));
        await ref.read(pondCycleHistoryProvider(cycleKey).future);
      }
    }

    void retry() {
      if (cycleKey == null) {
        invalidateRunningPondCycle(ref, widget.pondId);
      } else {
        ref.invalidate(pondCyclesProvider(widget.pondId));
        ref.invalidate(pondCycleHistoryProvider(cycleKey));
      }
    }

    final selectedCycle = savedCycle?.cycle;
    final cycleMetadata = selectedCycle == null
        ? null
        : ref.watch(pondCyclesProvider(widget.pondId)).asData?.value;
    final yearlyNumber = cycleMetadata == null
        ? null
        : yearlyPondCycleNumbers(cycleMetadata)[selectedCycle?.id];
    // Missing metadata must not substitute a lifetime number or block records.
    final subtitle = selectedCycle == null
        ? pond?.name ?? 'Pond'
        : yearlyNumber == null
        ? '${pond?.name ?? 'Pond'} · ${_date(selectedCycle.stockingDate)}'
        : '${pond?.name ?? 'Pond'} · Cycle $yearlyNumber · ${selectedCycle.stockingDate.year}';
    return DefaultTabController(
      key: ValueKey(
        'history-tabs:${widget.pondId}:${widget.cycleId ?? 'running'}:'
        '${widget.initialOverview}:${widget.initialIndex}',
      ),
      length: _destinations.length + (cycleKey == null ? 0 : 1),
      initialIndex: cycleKey == null
          ? _historyTabIndex(widget.initialIndex)
          : widget.initialOverview
          ? 0
          : _historyTabIndex(widget.initialIndex) + 1,
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: _historyAppBar(context, subtitle),
        body: Column(
          children: [
            if (selectedCycle != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                color: AquaColors.background,
                child: Text(
                  'Start: ${_date(selectedCycle.stockingDate)}  ·  Harvest: ${selectedCycle.harvestDate == null ? (selectedCycle.isRunning ? 'Not harvested' : 'Not recorded') : _date(selectedCycle.harvestDate!)}',
                  style: const TextStyle(fontSize: 11, color: AquaColors.muted),
                ),
              ),
            Material(
              color: Colors.white,
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                indicatorColor: _historyBrand,
                indicatorWeight: 3,
                labelColor: _historyBrand,
                unselectedLabelColor: AquaColors.muted,
                labelStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
                unselectedLabelStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
                dividerColor: _historyLine,
                tabs: [
                  if (cycleKey != null) const Tab(text: 'Overview'),
                  for (final i in _historyRecordOrder)
                    Tab(text: _recordTitle(i)),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  if (cycleKey != null)
                    _CycleOverviewTab(
                      archive: archive!,
                      onRefresh: refresh,
                      onRetry: retry,
                    ),
                  for (final index in _historyRecordOrder)
                    _HistoryDetailTab(
                      index: index,
                      pondId: widget.pondId,
                      feedViewStorageId:
                          '${widget.pondId}:${widget.cycleId ?? savedCycle?.cycle.id ?? 'running'}',
                      pond: cycleKey == null ? pond : null,
                      history: history,
                      archive: savedCycle,
                      onEditFeed:
                          selectedCycle?.isRunning == true && pond != null
                          ? (date) => _editRecord(
                              cycleId: selectedCycle!.id,
                              date: date,
                              kind: QuickInputKind.feed,
                            )
                          : null,
                      onEditTreatment:
                          selectedCycle?.isRunning == true && pond != null
                          ? (entry) => _editRecord(
                              cycleId: selectedCycle!.id,
                              date: entry.date,
                              kind: QuickInputKind.treatment,
                            )
                          : null,
                      onEditTray:
                          selectedCycle?.isRunning == true && pond != null
                          ? (date) => _editRecord(
                              cycleId: selectedCycle!.id,
                              date: date,
                              kind: QuickInputKind.tray,
                            )
                          : null,
                      onRefresh: () async {
                        try {
                          await refresh();
                        } catch (_) {}
                      },
                      onEditHarvest:
                          selectedCycle?.isRunning == true && pond != null
                          ? (entry) => _editRecord(
                              cycleId: selectedCycle!.id,
                              date: entry.date,
                              kind: QuickInputKind.harvest,
                              recordId: entry.id,
                            )
                          : null,
                      onDeleteHarvest:
                          selectedCycle?.isRunning == true && pond != null
                          ? (entry) => _deleteHarvest(entry, selectedCycle!.id)
                          : null,
                      harvestActionsEnabled: !_harvestBusy,
                      onRetry: retry,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CycleOverviewTab extends StatelessWidget {
  const _CycleOverviewTab({
    required this.archive,
    required this.onRefresh,
    required this.onRetry,
  });
  final AsyncValue<PondCycleArchive> archive;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => archive.when(
    skipLoadingOnRefresh: false,
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (error, _) => Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              error is FormatException
                  ? error.message
                  : 'This cycle is unavailable. Please try again.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    ),
    data: (data) => RefreshIndicator(
      onRefresh: () async {
        try {
          await onRefresh();
        } catch (_) {
          // The provider presents its error and retry action.
        }
      },
      child: ListView(
        key: const PageStorageKey('cycle-history-overview'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 28),
        children: [CycleOverviewContent(archive: data)],
      ),
    ),
  );
}

class _HistoryDetailTab extends StatelessWidget {
  const _HistoryDetailTab({
    required this.index,
    required this.pondId,
    required this.feedViewStorageId,
    required this.pond,
    required this.history,
    required this.onRefresh,
    required this.onRetry,
    this.archive,
    this.preparation = false,
    this.editRecords,
    this.onEditFeed,
    this.onEditTreatment,
    this.onEditTray,
    this.onEditHarvest,
    this.onDeleteHarvest,
    this.harvestActionsEnabled = true,
  });
  final PondCycleArchive? archive;
  final bool preparation;
  final Widget? editRecords;
  final int index;
  final String pondId;
  final String feedViewStorageId;
  final PondSummary? pond;
  final AsyncValue<PondHistory> history;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetry;
  final ValueChanged<DateTime>? onEditFeed;
  final ValueChanged<PondApplicationHistoryEntry>? onEditTreatment;
  final ValueChanged<DateTime>? onEditTray;
  final ValueChanged<PondHarvestHistoryEntry>? onEditHarvest;
  final Future<void> Function(PondHarvestHistoryEntry)? onDeleteHarvest;
  final bool harvestActionsEnabled;

  @override
  Widget build(BuildContext context) => history.when(
    skipLoadingOnRefresh: false,
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (error, _) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Pond history is unavailable right now.'),
            const SizedBox(height: 8),
            SelectableText(
              '$error',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    ),
    data: (data) => RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        key: PageStorageKey('pond-history-detail-$index'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 28),
        children: [
          if (index != 0 && index != 8) ...[
            Text(
              _recordTitle(index),
              style: const TextStyle(
                color: _historyInk,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              preparation
                  ? 'Records saved during pond preparation'
                  : archive != null
                  ? 'Records saved for this cycle'
                  : _destinations[index].description,
              style: const TextStyle(color: AquaColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 16),
          ] else if (index == 0) ...[
            _FeedHistoryTotal(history: data, archive: archive),
            const SizedBox(height: 16),
          ],
          ?editRecords,
          if (_unavailableForTab(index, data).isNotEmpty)
            _HistoryNotice(
              '${_unavailableForTab(index, data).join(', ')} need the latest database update. Saved records available below are still shown.',
            ),
          if (preparation && index == 8)
            PondHistoryOtherExpenses(
              history: data,
              emptyMessage: 'No preparation expenses recorded yet.',
            )
          else if (archive != null && index == 7)
            _SelectedCycleNursery(archive: archive!, pondId: pondId)
          else if (!preparation &&
              const {1, 4, 5, 8}.contains(index) &&
              (archive?.cycle.stockingDate ?? data.currentCropStartDate) !=
                  null)
            _HistoryPhaseTables(
              index: index,
              history: data,
              stockingDate:
                  archive?.cycle.stockingDate ?? data.currentCropStartDate!,
              onEditTreatment: onEditTreatment,
            )
          else
            _detailFor(
              index,
              pond,
              data,
              trayCount: archive?.cycle.checkTrayCount,
              feedViewStorageId: feedViewStorageId,
              compactFeedLayout: true,
              onEditFeed: onEditFeed,
              onEditTreatment: onEditTreatment,
              onEditTray: onEditTray,
              onEditHarvest: onEditHarvest,
              onDeleteHarvest: onDeleteHarvest,
              harvestActionsEnabled: harvestActionsEnabled,
            ),
        ],
      ),
    ),
  );
}

class _HistoryPhaseTables extends StatelessWidget {
  const _HistoryPhaseTables({
    required this.index,
    required this.history,
    required this.stockingDate,
    this.onEditTreatment,
  });
  final int index;
  final PondHistory history;
  final DateTime stockingDate;
  final ValueChanged<PondApplicationHistoryEntry>? onEditTreatment;

  @override
  Widget build(BuildContext context) {
    final before = pondHistoryInPhase(
      history,
      stockingDate: stockingDate,
      preparation: true,
    );
    final hasPreparation = switch (index) {
      1 => before.applications.isNotEmpty,
      4 => before.waterReports.isNotEmpty,
      5 => before.vibrioReports.isNotEmpty,
      8 =>
        before.financials?.expenses.any((e) => e.dailyInputType != null) ==
            true,
      _ => false,
    };
    if (!hasPreparation) {
      return _detailFor(index, null, history, onEditTreatment: onEditTreatment);
    }
    final during = pondHistoryInPhase(
      history,
      stockingDate: stockingDate,
      preparation: false,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _HistoryPhaseHeading('Pond Preparation', 'preparation'),
        _detailFor(index, null, before, onEditTreatment: onEditTreatment),
        const SizedBox(height: 20),
        const _HistoryPhaseHeading('During cycle', 'during'),
        _detailFor(index, null, during, onEditTreatment: onEditTreatment),
      ],
    );
  }
}

class _HistoryPhaseHeading extends StatelessWidget {
  const _HistoryPhaseHeading(this.title, this.phase);
  final String title, phase;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Flexible(
            child: Text(
              title,
              key: ValueKey('pond-history-section-$phase'),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AquaColors.ink,
              ),
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(child: Divider(color: AquaColors.line)),
        ],
      ),
    ),
  );
}

class _FeedHistoryTotal extends StatelessWidget {
  const _FeedHistoryTotal({required this.history, required this.archive});
  final PondHistory history;
  final PondCycleArchive? archive;

  @override
  Widget build(BuildContext context) {
    final carried = pondHistoryCarriedFeedKg(history);
    final shifted = pondHistoryTransferredOutFeedKg(history);
    final previous = archive?.cycle.previousFeedKg ?? 0;
    final through = archive?.cycle.previousFeedThrough;
    final recorded = history.feedEntries
        .where((entry) => through == null || entry.date.isAfter(through))
        .fold<double>(0, (sum, entry) => sum + entry.quantityKg);
    final sources = history.feedTransfers
        .where((entry) => entry.incoming)
        .map((entry) => entry.otherPondName.trim())
        .where((name) => name.isNotEmpty)
        .toSet();
    final hasBreakdown = previous > 0 || carried > 0 || shifted > 0;
    return Container(
      key: const ValueKey('cycle-feed-total-summary'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _historyLine),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                flex: 3,
                child: Text(
                  'Total Feed Used',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: Text(
                  '${_number(archive?.totalFeedUsed ?? pondHistoryTotalFeedKg(history))} kg',
                  key: const ValueKey('feed-history-total-value'),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 22,
                    color: _historyBrand,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          if (hasBreakdown) ...[
            const Padding(
              padding: EdgeInsets.only(top: 10, bottom: 6),
              child: Divider(height: 1),
            ),
            _FeedHistorySummaryLine(
              'Feed recorded in pond',
              '${_number(recorded)} kg',
            ),
          ],
          if (previous > 0)
            _FeedHistorySummaryLine('Previous feed', '${_number(previous)} kg'),
          if (carried > 0)
            _FeedHistorySummaryLine(
              sources.length == 1
                  ? 'Transferred from ${sources.single}'
                  : 'Feed transferred in',
              '+${_number(carried)} kg',
            ),
          if (shifted > 0)
            _FeedHistorySummaryLine(
              'Feed shifted out',
              '−${_number(shifted)} kg',
            ),
        ],
      ),
    );
  }
}

class _FeedHistorySummaryLine extends StatelessWidget {
  const _FeedHistorySummaryLine(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(
          flex: 3,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, color: AquaColors.muted),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 12,
              color: AquaColors.muted,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    ),
  );
}

List<String> _unavailableForTab(int index, PondHistory history) {
  final labels = switch (index) {
    0 => ['Feed details', 'Nursery transfers'],
    1 => ['Treatment dates and types'],
    2 => ['Feeding tray'],
    4 => ['Water reports'],
    5 => ['Vibrio reports'],
    6 => ['Pond harvests', 'Crop cycles', 'Seed stocking'],
    _ => <String>[],
  };
  return history.unavailableSections.where(labels.contains).toList();
}

Widget _detailFor(
  int index,
  PondSummary? pond,
  PondHistory history, {
  int? trayCount,
  String? feedViewStorageId,
  bool compactFeedLayout = false,
  ValueChanged<DateTime>? onEditFeed,
  ValueChanged<PondApplicationHistoryEntry>? onEditTreatment,
  ValueChanged<DateTime>? onEditTray,
  ValueChanged<PondHarvestHistoryEntry>? onEditHarvest,
  Future<void> Function(PondHarvestHistoryEntry)? onDeleteHarvest,
  bool harvestActionsEnabled = true,
}) => switch (index) {
  0 => PondFeedWeeklyTables(
    history: history,
    viewStorageId: feedViewStorageId,
    compactLayout: compactFeedLayout,
    onEditDate: onEditFeed,
  ),
  1 => PondTreatmentWeeklyTables(history: history, onEdit: onEditTreatment),
  2 => PondTrayWeeklyTables(
    history: history,
    trayCount: trayCount ?? pond?.checkTrayCount ?? 0,
    viewStorageId: feedViewStorageId,
    onEditDate: onEditTray,
  ),
  3 => PondSamplingTable(history: history),
  4 => PondWaterMatrix(history: history),
  5 => PondMicrobiologyMatrix(history: history),
  6 => PondHarvestRecords(
    history: history,
    onEdit: onEditHarvest,
    onDelete: onDeleteHarvest,
    actionsEnabled: harvestActionsEnabled,
  ),
  8 => PondHistoryOtherExpenses(history: history),
  _ => const _HistoryEmpty('No records are available.'),
};

class _SelectedCycleNursery extends StatelessWidget {
  const _SelectedCycleNursery({required this.archive, required this.pondId});
  final String pondId;
  final PondCycleArchive archive;
  @override
  Widget build(BuildContext context) {
    if (archive.transfers.isEmpty) {
      return const _HistoryEmpty(
        'No nursery transfers recorded for this cycle.',
      );
    }
    return PondNurseryHistoryCards(
      pondId: pondId,
      records: [
        for (final row in archive.transfers)
          NurseryTransfer.fromRow({
            ...row,
            'culture_origin_date':
                (archive.cycle.cultureOriginDate ?? archive.cycle.stockingDate)
                    .toIso8601String(),
          }),
      ],
    );
  }
}

class _HistoryEmpty extends StatelessWidget {
  const _HistoryEmpty(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: _historySoft,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      message,
      style: const TextStyle(color: _historyInk, fontSize: 13),
    ),
  );
}

class _HistoryNotice extends StatelessWidget {
  const _HistoryNotice(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AquaColors.warningSoft,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, size: 19, color: AquaColors.warning),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(color: _historyInk, fontSize: 13),
          ),
        ),
      ],
    ),
  );
}

String _date(DateTime date) => DateFormat('dd MMM yyyy').format(date);
String _number(num value, {int decimals = 2}) =>
    value.toStringAsFixed(decimals).replaceFirst(RegExp(r'\.?0+$'), '');
