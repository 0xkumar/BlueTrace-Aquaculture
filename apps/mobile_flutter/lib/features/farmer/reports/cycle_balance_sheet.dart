import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/domain/cycle_report.dart';
import 'report_format.dart';
import 'report_statement_widgets.dart';
import 'report_studio_style.dart';

const _rule = Divider(height: 1, thickness: 1, color: AquaColors.line);

class ReportCyclesTab extends StatefulWidget {
  const ReportCyclesTab({super.key, required this.report});
  final CycleReportResult report;

  @override
  State<ReportCyclesTab> createState() => _ReportCyclesTabState();
}

class _ReportCyclesTabState extends State<ReportCyclesTab>
    with AutomaticKeepAliveClientMixin {
  final _scroll = ScrollController(keepScrollOffset: false);
  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cycles = reportStudioCycles(widget.report);
    if (cycles.isEmpty) {
      return const Center(child: Text('No cycles included.'));
    }
    final pondCounts = <String, int>{};
    for (final cycle in cycles) {
      pondCounts.update(cycle.entry.pond.id, (n) => n + 1, ifAbsent: () => 1);
    }
    return ListView.builder(
      key: const PageStorageKey('report-cycles-scroll'),
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      itemCount: cycles.length + 1,
      itemBuilder: (context, index) {
        if (index == cycles.length) {
          return Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Text(
              '${widget.report.farmName} · ${reportDate(widget.report.generatedAt)}\nINR · kg · count/kg',
              textAlign: TextAlign.center,
              style: ReportStudioStyle.text(
                11,
                color: ReportStudioStyle.muted,
                height: 1.7,
              ),
            ),
          );
        }
        final cycle = cycles[index];
        final pond = cycle.entry.pond;
        final firstInPond =
            index == 0 || cycles[index - 1].entry.pond.id != pond.id;
        return Padding(
          padding: EdgeInsets.only(top: index == 0 ? 0 : 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (index == 0) ...[
                Text(
                  'Cycle reports',
                  style: ReportStudioStyle.text(15, weight: FontWeight.w800),
                ),
                const SizedBox(height: 22),
              ],
              if (firstInPond) ...[
                Row(
                  key: ValueKey('report-cycle-pond-${pond.id}'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.waves_outlined,
                        size: 19,
                        color: ReportStudioStyle.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${pond.name} · ${pondCounts[pond.id]} ${pondCounts[pond.id] == 1 ? 'cycle' : 'cycles'}',
                        style: ReportStudioStyle.text(
                          14,
                          weight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              _BalanceSheet(
                cycle: cycle,
                generatedAt: widget.report.generatedAt,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BalanceSheet extends StatelessWidget {
  const _BalanceSheet({required this.cycle, required this.generatedAt});
  final ReportCycleResult cycle;
  final DateTime generatedAt;

  @override
  Widget build(BuildContext context) {
    final summary = cycle.summaryAt(generatedAt);
    final harvests = cycle.harvestDetails;
    final costs = cycle.productionCosts;
    final id = cycle.entry.id;
    final running = cycle.archive.cycle.isRunning;
    final status = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          running ? Icons.schedule_outlined : Icons.check_circle_outline,
          size: 15,
          color: running ? AquaColors.brand : AquaColors.success,
        ),
        const SizedBox(width: 5),
        Text(
          running ? 'Running' : 'Completed',
          style: TextStyle(
            color: running ? AquaColors.brand : AquaColors.success,
            fontSize: 11,
            height: 1.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
    final title = Text(
      '${cycle.entry.pond.name} · Cycle ${cycle.entry.number}',
      style: const TextStyle(
        fontSize: 15,
        height: 1.4,
        fontWeight: FontWeight.w700,
        color: AquaColors.ink,
      ),
    );
    return Container(
      key: ValueKey('report-details-$id'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AquaColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AquaColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: ReportStudioStyle.header,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth < 300 ||
                        MediaQuery.textScalerOf(context).scale(14) > 20) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [title, const SizedBox(height: 8), status],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: title),
                        const SizedBox(width: 12),
                        status,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 9),
                Text(
                  summary.harvestDate == null || running
                      ? 'Stocked ${reportDate(summary.stockingDate)}'
                      : '${reportDate(summary.stockingDate)} — ${reportDate(summary.harvestDate!)}',
                  style: ReportStudioStyle.text(
                    11,
                    color: ReportStudioStyle.muted,
                  ),
                ),
              ],
            ),
          ),
          _rule,
          ColoredBox(
            color: ReportStudioStyle.surface,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: _StockFacts(
                items: [
                  (
                    label: 'Stocking Date',
                    value: reportDate(summary.stockingDate),
                  ),
                  (
                    label: 'PL Stocked',
                    value: summary.totalPlStocked == null
                        ? 'Not recorded'
                        : reportNumber(summary.totalPlStocked!.toDouble()),
                  ),
                  (
                    label: 'DOC',
                    value: summary.doc == null
                        ? 'Unavailable'
                        : '${summary.doc} days',
                  ),
                  (label: 'Cycle FCR', value: reportFcr(summary.fcr)),
                ],
              ),
            ),
          ),
          _rule,
          _SheetSection(
            title: 'Production details',
            aside: '${reportNumber(cycle.archive.totalFeedUsed)} kg feed used',
            children: [
              for (var i = 0; i < costs.length; i++) ...[
                ReportStatementRow(
                  costs[i].label,
                  reportMoney(costs[i].amount),
                  color: reportCostColors[i],
                ),
                if (i < costs.length - 1)
                  const Divider(height: 1, color: AquaColors.surfaceHigh),
              ],
              const Divider(height: 24, color: AquaColors.line),
              ReportStatementRow(
                cycle.archive.costsComplete
                    ? 'Total Production Cost'
                    : 'Recorded Production Cost',
                reportMoney(cycle.costs),
                strong: true,
                valueKey: 'report-cycle-cost-$id',
              ),
            ],
          ),
          _rule,
          _SheetSection(
            title: 'Harvests & revenue',
            children: [
              if (harvests.isEmpty) ...[
                ReportStatementRow(
                  'Harvest',
                  '-',
                  valueKey: 'report-cycle-harvest-$id',
                ),
                ReportStatementRow(
                  'Revenue',
                  '-',
                  valueKey: 'report-cycle-revenue-$id',
                ),
              ] else ...[
                for (var i = 0; i < harvests.length; i++) ...[
                  if (i > 0) const Divider(height: 24, color: AquaColors.line),
                  _HarvestSale(harvest: harvests[i]),
                ],
                const Divider(height: 24, color: AquaColors.line),
                ReportStatementRow(
                  'Total Harvest',
                  '${reportNumber(cycle.archive.totalHarvestKg)} kg',
                  strong: true,
                  valueKey: 'report-cycle-harvest-$id',
                ),
                const Divider(height: 12, color: AquaColors.line),
                ReportStatementRow(
                  cycle.archive.revenueComplete
                      ? 'Total Revenue'
                      : 'Recorded Revenue',
                  reportMoney(cycle.sales),
                  strong: true,
                  valueKey: 'report-cycle-revenue-$id',
                ),
              ],
            ],
          ),
          _CycleResult(cycle: cycle),
        ],
      ),
    );
  }
}

class _SheetSection extends StatelessWidget {
  const _SheetSection({
    required this.title,
    required this.children,
    this.aside,
  });
  final String title;
  final List<Widget> children;
  final String? aside;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        color: ReportStudioStyle.header,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final heading = Text(
              title,
              style: ReportStudioStyle.text(13, weight: FontWeight.w800),
            );
            final detail = aside == null
                ? null
                : Text(
                    aside!,
                    style: ReportStudioStyle.text(
                      11,
                      color: ReportStudioStyle.muted,
                    ),
                  );
            if (detail != null &&
                (constraints.maxWidth < 300 ||
                    MediaQuery.textScalerOf(context).scale(14) > 20)) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [heading, const SizedBox(height: 4), detail],
              );
            }
            return Row(
              children: [
                Expanded(child: heading),
                if (detail != null) ...[const SizedBox(width: 12), detail],
              ],
            );
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ],
  );
}

class _StockFacts extends StatelessWidget {
  const _StockFacts({required this.items});
  final List<({String label, String value})> items;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final twoColumns =
          constraints.maxWidth >= 240 &&
          MediaQuery.textScalerOf(context).scale(14) <= 21;
      final width = twoColumns
          ? (constraints.maxWidth - 14) / 2
          : constraints.maxWidth;
      return Wrap(
        spacing: 14,
        runSpacing: 14,
        children: [
          for (final item in items)
            SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.label,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(fontSize: 11),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    item.value,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                      color: AquaColors.ink,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _HarvestSale extends StatelessWidget {
  const _HarvestSale({required this.harvest});
  final ReportHarvest harvest;

  @override
  Widget build(BuildContext context) => Column(
    key: ValueKey('report-harvest-${harvest.label}'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LayoutBuilder(
        builder: (context, constraints) {
          final label = Text(
            harvest.label,
            style: const TextStyle(
              fontSize: 13,
              height: 1.5,
              fontWeight: FontWeight.w700,
              color: AquaColors.ink,
            ),
          );
          final date = Text(
            reportDate(harvest.record.date),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(fontSize: 11),
          );
          if (constraints.maxWidth < 260 ||
              MediaQuery.textScalerOf(context).scale(14) > 20) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [label, const SizedBox(height: 4), date],
            );
          }
          return Row(
            children: [
              Expanded(child: label),
              const SizedBox(width: 12),
              date,
            ],
          );
        },
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 10,
        runSpacing: 5,
        children: [
          Text(
            '${reportNumber(harvest.record.weightKg)} kg',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Text(
            harvest.record.countPerKg > 0
                ? '${reportNumber(harvest.record.countPerKg)} count/kg'
                : 'Count not recorded',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Text(
            'FCR ${reportFcr(harvest.fcr)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      ReportStatementRow(
        'Harvest Revenue',
        reportMoney(harvest.record.totalPriceRupees),
      ),
    ],
  );
}

class _CycleResult extends StatelessWidget {
  const _CycleResult({required this.cycle});
  final ReportCycleResult cycle;

  @override
  Widget build(BuildContext context) {
    final unavailable = reportCycleResultUnavailable(cycle);
    final incomplete =
        !cycle.archive.costsComplete ||
        !cycle.archive.revenueComplete ||
        cycle.balance == null;
    final loss = !unavailable && !incomplete && cycle.balance! < 0;
    final color = unavailable || incomplete
        ? AquaColors.muted
        : loss
        ? AquaColors.danger
        : AquaColors.success;
    final label = unavailable || incomplete
        ? 'Profit / Loss'
        : loss
        ? 'Loss'
        : cycle.balance == 0
        ? 'Break-even'
        : 'Profit';
    final value = unavailable
        ? '-'
        : incomplete
        ? 'Pending'
        : reportMoney(cycle.balance!.abs());
    final heading = Text(
      label,
      key: ValueKey('report-cycle-result-heading-${cycle.entry.id}'),
      style: ReportStudioStyle.text(13, weight: FontWeight.w700, color: color),
    );
    final caption = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading,
        if (!unavailable) ...[
          const SizedBox(height: 5),
          Text(
            incomplete
                ? 'Financial records incomplete'
                : 'Revenue less production cost',
            style: TextStyle(fontSize: 11, height: 1.6, color: color),
          ),
        ],
      ],
    );
    final amount = Text(
      value,
      key: ValueKey('report-profit-${cycle.entry.id}'),
      maxLines: 1,
      softWrap: false,
      style: TextStyle(
        fontSize: 21,
        height: 1.4,
        fontWeight: FontWeight.w700,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return Container(
      key: ValueKey('report-cycle-result-${cycle.entry.id}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: unavailable || incomplete
            ? AquaColors.surfaceLow
            : loss
            ? AquaColors.dangerSoft
            : ReportStudioStyle.soft,
        border: const Border(top: BorderSide(color: AquaColors.line)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final large = MediaQuery.textScalerOf(context).scale(14) > 20;
          if (constraints.maxWidth < 300 || large || value.length > 12) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                caption,
                const SizedBox(height: 10),
                SizedBox(
                  width: constraints.maxWidth,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: amount,
                  ),
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: caption),
              const SizedBox(width: 12),
              amount,
            ],
          );
        },
      ),
    );
  }
}
