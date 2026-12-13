import '../../../core/widgets/session_draft.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../../../app/theme.dart';
import '../../../core/data/reports_repository.dart';
import '../../../core/data/session_provider.dart';
import '../../../core/domain/cycle_report.dart';
import '../../../core/widgets/page_navigation.dart';
import 'cycle_report_tabs.dart';
import 'report_filters_sheet.dart';
import 'report_format.dart';
import 'report_pdf.dart';
import 'report_picker_design.dart';
import 'report_pond_groups.dart';
import 'report_studio_style.dart';
import 'reports_home.dart';
import '../../../core/widgets/form_control_design.dart';

export 'report_format.dart';

String reportError(Object error) => error is FormatException
    ? error.message
    : 'Reports could not be loaded. Check your connection and try again.';

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(reportsWorkspaceProvider);
    final back = pageBackButton(context);
    return Scaffold(
      backgroundColor: ReportsHomeStyle.background,
      appBar: AppBar(
        backgroundColor: ReportsHomeStyle.background,
        foregroundColor: ReportsHomeStyle.ink,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        toolbarHeight: 58,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.waves_rounded,
              size: 19,
              color: ReportsHomeStyle.primary,
            ),
            const SizedBox(width: 7),
            Text(
              'BlueTrace',
              style: ReportsHomeStyle.text(15, weight: const FontWeight(750)),
            ),
          ],
        ),
        leadingWidth: 64,
        leading: back == null
            ? null
            : Padding(
                padding: const EdgeInsets.fromLTRB(12, 5, 4, 5),
                child: Material(
                  color: ReportsHomeStyle.surface,
                  borderRadius: BorderRadius.circular(12),
                  child: back,
                ),
              ),
      ),
      body: SafeArea(
        child: workspace.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => _ReportError(
            message: reportError(e),
            onRetry: () {
              ref.invalidate(reportsWorkspaceProvider);
            },
          ),
          data: (data) {
            final saved = ref.watch(
              savedCycleReportsProvider(data.catalog.farmId),
            );
            return ReportsHomeContent(
              saved: saved,
              catalog: data.catalog,
              onCreate: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => ReportCyclePickerScreen(workspace: data),
                ),
              ),
              onOpen: (item) => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => ReportCyclePickerScreen(
                    workspace: data,
                    saved: item,
                    generateImmediately: true,
                  ),
                ),
              ),
              onAction: (item, action) =>
                  _savedAction(context, ref, data, item, action),
              onRefresh: () async {
                ref.invalidate(savedCycleReportsProvider(data.catalog.farmId));
                ref.invalidate(reportsWorkspaceProvider);
                await ref.read(reportsWorkspaceProvider.future);
              },
              onRetry: () => ref.invalidate(
                savedCycleReportsProvider(data.catalog.farmId),
              ),
              errorMessage: reportError,
            );
          },
        ),
      ),
    );
  }

  Future<void> _savedAction(
    BuildContext context,
    WidgetRef ref,
    ReportsWorkspace workspace,
    SavedCycleReport saved,
    String action,
  ) async {
    if (action == 'edit') {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) =>
              ReportCyclePickerScreen(workspace: workspace, saved: saved),
        ),
      );
      return;
    }
    final repository = ref.read(reportsRepositoryProvider);
    final farm = workspace.catalog.farmId;
    try {
      if (action == 'delete') {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Delete saved selection?'),
            content: Text(
              '“${saved.name}” will be removed. Your pond cycles and records stay unchanged.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep selection'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
        await repository.delete(farm, saved.id);
      } else {
        if (!context.mounted) return;
        final initialName = action == 'duplicate'
            ? '${saved.name.length > 53 ? saved.name.substring(0, 53) : saved.name} Copy'
            : saved.name;
        final draftStore = ref.read(sessionDraftStoreProvider);
        final name = await showReportNameDialog(context, initial: initialName);
        if (name == null) return;
        await repository.save(
          farm: farm,
          name: name,
          cycleIds: saved.cycleIds,
          filters: saved.filters,
          searchQuery: saved.searchQuery,
          id: action == 'rename' ? saved.id : null,
        );
        draftStore.remove('reports/name/$initialName');
      }
      ref.invalidate(savedCycleReportsProvider(farm));
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(reportError(error))));
      }
    }
  }
}

class ReportCyclePickerScreen extends ConsumerStatefulWidget {
  const ReportCyclePickerScreen({
    super.key,
    required this.workspace,
    this.saved,
    this.generateImmediately = false,
  });
  final ReportsWorkspace workspace;
  final SavedCycleReport? saved;
  final bool generateImmediately;
  @override
  ConsumerState<ReportCyclePickerScreen> createState() =>
      _ReportCyclePickerScreenState();
}

class _ReportCyclePickerScreenState
    extends ConsumerState<ReportCyclePickerScreen>
    with SessionDraftMixin<ReportCyclePickerScreen> {
  @override
  String get sessionDraftKey =>
      'reports/selection/${widget.workspace.catalog.farmId}/${widget.saved?.id ?? 'new'}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'query': query,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<Set<String>>('selected', () => Set<String>.of(selected), (
      value,
    ) {
      selected = value;
    }),
    SessionDraftValue<ReportFilters>(
      'filters',
      () => filters,
      (value) => filters = value,
    ),
    SessionDraftValue<SavedCycleReport?>(
      'saved',
      () => saved,
      (value) => saved = value,
    ),
  ];

  final query = TextEditingController();
  final cyclesScroll = ScrollController();
  late Set<String> selected;
  SavedCycleReport? saved;
  late String? account;
  ReportFilters filters = ReportFilters();
  bool busy = false;
  String? error;
  List<ReportCycle> get matching => widget.workspace.catalog.cycles
      .where(
        (c) =>
            filters.includes(c, widget.workspace.blocks) &&
            c.matchesSearch(query.text),
      )
      .toList();
  @override
  void initState() {
    super.initState();
    account = ref.read(authUserIdProvider);
    saved = widget.saved;
    selected = {...?saved?.cycleIds};
    filters = saved?.filters ?? ReportFilters();
    query.text = saved?.searchQuery ?? '';
    if (widget.generateImmediately) {
      WidgetsBinding.instance.addPostFrameCallback((_) => generate());
    }
  }

  @override
  void dispose() {
    query.dispose();
    cyclesScroll.dispose();
    super.dispose();
  }

  String get selectionCriteria {
    final parts = <String>[
      if (filters.from != null) 'Stocked from ${reportDate(filters.from!)}',
      if (filters.to != null) 'Stocked through ${reportDate(filters.to!)}',
      if (filters.blocks.isNotEmpty)
        'Blocks: ${widget.workspace.blocks.where((b) => filters.blocks.contains(b.id)).map((b) => b.name).join(', ')}',
      if (filters.ponds.isNotEmpty)
        'Ponds: ${widget.workspace.catalog.ponds.where((p) => filters.ponds.contains(p.id)).map((p) => p.name).join(', ')}',
      if (query.text.trim().isNotEmpty) 'Search: ${query.text.trim()}',
    ];
    return parts.isEmpty
        ? 'Fixed selection of cycle IDs; no discovery filters.'
        : 'Selection aids: ${parts.join('; ')}. Selections outside these filters may also be included. The cycle ID list defines this report.';
  }

  Future<void> generate() async {
    if (selected.isEmpty || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await ref
          .read(reportsRepositoryProvider)
          .generate(
            catalog: widget.workspace.catalog,
            cycleIds: selected,
            saved: saved,
          );
      if (!mounted || ref.read(authUserIdProvider) != account) return;
      setState(() => busy = false);
      ref.invalidate(
        savedCycleReportsProvider(widget.workspace.catalog.farmId),
      );
      final report = result.withSelectionCriteria(selectionCriteria);
      final workspace = widget.workspace;
      final reportFilters = filters;
      final reportSearch = query.text;
      final openedSavedReport = widget.generateImmediately;
      var latestSaved = saved;
      final route = MaterialPageRoute<void>(
        builder: (reportContext) => CycleReportScreen(
          result: report,
          filters: reportFilters,
          searchQuery: reportSearch,
          onEdit: openedSavedReport
              ? () => Navigator.pushReplacement(
                  reportContext,
                  MaterialPageRoute<void>(
                    builder: (_) => ReportCyclePickerScreen(
                      workspace: workspace,
                      saved: latestSaved,
                    ),
                  ),
                )
              : null,
          onSaved: (value) {
            latestSaved = value;
            if (mounted) {
              setState(() {
                saved = value;
                selected = value.cycleIds.toSet();
                clearSessionDraft();
              });
            }
          },
        ),
      );
      if (openedSavedReport) {
        await Navigator.pushReplacement(context, route);
      } else {
        await Navigator.push(context, route);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = reportError(e);
        });
      }
    }
  }

  Future<void> selectAll() async {
    final rows = matching;
    if (rows.isEmpty) return;
    if (rows.every((cycle) => selected.contains(cycle.id))) {
      setState(() => selected.removeAll(rows.map((cycle) => cycle.id)));
      return;
    }
    if (rows.length > 30) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Select ${rows.length} matching cycles?'),
          content: const Text(
            'This includes every matching cycle, including those further down the list.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('Select ${rows.length} cycles'),
            ),
          ],
        ),
      );
      if (!mounted || approved != true) return;
    }
    setState(() => selected.addAll(rows.map((c) => c.id)));
  }

  Future<void> review() async {
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SelectionReview(
        cycles: widget.workspace.catalog.cycles,
        selected: selected,
      ),
    );
    if (mounted && result != null) setState(() => selected = result);
  }

  Future<void> chooseFilters() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await showReportFilters(
      context: context,
      catalog: widget.workspace.catalog,
      blocks: widget.workspace.blocks,
      initial: filters,
    );
    if (mounted && result != null) {
      if (cyclesScroll.hasClients) cyclesScroll.jumpTo(0);
      setState(() => filters = result);
    }
  }

  Widget _discovery(List<ReportCycle> found, {bool padded = true}) {
    final ponds = found.map((c) => c.pond.id).toSet().length;
    return Padding(
      padding: EdgeInsets.fromLTRB(padded ? 20 : 0, 12, padded ? 20 : 0, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Select cycles to include in your report.',
            style: TextStyle(
              fontSize: 13,
              height: 1.6,
              color: ReportPickerColors.muted,
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final search = TextField(
                key: const ValueKey('report-cycle-search'),
                controller: query,
                onChanged: (_) {
                  if (cyclesScroll.hasClients) cyclesScroll.jumpTo(0);
                  setState(() {});
                },
                style: const TextStyle(
                  fontSize: 14,
                  color: ReportPickerColors.ink,
                ),
                decoration: FormControlDesign.search(
                  InputDecoration(
                    hintText: 'Search pond or cycle',
                    hintStyle: const TextStyle(color: ReportPickerColors.muted),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    prefixIcon: const Icon(
                      Icons.search,
                      size: 20,
                      color: ReportPickerColors.muted,
                    ),
                    suffixIcon: query.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              if (cyclesScroll.hasClients) {
                                cyclesScroll.jumpTo(0);
                              }
                              setState(() => query.clear());
                            },
                            icon: const Icon(Icons.close, size: 20),
                          ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: AquaColors.inputLine),
                    ),
                  ),
                ),
              );
              final filter = OutlinedButton.icon(
                key: const ValueKey('report-filters'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: ReportPickerColors.accent,
                  minimumSize: const Size(88, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  side: const BorderSide(color: AquaColors.inputLine),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: const TextStyle(
                    fontFamily: 'Noto Sans',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  backgroundColor: filters.hasFilters
                      ? AquaColors.brandSoft
                      : AquaColors.surface,
                ),
                onPressed: chooseFilters,
                icon: const Icon(Icons.tune, size: 18),
                label: const Text('Filters'),
              );
              if (constraints.maxWidth < 330 ||
                  MediaQuery.textScalerOf(context).scale(14) > 18) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [search, const SizedBox(height: 8), filter],
                );
              }
              return Row(
                children: [
                  Expanded(child: search),
                  const SizedBox(width: 10),
                  filter,
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  '$ponds ${ponds == 1 ? 'pond' : 'ponds'} · ${found.length} ${found.length == 1 ? 'cycle' : 'cycles'}',
                  key: const ValueKey('report-cycle-count'),
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.6,
                    color: ReportPickerColors.muted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                key: const ValueKey('report-select-all'),
                onPressed: found.isEmpty ? null : selectAll,
                style: TextButton.styleFrom(
                  foregroundColor: ReportPickerColors.accent,
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 8,
                  ),
                  textStyle: const TextStyle(
                    fontFamily: 'Noto Sans',
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: Text(
                  found.isNotEmpty &&
                          found.every((cycle) => selected.contains(cycle.id))
                      ? 'Deselect All'
                      : 'Select All',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _emptyCycles() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32),
    child: Center(
      child: Column(
        children: [
          const Icon(Icons.search, size: 32, color: AquaColors.brand),
          const SizedBox(height: 12),
          const Text(
            'No matching cycles',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          const Text(
            'Widen the filters or try another pond name. Your selections are kept.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AquaColors.muted),
          ),
          TextButton(
            onPressed: () => setState(() {
              filters = ReportFilters();
              query.clear();
            }),
            child: const Text('Show all cycles'),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (ref.watch(authUserIdProvider) != account) {
      return const Scaffold(
        body: SafeArea(
          child: Center(
            child: Text('Your session changed. Return to Reports.'),
          ),
        ),
      );
    }
    if (widget.generateImmediately) {
      return Scaffold(
        appBar: AppBar(title: Text(saved?.name ?? 'Report')),
        body: SafeArea(
          child: error == null
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 20),
                      Text('Bringing your cycle records together…'),
                    ],
                  ),
                )
              : _ReportError(message: error!, onRetry: generate),
        ),
      );
    }
    final found = matching, visible = found.map((c) => c.id).toSet();
    final hidden = selected.where((id) => !visible.contains(id)).length;
    return Scaffold(
      backgroundColor: ReportPickerColors.canvas,
      appBar: AppBar(
        backgroundColor: ReportPickerColors.canvas,
        title: Text(saved == null ? 'Choose Cycles' : 'Edit Report'),
      ),
      body: SafeArea(
        child: busy
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 20),
                    Text('Bringing your cycle records together…'),
                  ],
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final scrollToolbar =
                          constraints.maxHeight < 380 ||
                          MediaQuery.textScalerOf(context).scale(14) > 21;
                      final list = ReportPondGroups(
                        controller: cyclesScroll,
                        cycles: found,
                        blocks: widget.workspace.blocks,
                        selected: selected,
                        query: query.text,
                        filters: filters,
                        onCycleChanged: (id) => setState(() {
                          if (!selected.add(id)) selected.remove(id);
                        }),
                        header: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (scrollToolbar) _discovery(found, padded: false),
                            if (error != null) _Notice(error!),
                            if (hidden > 0)
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '$hidden selected ${hidden == 1 ? 'cycle is' : 'cycles are'} outside this view.',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AquaColors.muted,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: review,
                                    child: const Text('Review'),
                                  ),
                                ],
                              ),
                            if (found.isEmpty) _emptyCycles(),
                            const SizedBox(height: 12),
                          ],
                        ),
                      );
                      return Column(
                        children: [
                          if (!scrollToolbar) _discovery(found),
                          Expanded(child: list),
                        ],
                      );
                    },
                  ),
                ),
              ),
      ),
      bottomNavigationBar: busy
          ? null
          : SafeArea(
              top: false,
              child: Container(
                decoration: const BoxDecoration(
                  color: AquaColors.surface,
                  border: Border(
                    top: BorderSide(color: ReportPickerColors.rowLine),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (selected.isNotEmpty)
                          Row(
                            children: [
                              Expanded(
                                child: TextButton(
                                  onPressed: review,
                                  style: TextButton.styleFrom(
                                    foregroundColor: ReportPickerColors.accent,
                                    alignment: Alignment.centerLeft,
                                    padding: EdgeInsets.zero,
                                  ),
                                  child: const Row(
                                    children: [
                                      Flexible(child: Text('Review selected')),
                                      SizedBox(width: 4),
                                      Icon(Icons.chevron_right, size: 18),
                                    ],
                                  ),
                                ),
                              ),
                              TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: ReportPickerColors.accent,
                                ),
                                onPressed: () =>
                                    setState(() => selected.clear()),
                                child: const Text('Clear'),
                              ),
                            ],
                          ),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            key: const ValueKey('generate-cycle-report'),
                            onPressed: selected.isEmpty ? null : generate,
                            style: FilledButton.styleFrom(
                              backgroundColor: ReportPickerColors.accent,
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(50),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              disabledBackgroundColor: AquaColors.surfaceLow,
                              disabledForegroundColor: ReportPickerColors.muted,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: error == null
                                              ? 'Generate Report'
                                              : 'Retry report',
                                        ),
                                        WidgetSpan(
                                          alignment:
                                              PlaceholderAlignment.baseline,
                                          baseline: TextBaseline.alphabetic,
                                          child: Padding(
                                            padding: const EdgeInsets.only(
                                              left: 8,
                                            ),
                                            child: Text(
                                              '${selected.length}',
                                              // WidgetSpan applies the surrounding text scale.
                                              textScaler: TextScaler.noScaling,
                                              key: const ValueKey(
                                                'report-selected-count',
                                              ),
                                              semanticsLabel:
                                                  '${selected.length} ${selected.length == 1 ? 'cycle' : 'cycles'} selected',
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    key: const ValueKey(
                                      'generate-cycle-report-label',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Icon(Icons.arrow_forward),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _CycleChoice extends StatelessWidget {
  const _CycleChoice({
    required this.entry,
    required this.selected,
    required this.onChanged,
  });
  final ReportCycle entry;
  final bool selected;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: selected ? const Color(0xFFEDF7F8) : AquaColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? AquaColors.brand : AquaColors.line),
      ),
      child: InkWell(
        onTap: onChanged,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                semanticLabel:
                    '${entry.label}, stocked ${reportDate(entry.cycle.stockingDate)}',
                key: ValueKey('report-cycle-${entry.id}'),
                value: selected,
                onChanged: (_) => onChanged(),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${entry.pond.name} · Cycle ${entry.number}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        _CycleStatus(entry.cycle.isRunning),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${entry.cycle.stockingDate.year}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AquaColors.muted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Stocked ${DateFormat('dd MMM').format(entry.cycle.stockingDate)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AquaColors.muted,
                      ),
                    ),
                    Text(
                      entry.cycle.isRunning
                          ? 'Running · Harvest ${entry.cycle.harvestDate == null ? 'not recorded' : DateFormat('dd MMM').format(entry.cycle.harvestDate!)}'
                          : 'Closed ${entry.cycle.closedAt == null ? '—' : DateFormat('dd MMM').format(entry.cycle.closedAt!)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AquaColors.muted,
                      ),
                    ),
                    if (entry.pond.areaSquareMeters != null)
                      Text(
                        '${reportNumber(entry.pond.areaSquareMeters! / 4046.8564224)} acres',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AquaColors.muted,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _CycleStatus extends StatelessWidget {
  const _CycleStatus(this.running);
  final bool running;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
    decoration: BoxDecoration(
      color: running ? AquaColors.brandSoft : AquaColors.successSoft,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          running ? Icons.schedule : Icons.check,
          size: 12,
          color: running ? AquaColors.brandStrong : AquaColors.success,
        ),
        const SizedBox(width: 4),
        Text(
          running ? 'Running' : 'Completed',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: running ? AquaColors.brandStrong : AquaColors.success,
          ),
        ),
      ],
    ),
  );
}

class _SelectionReview extends StatefulWidget {
  const _SelectionReview({required this.cycles, required this.selected});
  final List<ReportCycle> cycles;
  final Set<String> selected;
  @override
  State<_SelectionReview> createState() => _SelectionReviewState();
}

class _SelectionReviewState extends State<_SelectionReview>
    with SessionDraftMixin<_SelectionReview> {
  @override
  String get sessionDraftKey =>
      'reports/review/${(widget.selected.toList()..sort()).join(',')}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'draftSearch': draftSearch,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String>('query', () => query, (value) => query = value),
    SessionDraftValue<Set<String>>('selected', () => Set<String>.of(selected), (
      value,
    ) {
      selected = value;
    }),
  ];

  final draftSearch = TextEditingController();

  late Set<String> selected;
  String query = '';
  @override
  void initState() {
    super.initState();
    selected = {...widget.selected};
  }

  @override
  void dispose() {
    draftSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.cycles
            .where((c) => widget.selected.contains(c.id))
            .toList(),
        found = widget.cycles
            .where(
              (c) => widget.selected.contains(c.id) && c.matchesSearch(query),
            )
            .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Selected cycles',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => selected.clear()),
                    child: const Text('Clear all'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                style: FormControlDesign.value,
                controller: draftSearch,
                onChanged: (s) => setState(() => query = s),
                decoration: FormControlDesign.search(
                  const InputDecoration(
                    hintText: 'Find a selected pond',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
              ),
            ),
            if (widget.selected.length > all.length)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '${widget.selected.length - all.length} unavailable cycles will be excluded.',
                ),
              ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(20),
                itemCount: found.length,
                itemBuilder: (_, i) => _CycleChoice(
                  entry: found[i],
                  selected: selected.contains(found[i].id),
                  onChanged: () => setState(() {
                    if (!selected.add(found[i].id)) {
                      selected.remove(found[i].id);
                    }
                  }),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    clearSessionDraft();
                    Navigator.pop(context, selected);
                  },
                  child: Text('Done · ${selected.length} selected'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CycleReportScreen extends ConsumerStatefulWidget {
  const CycleReportScreen({
    super.key,
    required this.result,
    this.filters,
    this.searchQuery = '',
    this.onSaved,
    this.onEdit,
  });
  final ReportFilters? filters;
  final String searchQuery;
  final ValueChanged<SavedCycleReport>? onSaved;
  final VoidCallback? onEdit;
  final CycleReportResult result;
  @override
  ConsumerState<CycleReportScreen> createState() => _CycleReportScreenState();
}

class _CycleReportScreenState extends ConsumerState<CycleReportScreen> {
  late CycleReportResult report;
  String? savedId, name, account;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    report = widget.result;
    savedId = report.savedId;
    name = report.name;
    account = ref.read(authUserIdProvider);
  }

  Future<void> save() async {
    final initialName = name ?? '';
    final draftStore = ref.read(sessionDraftStoreProvider);
    final value = await showReportNameDialog(context, initial: initialName);
    if (value == null || !mounted) return;
    try {
      final saved = await ref
          .read(reportsRepositoryProvider)
          .save(
            farm: report.farmId,
            name: value,
            cycleIds: report.cycleIds,
            filters: widget.filters,
            searchQuery: widget.searchQuery,
            id: savedId,
          );
      draftStore.remove('reports/name/$initialName');
      if (!mounted) return;
      setState(() {
        savedId = saved.id;
        name = saved.name;
      });
      widget.onSaved?.call(saved);
      ref.invalidate(savedCycleReportsProvider(report.farmId));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Selection saved.')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(reportError(e))));
      }
    }
  }

  Future<void> export(bool share) async {
    setState(() => busy = true);
    try {
      final bytes = await buildCycleReportPdf(report, title: name);
      if (!mounted || ref.read(authUserIdProvider) != account) return;
      final filename =
          'BlueTrace-report-${DateFormat('yyyy-MM-dd-HHmm').format(report.generatedAt)}.pdf';
      if (share) {
        if (!mounted) return;
        final box = context.findRenderObject() as RenderBox?;
        await Printing.sharePdf(
          bytes: bytes,
          filename: filename,
          bounds: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        );
      } else {
        await Printing.layoutPdf(name: filename, onLayout: (_) async => bytes);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('The PDF could not be opened. Please retry.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> regenerate() async {
    setState(() => busy = true);
    try {
      final catalog = await ref.read(reportsRepositoryProvider).catalog();
      final result = await ref
          .read(reportsRepositoryProvider)
          .generate(catalog: catalog, cycleIds: report.cycleIds);
      if (mounted) {
        setState(
          () => report = result.withSelectionCriteria(report.selectionCriteria),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(reportError(e))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(authUserIdProvider) != account) {
      return const Scaffold(
        body: SafeArea(
          child: Center(
            child: Text('Your session changed. Return to Reports.'),
          ),
        ),
      );
    }
    final r = report;
    final base = Theme.of(context);
    return Theme(
      data: base.copyWith(
        scaffoldBackgroundColor: ReportStudioStyle.surface,
        textTheme: base.textTheme.apply(fontFamily: 'Manrope'),
        primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'Manrope'),
      ),
      child: DefaultTabController(
        length: 3,
        child: Scaffold(
          backgroundColor: ReportStudioStyle.surface,
          appBar: AppBar(
            backgroundColor: ReportStudioStyle.surface,
            surfaceTintColor: Colors.transparent,
            titleTextStyle: ReportStudioStyle.text(19, weight: FontWeight.w800),
            leading: pageBackButton(context),
            title: Text(name?.isNotEmpty == true ? name! : 'Cycle report'),
            actions: [
              PopupMenuButton<String>(
                enabled: !busy,
                tooltip: 'Report actions',
                onSelected: (value) {
                  if (value == 'edit') {
                    final edit = widget.onEdit;
                    if (edit == null) {
                      Navigator.pop(context);
                    } else {
                      edit();
                    }
                  }
                  if (value == 'regenerate') regenerate();
                  if (value == 'share') export(true);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit Report')),
                  PopupMenuItem(value: 'regenerate', child: Text('Regenerate')),
                  PopupMenuItem(value: 'share', child: Text('Share PDF')),
                ],
              ),
            ],
          ),
          body: SafeArea(
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.farmName,
                            style: ReportStudioStyle.text(
                              12,
                              weight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          SizedBox(
                            width: double.infinity,
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 16,
                              runSpacing: 4,
                              children: [
                                Text(
                                  '${r.cycles.length} ${r.cycles.length == 1 ? 'cycle' : 'cycles'} · ${r.pondCount} ${r.pondCount == 1 ? 'pond' : 'ponds'}',
                                  style: ReportStudioStyle.text(
                                    11,
                                    color: ReportStudioStyle.muted,
                                  ),
                                ),
                                Text(
                                  reportDate(r.generatedAt),
                                  style: ReportStudioStyle.text(
                                    11,
                                    color: ReportStudioStyle.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    TabBar(
                      isScrollable:
                          MediaQuery.textScalerOf(context).scale(14) > 20,
                      tabAlignment:
                          MediaQuery.textScalerOf(context).scale(14) > 20
                          ? TabAlignment.start
                          : TabAlignment.fill,
                      dividerColor: AquaColors.line,
                      indicatorColor: ReportStudioStyle.primary,
                      indicatorSize: TabBarIndicatorSize.tab,
                      labelColor: AquaColors.brand,
                      unselectedLabelColor: AquaColors.muted,
                      labelStyle: ReportStudioStyle.text(
                        13,
                        weight: FontWeight.w800,
                      ),
                      tabs: const [
                        Tab(
                          key: ValueKey('report-tab-overview'),
                          text: 'Overview',
                        ),
                        Tab(key: ValueKey('report-tab-feed'), text: 'Feed'),
                        Tab(key: ValueKey('report-tab-cycles'), text: 'Cycles'),
                      ],
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          ReportOverviewTab(report: r),
                          ReportFeedTab(report: r),
                          ReportCyclesTab(report: r),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Container(
              decoration: const BoxDecoration(
                color: AquaColors.surface,
                border: Border(top: BorderSide(color: AquaColors.line)),
              ),
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final buttons = [
                          OutlinedButton.icon(
                            key: const ValueKey('save-cycle-report'),
                            onPressed: busy ? null : save,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                              textStyle: ReportStudioStyle.text(
                                11,
                                weight: FontWeight.w800,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: const Icon(Icons.bookmark_border, size: 18),
                            label: Text(
                              savedId == null ? 'Save selection' : 'Save',
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: busy ? null : () => export(false),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                              textStyle: ReportStudioStyle.text(
                                11,
                                weight: FontWeight.w800,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: const Icon(Icons.download_outlined, size: 18),
                            label: Text(busy ? 'Preparing…' : 'Download PDF'),
                          ),
                        ];
                        if (constraints.maxWidth < 340 ||
                            MediaQuery.textScalerOf(context).scale(14) > 20) {
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              buttons[0],
                              const SizedBox(height: 8),
                              buttons[1],
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: buttons[0]),
                            const SizedBox(width: 9),
                            Expanded(child: buttons[1]),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AquaColors.warningSoft,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, size: 18, color: AquaColors.warning),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(
              fontSize: 12,
              color: AquaColors.warning,
              height: 1.6,
            ),
          ),
        ),
      ],
    ),
  );
}

class _ReportError extends StatelessWidget {
  const _ReportError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}

Future<String?> showReportNameDialog(
  BuildContext context, {
  required String initial,
}) => showDialog<String>(
  context: context,
  builder: (_) => _ReportNameDialog(initial),
);

class _ReportNameDialog extends StatefulWidget {
  const _ReportNameDialog(this.initial);
  final String initial;
  @override
  State<_ReportNameDialog> createState() => _ReportNameDialogState();
}

class _ReportNameDialogState extends State<_ReportNameDialog>
    with SessionDraftMixin<_ReportNameDialog> {
  @override
  String get sessionDraftKey => 'reports/name/${widget.initial}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'controller': controller,
  };

  late final controller = TextEditingController(text: widget.initial);
  String? error;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Save selection'),
    content: TextField(
      style: FormControlDesign.value,
      key: const ValueKey('report-selection-name'),
      controller: controller,
      autofocus: true,
      maxLength: 60,
      decoration: InputDecoration(
        labelText: 'Report name',
        hintText: 'e.g. My pond comparison',
        errorText: error,
      ),
      onChanged: (_) {
        if (error != null) setState(() => error = null);
      },
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final name = controller.text.trim();
          if (name.isEmpty) {
            setState(() => error = 'Enter a name for this selection.');
          } else {
            Navigator.pop(context, name);
          }
        },
        child: const Text('Save'),
      ),
    ],
  );
}
