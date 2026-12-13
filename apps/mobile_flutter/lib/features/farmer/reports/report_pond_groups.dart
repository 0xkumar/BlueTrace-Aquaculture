import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/theme.dart';
import '../../../core/domain/cycle_report.dart';
import '../../../core/domain/pond_organization.dart';
import 'report_picker_design.dart';

class ReportPondGroups extends StatefulWidget {
  const ReportPondGroups({
    super.key,
    required this.cycles,
    required this.blocks,
    required this.selected,
    required this.onCycleChanged,
    required this.header,
    required this.controller,
    required this.query,
    required this.filters,
  });

  final List<ReportCycle> cycles;
  final List<PondBlock> blocks;
  final Set<String> selected;
  final ValueChanged<String> onCycleChanged;
  final Widget header;
  final ScrollController controller;
  final String query;
  final ReportFilters filters;

  @override
  State<ReportPondGroups> createState() => _ReportPondGroupsState();
}

class _ReportPondGroupsState extends State<ReportPondGroups> {
  final expanded = <String>{};

  List<List<ReportCycle>> get ponds {
    final groups = <String, List<ReportCycle>>{};
    for (final cycle in widget.cycles) {
      groups.putIfAbsent(cycle.pond.id, () => []).add(cycle);
    }
    return groups.values.toList()..sort((a, b) {
      final name = a.first.pond.name.compareTo(b.first.pond.name);
      return name != 0 ? name : a.first.pond.id.compareTo(b.first.pond.id);
    });
  }

  @override
  void initState() {
    super.initState();
    expanded.addAll(widget.cycles.map((cycle) => cycle.pond.id));
  }

  @override
  void didUpdateWidget(ReportPondGroups oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Discovery reveals results. Selection rebuilds leave manual folds intact.
    if (oldWidget.query != widget.query ||
        oldWidget.filters != widget.filters) {
      expanded.addAll(widget.cycles.map((c) => c.pond.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Keep years and cycles as separate lazy rows, even in a long pond history.
    final rows =
        <
          ({List<ReportCycle> group, ReportCycle? cycle, int? year, bool last})
        >[];
    for (final group in ponds) {
      group.sort((a, b) {
        final date = b.cycle.stockingDate.compareTo(a.cycle.stockingDate);
        return date != 0 ? date : a.id.compareTo(b.id);
      });
      final open = expanded.contains(group.first.pond.id);
      rows.add((group: group, cycle: null, year: null, last: !open));
      if (!open) continue;
      int? previousYear;
      for (var i = 0; i < group.length; i++) {
        final cycle = group[i], year = cycle.cycle.stockingDate.year;
        if (year != previousYear) {
          rows.add((group: group, cycle: null, year: year, last: false));
          previousYear = year;
        }
        rows.add((
          group: group,
          cycle: cycle,
          year: null,
          last: i == group.length - 1,
        ));
      }
    }
    return ListView.builder(
      key: const ValueKey('report-cycle-list'),
      controller: widget.controller,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: rows.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) return widget.header;
        final row = rows[index - 1], cycle = row.cycle;
        final heading = cycle == null && row.year == null;
        final pondId = row.group.first.pond.id;
        final radius = BorderRadius.vertical(
          top: Radius.circular(heading ? ReportPickerColors.cornerRadius : 0),
          bottom: Radius.circular(
            row.last ? ReportPickerColors.cornerRadius : 0,
          ),
        );
        final key = heading
            ? 'report-pond-header-$pondId'
            : row.year != null
            ? 'report-pond-year-$pondId-${row.year}'
            : 'report-cycle-surface-${cycle!.id}';
        return Padding(
          key: ValueKey(key),
          padding: EdgeInsets.only(
            bottom: row.last ? ReportPickerColors.pondGap : 0,
          ),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border(
                top: heading
                    ? const BorderSide(
                        color: ReportPickerColors.groupLine,
                        width: ReportPickerColors.frameWidth,
                      )
                    : BorderSide.none,
                left: const BorderSide(
                  color: ReportPickerColors.groupLine,
                  width: ReportPickerColors.frameWidth,
                ),
                right: const BorderSide(
                  color: ReportPickerColors.groupLine,
                  width: ReportPickerColors.frameWidth,
                ),
                bottom: row.last
                    ? const BorderSide(
                        color: ReportPickerColors.groupLine,
                        width: ReportPickerColors.frameWidth,
                      )
                    : heading
                    ? BorderSide.none
                    : const BorderSide(color: ReportPickerColors.rowLine),
              ),
            ),
            child: Material(
              color: heading
                  ? ReportPickerColors.header
                  : row.year != null
                  ? ReportPickerColors.year
                  : widget.selected.contains(cycle!.id)
                  ? ReportPickerColors.selected
                  : ReportPickerColors.surface,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: heading
                  ? Container(
                      decoration: BoxDecoration(
                        border: row.last
                            ? null
                            : const Border(
                                bottom: BorderSide(
                                  color: ReportPickerColors.headerDivider,
                                ),
                              ),
                      ),
                      child: _heading(context, row.group),
                    )
                  : row.year != null
                  ? Semantics(
                      header: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 3,
                        ),
                        child: Text(
                          '${row.year}',
                          style: const TextStyle(
                            fontSize: 10.5,
                            height: 1.5,
                            fontWeight: FontWeight.w600,
                            color: ReportPickerColors.yearText,
                          ),
                        ),
                      ),
                    )
                  : _cycle(cycle!),
            ),
          ),
        );
      },
    );
  }

  Widget _cycle(ReportCycle cycle) => CheckboxListTile(
    key: ValueKey('report-cycle-${cycle.id}'),
    value: widget.selected.contains(cycle.id),
    activeColor: ReportPickerColors.accent,
    checkboxSemanticLabel: cycle.label,
    onChanged: (_) => widget.onCycleChanged(cycle.id),
    controlAffinity: ListTileControlAffinity.leading,
    contentPadding: const EdgeInsets.fromLTRB(4, 0, 12, 0),
    dense: true,
    minTileHeight: 48,
    minVerticalPadding: 5,
    minLeadingWidth: 18,
    horizontalTitleGap: 8,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: const VisualDensity(horizontal: -4),
    title: LayoutBuilder(
      builder: (context, constraints) {
        final copy = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Cycle ${cycle.number}',
              style: const TextStyle(
                fontSize: 13,
                height: 1.5,
                fontWeight: FontWeight.w700,
                color: ReportPickerColors.ink,
              ),
            ),
            Text(
              'Stocked ${DateFormat('dd MMM').format(cycle.cycle.stockingDate)}',
              style: const TextStyle(
                fontSize: 10.5,
                height: 1.5,
                color: ReportPickerColors.muted,
              ),
            ),
          ],
        );
        final status = _GroupCycleStatus(cycle.cycle.isRunning);
        if (constraints.maxWidth < 220 ||
            MediaQuery.textScalerOf(context).scale(13) > 19.5) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [copy, const SizedBox(height: 3), status],
          );
        }
        return Row(
          children: [
            Expanded(child: copy),
            const SizedBox(width: 8),
            status,
          ],
        );
      },
    ),
  );

  Widget _heading(BuildContext context, List<ReportCycle> group) {
    final pond = group.first.pond;
    final open = expanded.contains(pond.id);
    final count = group.where((c) => widget.selected.contains(c.id)).length;
    final names = widget.blocks
        .where((b) => b.pondIds.contains(pond.id))
        .map((b) => b.name);
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: ReportPickerColors.badge,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$count selected',
        style: const TextStyle(
          fontSize: 10,
          height: 1.5,
          fontWeight: FontWeight.w600,
          color: ReportPickerColors.onBadge,
        ),
      ),
    );
    return Semantics(
      expanded: open,
      child: TextButton(
        key: ValueKey('report-pond-${pond.id}'),
        onPressed: () => setState(() {
          if (!expanded.add(pond.id)) expanded.remove(pond.id);
        }),
        style: TextButton.styleFrom(
          foregroundColor: ReportPickerColors.headerText,
          minimumSize: const Size.fromHeight(54),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          shape: const RoundedRectangleBorder(),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stackBadge =
                constraints.maxWidth < 250 ||
                MediaQuery.textScalerOf(context).scale(14) > 21;
            return Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pond.name,
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.4,
                          fontWeight: FontWeight.w700,
                          color: ReportPickerColors.headerText,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${names.isEmpty ? 'No block' : names.join(', ')} · ${group.length} ${group.length == 1 ? 'cycle' : 'cycles'}',
                        style: const TextStyle(
                          fontSize: 10.5,
                          height: 1.5,
                          fontWeight: FontWeight.w400,
                          color: ReportPickerColors.headerMeta,
                        ),
                      ),
                      if (count > 0 && stackBadge) ...[
                        const SizedBox(height: 6),
                        badge,
                      ],
                    ],
                  ),
                ),
                if (count > 0 && !stackBadge) ...[
                  const SizedBox(width: 8),
                  badge,
                ],
                const SizedBox(width: 6),
                ExcludeSemantics(
                  child: Icon(
                    open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                    size: 17,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _GroupCycleStatus extends StatelessWidget {
  const _GroupCycleStatus(this.running);
  final bool running;

  @override
  Widget build(BuildContext context) {
    final color = running ? ReportPickerColors.accent : AquaColors.success;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Container(
            width: 4,
            height: 4,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          running ? 'Running' : 'Completed',
          style: TextStyle(
            fontSize: 10,
            height: 1.5,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ],
    );
  }
}
