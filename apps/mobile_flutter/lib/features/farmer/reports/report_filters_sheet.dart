import '../../../core/widgets/session_draft.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/theme.dart';
import '../../../core/domain/cycle_report.dart';
import '../../../core/domain/pond_organization.dart';
import '../../../core/widgets/form_control_design.dart';

Future<ReportFilters?> showReportFilters({
  required BuildContext context,
  required ReportCatalog catalog,
  required List<PondBlock> blocks,
  required ReportFilters initial,
}) => showModalBottomSheet<ReportFilters>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  enableDrag: false,
  showDragHandle: false,
  backgroundColor: AquaColors.background,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  builder: (_) =>
      ReportFiltersSheet(catalog: catalog, blocks: blocks, initial: initial),
);

class ReportFiltersSheet extends StatefulWidget {
  const ReportFiltersSheet({
    super.key,
    required this.catalog,
    required this.blocks,
    required this.initial,
  });
  final ReportCatalog catalog;
  final List<PondBlock> blocks;
  final ReportFilters initial;
  @override
  State<ReportFiltersSheet> createState() => _ReportFiltersSheetState();
}

enum _Page { filters, blocks, ponds }

class _ReportFiltersSheetState extends State<ReportFiltersSheet>
    with SessionDraftMixin<ReportFiltersSheet> {
  @override
  String get sessionDraftKey => 'reports/filters/${widget.catalog.farmId}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'search': search,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<DateTime>('from', () => from, (value) => from = value),
    SessionDraftValue<DateTime>('to', () => to, (value) => to = value),
    SessionDraftValue<bool>(
      'dateFilterActive',
      () => dateFilterActive,
      (value) => dateFilterActive = value,
    ),
    SessionDraftValue<Set<String>>('blocks', () => Set<String>.of(blocks), (
      value,
    ) {
      blocks = value;
    }),
    SessionDraftValue<Set<String>>('ponds', () => Set<String>.of(ponds), (
      value,
    ) {
      ponds = value;
    }),
    SessionDraftValue<Set<String>>('pending', () => Set<String>.of(pending), (
      value,
    ) {
      pending = value;
    }),
    SessionDraftValue<_Page>('page', () => page, (value) => page = value),
  ];

  late DateTime from, to;
  late bool dateFilterActive;
  List<PondBlock> get availableBlocks =>
      widget.catalog.populatedBlocks(widget.blocks);
  late Set<String> blocks, ponds;
  Set<String> pending = {};
  _Page page = _Page.filters;
  final search = TextEditingController();
  String? notice;
  DateTime get first => widget.catalog.cycles.isEmpty
      ? today
      : reportDay(
          widget.catalog.cycles
              .map((c) => c.cycle.stockingDate)
              .reduce((a, b) => a.isBefore(b) ? a : b),
        );
  DateTime get today {
    final india = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    return DateTime(india.year, india.month, india.day);
  }

  @override
  void initState() {
    super.initState();
    dateFilterActive = widget.initial.from != null || widget.initial.to != null;
    from = widget.initial.from ?? first;
    to = widget.initial.to ?? today;
    blocks = {...widget.initial.blocks};
    ponds = {...widget.initial.ponds};
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  ReportFilters get filters => ReportFilters(
    from: dateFilterActive ? from : null,
    to: dateFilterActive ? to : null,
    blocks: blocks,
    ponds: ponds,
  );
  List<ReportCycle> get matching => widget.catalog.cycles
      .where((c) => filters.includes(c, availableBlocks))
      .toList();
  List<ReportPond> get availablePonds {
    final ids = widget.catalog.cycles
        .where((c) => filters.includes(c, availableBlocks, ignorePonds: true))
        .map((c) => c.pond.id)
        .toSet();
    return widget.catalog.ponds.where((p) => ids.contains(p.id)).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  void open(_Page next) => setState(() {
    page = next;
    pending = {...(next == _Page.blocks ? blocks : ponds)};
    search.clear();
  });
  void back() => setState(() {
    page = _Page.filters;
    search.clear();
  });
  void prunePonds() {
    final allowed = availablePonds.map((p) => p.id).toSet();
    final kept = ponds.intersection(allowed);
    if (kept.length != ponds.length) {
      ponds = kept;
      notice = 'Pond choices updated for these filters.';
    }
  }

  void confirmChoices() => setState(() {
    if (page == _Page.blocks) {
      blocks = {...pending};
      prunePonds();
    } else {
      ponds = {...pending};
    }
    page = _Page.filters;
    search.clear();
  });
  Future<void> chooseDate(bool isFrom) async {
    final chosen = await showGeneralDialog<DateTime>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cancel date',
      barrierColor: Colors.black.withValues(alpha: .18),
      transitionDuration: MediaQuery.of(context).disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 140),
      pageBuilder: (dialogContext, _, _) => _ReportDateDialog(
        initial: isFrom ? from : to,
        other: isFrom ? to : from,
        isFrom: isFrom,
        firstYear: math.min(first.year, today.year - 10),
        lastYear: math.max(today.year + 5, to.year),
      ),
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
    if (!mounted || chosen == null) return;
    setState(() {
      dateFilterActive = true;
      if (isFrom) {
        from = chosen;
      } else {
        to = chosen;
      }
      prunePonds();
    });
  }

  Widget dateField(bool isFrom) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(isFrom ? 'From' : 'To', style: FormControlDesign.value),
      const SizedBox(height: 6),
      Semantics(
        label: '${isFrom ? 'From' : 'To'} stocking date',
        button: true,
        child: OutlinedButton(
          key: ValueKey(isFrom ? 'report-stock-from' : 'report-stock-to'),
          style: FormControlDesign.date.copyWith(
            foregroundColor: const WidgetStatePropertyAll(AquaColors.ink),
            backgroundColor: const WidgetStatePropertyAll(Colors.white),
            side: const WidgetStatePropertyAll(
              BorderSide(color: AquaColors.line),
            ),
          ),
          onPressed: () => chooseDate(isFrom),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  DateFormat('dd MMM yyyy').format(isFrom ? from : to),
                ),
              ),
              const Icon(Icons.calendar_today_outlined, size: 18),
            ],
          ),
        ),
      ),
    ],
  );
  String summary(_Page target) {
    final selected = target == _Page.blocks ? blocks : ponds;
    if (selected.isEmpty) return '';
    if (selected.length > 1) return '${selected.length} selected';
    return target == _Page.blocks
        ? availableBlocks
                  .where((b) => b.id == selected.first)
                  .firstOrNull
                  ?.name ??
              '1 selected'
        : widget.catalog.ponds
                  .where((p) => p.id == selected.first)
                  .firstOrNull
                  ?.name ??
              '1 selected';
  }

  Widget navigationRow(_Page target) {
    final detail = summary(target);
    final stackDetail =
        target == _Page.ponds ||
        MediaQuery.textScalerOf(context).scale(14) > 19;
    final defaultDetail = target == _Page.ponds ? 'All ponds' : 'All blocks';
    return InkWell(
      key: ValueKey(
        target == _Page.blocks ? 'report-select-blocks' : 'report-select-ponds',
      ),
      onTap: () => open(target),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              Icon(
                target == _Page.blocks
                    ? Icons.grid_view_outlined
                    : Icons.water_outlined,
                size: 20,
                color: AquaColors.brand,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      target == _Page.blocks ? 'Select Blocks' : 'Select Ponds',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AquaColors.ink,
                      ),
                    ),
                    if (stackDetail) ...[
                      const SizedBox(height: 3),
                      Text(
                        detail.isEmpty ? defaultDetail : detail,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AquaColors.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!stackDetail) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 100),
                  child: Text(
                    detail.isEmpty ? 'All blocks' : detail,
                    textAlign: TextAlign.right,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AquaColors.muted,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 12),
              const Icon(
                Icons.arrow_forward,
                color: AquaColors.brand,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final available = math.max(
      0.0,
      media.size.height - media.padding.top - media.viewInsets.bottom,
    );
    final height = math.min(media.size.height * .65, available);
    final short = height < 330 * math.max(1, media.textScaler.scale(14) / 14);
    final main = page == _Page.filters;
    final pondCount = matching.map((cycle) => cycle.pond.id).toSet().length;
    return PopScope(
      canPop: main,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !main) back();
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: SizedBox(
          key: const ValueKey('report-filter-sheet'),
          height: height,
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                const SizedBox(height: 8),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    main ? 20 : 6,
                    short
                        ? 2
                        : main
                        ? 14
                        : 8,
                    8,
                    8,
                  ),
                  child: Row(
                    children: [
                      if (!main)
                        IconButton(
                          key: const ValueKey('report-choice-back'),
                          tooltip: 'Back to filters',
                          onPressed: back,
                          icon: const Icon(Icons.arrow_back),
                        ),
                      Expanded(
                        child: Text(
                          main
                              ? 'Filter Cycles'
                              : page == _Page.blocks
                              ? 'Select Blocks'
                              : 'Select Ponds',
                          style: const TextStyle(
                            fontSize: 20,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: AquaColors.ink,
                          ),
                        ),
                      ),
                      if (main) ...[
                        TextButton(
                          onPressed: () => setState(() {
                            dateFilterActive = false;
                            from = first;
                            to = today;
                            blocks = {};
                            ponds = {};
                            notice = null;
                          }),
                          child: const Text('Reset'),
                        ),
                        IconButton(
                          tooltip: 'Close filters',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(
                            Icons.close,
                            color: AquaColors.muted,
                          ),
                        ),
                      ] else if (!short && page == _Page.blocks)
                        TextButton(
                          onPressed: pending.isEmpty
                              ? null
                              : () => setState(() => pending = {}),
                          child: const Text('Clear'),
                        ),
                    ],
                  ),
                ),
                if (main)
                  Expanded(
                    child: SingleChildScrollView(
                      key: const ValueKey('report-filter-content'),
                      primary: false,
                      padding: EdgeInsets.fromLTRB(18, short ? 10 : 16, 18, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            key: const ValueKey('report-stocking-panel'),
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 18,
                            ),
                            decoration: BoxDecoration(
                              color: AquaColors.surface,
                              border: Border.all(color: AquaColors.line),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Stocked Between',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w400,
                                    color: AquaColors.ink,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    if (media.textScaler.scale(14) > 19 ||
                                        constraints.maxWidth < 280) {
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          dateField(true),
                                          const SizedBox(height: 8),
                                          dateField(false),
                                        ],
                                      );
                                    }
                                    return Row(
                                      children: [
                                        Expanded(child: dateField(true)),
                                        const SizedBox(width: 8),
                                        Expanded(child: dateField(false)),
                                      ],
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          Material(
                            key: const ValueKey('report-scope-panel'),
                            color: AquaColors.surface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: const BorderSide(color: AquaColors.line),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              child: Column(
                                children: [
                                  if (availableBlocks.isNotEmpty) ...[
                                    navigationRow(_Page.blocks),
                                    const Divider(height: 1),
                                  ],
                                  navigationRow(_Page.ponds),
                                ],
                              ),
                            ),
                          ),
                          if (notice != null)
                            Text(
                              notice!,
                              style: const TextStyle(
                                fontSize: 11,
                                color: AquaColors.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  )
                else ...[
                  if (!short && page == _Page.blocks)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: choiceSearch(),
                    ),
                  if (!short && page == _Page.blocks)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              page == _Page.blocks
                                  ? '${availableBlocks.length} blocks with ponds'
                                  : '${availablePonds.length} ponds available',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AquaColors.muted,
                              ),
                            ),
                          ),
                          Text(
                            '${DateFormat('dd MMM').format(from)}–${DateFormat('dd MMM').format(to)}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AquaColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (!short && page == _Page.ponds)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: pondChoicesHeader(),
                    ),
                  Expanded(
                    child: choices(
                      includeSearch: short && page == _Page.blocks,
                      includePondHeader: short && page == _Page.ponds,
                    ),
                  ),
                ],
                Container(
                  decoration: main
                      ? null
                      : const BoxDecoration(
                          border: Border(
                            top: BorderSide(color: AquaColors.line),
                          ),
                        ),
                  padding: EdgeInsets.fromLTRB(18, short ? 6 : 12, 18, 20),
                  child: main
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!short) ...[
                              Text(
                                '${matching.length} ${matching.length == 1 ? 'cycle' : 'cycles'} · $pondCount ${pondCount == 1 ? 'pond' : 'ponds'}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w400,
                                  color: AquaColors.muted,
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                key: const ValueKey('report-apply-filters'),
                                onPressed: () {
                                  clearSessionDraft();
                                  Navigator.pop(
                                    context,
                                    ReportFilters(
                                      from: from == first && to == today
                                          ? null
                                          : from,
                                      to: from == first && to == today
                                          ? null
                                          : to,
                                      blocks: blocks,
                                      ponds: ponds,
                                    ),
                                  );
                                },
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48),
                                  shape: const StadiumBorder(),
                                ),
                                label: Text(
                                  'Show ${matching.length} ${matching.length == 1 ? 'cycle' : 'cycles'}',
                                ),
                                icon: const Icon(Icons.arrow_forward),
                                iconAlignment: IconAlignment.end,
                              ),
                            ),
                          ],
                        )
                      : short
                      ? Row(
                          children: [
                            Expanded(
                              child: Text(
                                pending.isEmpty
                                    ? 'All available'
                                    : '${pending.length} selected',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            FilledButton(
                              key: const ValueKey('report-choice-ok'),
                              onPressed: confirmChoices,
                              child: const Text('OK'),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              pending.isEmpty
                                  ? 'All available ${page == _Page.blocks ? 'blocks' : 'ponds'}'
                                  : '${pending.length} selected',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                key: const ValueKey('report-choice-ok'),
                                onPressed: confirmChoices,
                                label: const Text('OK'),
                                icon: const Icon(Icons.check),
                                iconAlignment: IconAlignment.end,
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

  Widget choiceSearch() => TextField(
    style: FormControlDesign.value,
    key: const ValueKey('report-choice-search'),
    controller: search,
    onChanged: (_) => setState(() {}),
    decoration: FormControlDesign.search(
      InputDecoration(
        hintText: page == _Page.blocks ? 'Find a block' : 'Find a pond',
        prefixIcon: const Icon(Icons.search),
        isDense: true,
      ),
    ),
  );

  Widget pondChoicesHeader() {
    final ids = availablePonds.map((pond) => pond.id).toSet();
    final allSelected = ids.isNotEmpty && ids.every(pending.contains);
    final firstFormat = from.year == to.year ? 'dd MMM' : 'dd MMM yyyy';
    final range =
        '${DateFormat(firstFormat).format(from)} – ${DateFormat('dd MMM yyyy').format(to)}';
    const summaryStyle = TextStyle(
      fontSize: 13,
      height: 1.4,
      fontWeight: FontWeight.w400,
      color: AquaColors.ink,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
      child: Column(
        children: [
          Row(
            key: const ValueKey('report-pond-summary'),
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                flex: 3,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    range,
                    key: const ValueKey('report-pond-stocking-range'),
                    maxLines: 1,
                    softWrap: false,
                    style: summaryStyle,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${ids.length} ${ids.length == 1 ? 'pond' : 'ponds'}',
                    key: const ValueKey('report-available-pond-count'),
                    maxLines: 1,
                    softWrap: false,
                    style: summaryStyle.copyWith(fontSize: 14),
                  ),
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const ValueKey('report-pond-select-all'),
              onPressed: ids.isEmpty
                  ? null
                  : () => setState(() => pending = allSelected ? {} : ids),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 44),
                textStyle: Theme.of(context).textTheme.labelLarge!.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              child: Text(allSelected ? 'Clear selection' : 'Select All'),
            ),
          ),
        ],
      ),
    );
  }

  Widget choices({
    required bool includeSearch,
    bool includePondHeader = false,
  }) {
    final isBlocks = page == _Page.blocks;
    final query = isBlocks ? search.text.trim().toLowerCase() : '';
    final hasHeader = includeSearch || includePondHeader;
    final candidates = isBlocks
        ? availableBlocks
              .where((b) => b.name.toLowerCase().contains(query))
              .map((b) {
                final eligible = widget.catalog.cycles
                    .where(
                      (c) =>
                          !reportDay(c.cycle.stockingDate).isBefore(from) &&
                          !reportDay(c.cycle.stockingDate).isAfter(to) &&
                          b.pondIds.contains(c.pond.id),
                    )
                    .map((c) => c.pond.id)
                    .toSet()
                    .length;
                return (
                  id: b.id,
                  name: b.name,
                  subtitle: eligible == 0
                      ? 'No cycles in these dates'
                      : '$eligible ponds in these dates',
                  enabled: eligible > 0 || pending.contains(b.id),
                );
              })
              .toList()
        : availablePonds.where((p) => p.name.toLowerCase().contains(query)).map(
            (p) {
              final block = availableBlocks
                  .where((b) => b.pondIds.contains(p.id))
                  .firstOrNull;
              return (
                id: p.id,
                name: p.name,
                subtitle: block?.name ?? 'Matching stocking dates',
                enabled: true,
              );
            },
          ).toList();
    final empty = Padding(
      padding: const EdgeInsets.all(20),
      child: Align(
        alignment: Alignment.topLeft,
        child: Text(
          query.isEmpty
              ? 'No ponds match these filters. Go back and widen the dates or blocks.'
              : 'No matches found. Try another name.',
          style: const TextStyle(color: AquaColors.muted),
        ),
      ),
    );
    if (candidates.isEmpty && !hasHeader) return empty;
    return ListView.separated(
      key: const ValueKey('report-filter-choice-list'),
      primary: false,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount:
          (candidates.isEmpty ? 1 : candidates.length) + (hasHeader ? 1 : 0),
      separatorBuilder: (_, index) => hasHeader && index == 0
          ? const SizedBox(height: 8)
          : const Divider(height: 1),
      itemBuilder: (_, index) {
        if (includeSearch && index == 0) return choiceSearch();
        if (includePondHeader && index == 0) return pondChoicesHeader();
        if (candidates.isEmpty) return empty;
        final option = candidates[index - (hasHeader ? 1 : 0)];
        return Material(
          color: Colors.transparent,
          child: CheckboxListTile(
            key: ValueKey('report-choice-${option.id}'),
            value: pending.contains(option.id),
            onChanged: !option.enabled
                ? null
                : (checked) => setState(() {
                    pending = {...pending};
                    if (checked == true) {
                      pending.add(option.id);
                    } else {
                      pending.remove(option.id);
                    }
                  }),
            title: Text(option.name, style: const TextStyle(fontSize: 14)),
            subtitle: Text(
              option.subtitle,
              style: const TextStyle(fontSize: 11, color: AquaColors.muted),
            ),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            selected: pending.contains(option.id),
            selectedTileColor: AquaColors.brandSoft.withValues(alpha: .3),
          ),
        );
      },
    );
  }
}

class _ReportDateDialog extends StatefulWidget {
  const _ReportDateDialog({
    required this.initial,
    required this.other,
    required this.isFrom,
    required this.firstYear,
    required this.lastYear,
  });
  final DateTime initial, other;
  final bool isFrom;
  final int firstYear, lastYear;
  @override
  State<_ReportDateDialog> createState() => _ReportDateDialogState();
}

class _ReportDateDialogState extends State<_ReportDateDialog> {
  late int day, month, year;
  late FixedExtentScrollController dayController,
      monthController,
      yearController;
  int get days => DateTime(year, month + 1, 0).day;
  DateTime get value => DateTime(year, month, day);
  bool get valid => widget.isFrom
      ? !value.isAfter(reportDay(widget.other))
      : !value.isBefore(reportDay(widget.other));
  @override
  void initState() {
    super.initState();
    day = widget.initial.day;
    month = widget.initial.month;
    year = widget.initial.year;
    dayController = FixedExtentScrollController(initialItem: day - 1);
    monthController = FixedExtentScrollController(initialItem: month - 1);
    yearController = FixedExtentScrollController(
      initialItem: year - widget.firstYear,
    );
  }

  @override
  void dispose() {
    dayController.dispose();
    monthController.dispose();
    yearController.dispose();
    super.dispose();
  }

  void update(VoidCallback change) {
    setState(() {
      change();
      if (day > days) {
        day = days;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && dayController.hasClients) {
            dayController.jumpToItem(day - 1);
          }
        });
      }
    });
  }

  Widget wheel(
    String label,
    FixedExtentScrollController controller,
    int count,
    int selected,
    String Function(int) text,
    ValueChanged<int> changed,
  ) => Expanded(
    flex: label == 'Month' ? 15 : (label == 'Year' ? 12 : 8),
    child: SizedBox(
      height: 144,
      child: ListWheelScrollView.useDelegate(
        key: ValueKey('report-date-${label.toLowerCase()}'),
        controller: controller,
        itemExtent: 48,
        physics: const FixedExtentScrollPhysics(),
        diameterRatio: 2.3,
        overAndUnderCenterOpacity: .6,
        onSelectedItemChanged: changed,
        childDelegate: ListWheelChildBuilderDelegate(
          childCount: count,
          builder: (_, index) => Center(
            child: Text(
              text(index),
              style: TextStyle(
                fontSize: label == 'Month' ? 16 : 17,
                fontWeight: index == selected
                    ? FontWeight.w600
                    : FontWeight.w400,
                color: index == selected ? AquaColors.brand : AquaColors.muted,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return CustomSingleChildLayout(
      delegate: _CenteredDatePosition(
        media.padding.copyWith(
          bottom: math.max(media.padding.bottom, media.viewInsets.bottom),
        ),
      ),
      child: Material(
        key: const ValueKey('report-date-popover'),
        elevation: 12,
        shadowColor: Colors.black26,
        color: AquaColors.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.isFrom ? 'From date' : 'To date',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.calendar_today_outlined,
                    size: 18,
                    color: AquaColors.brand,
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      DateFormat('dd MMM yyyy').format(value),
                      key: const ValueKey('report-pending-date'),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: AquaColors.brand,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        for (final label in ['Day', 'Month', 'Year'])
                          Expanded(
                            flex: label == 'Month'
                                ? 15
                                : (label == 'Year' ? 12 : 8),
                            child: Text(
                              label,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 11,
                                color: AquaColors.muted,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Stack(
                      children: [
                        const Positioned(
                          top: 48,
                          left: 0,
                          right: 0,
                          height: 48,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Color(0xFFEDF7F8),
                              border: Border.symmetric(
                                horizontal: BorderSide(color: AquaColors.line),
                              ),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            wheel(
                              'Day',
                              dayController,
                              days,
                              day - 1,
                              (i) => '${i + 1}'.padLeft(2, '0'),
                              (i) => update(() => day = i + 1),
                            ),
                            wheel(
                              'Month',
                              monthController,
                              12,
                              month - 1,
                              (i) => DateFormat(
                                media.textScaler.scale(16) > 24
                                    ? 'MMM'
                                    : 'MMMM',
                              ).format(DateTime(2000, i + 1)),
                              (i) => update(() => month = i + 1),
                            ),
                            wheel(
                              'Year',
                              yearController,
                              widget.lastYear - widget.firstYear + 1,
                              year - widget.firstYear,
                              (i) => '${widget.firstYear + i}',
                              (i) => update(() => year = widget.firstYear + i),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (!valid)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'The To date must be on or after the From date.',
                          style: TextStyle(
                            fontSize: 11,
                            color: AquaColors.danger,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    key: const ValueKey('report-date-cancel'),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const ValueKey('report-date-ok'),
                    onPressed: valid
                        ? () => Navigator.pop(context, value)
                        : null,
                    label: const Text('OK'),
                    icon: const Icon(Icons.check, size: 17),
                    iconAlignment: IconAlignment.end,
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

class _CenteredDatePosition extends SingleChildLayoutDelegate {
  _CenteredDatePosition(this.insets);
  final EdgeInsets insets;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: math.max(
          0,
          math.min(342, constraints.maxWidth - insets.left - insets.right - 32),
        ),
        maxWidth: math.max(
          0,
          math.min(342, constraints.maxWidth - insets.left - insets.right - 32),
        ),
        maxHeight: math.max(
          0,
          constraints.maxHeight - insets.top - insets.bottom - 24,
        ),
      );
  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = ((size.width - childSize.width) / 2).clamp(
      insets.left + 16,
      size.width - insets.right - childSize.width - 16,
    );
    final minimum = insets.top + 12,
        maximum = size.height - insets.bottom - childSize.height - 12;
    final top = ((size.height - childSize.height) / 2).clamp(
      minimum,
      math.max(minimum, maximum),
    );
    return Offset(left.toDouble(), top.toDouble());
  }

  @override
  bool shouldRelayout(_CenteredDatePosition oldDelegate) =>
      insets != oldDelegate.insets;
}
