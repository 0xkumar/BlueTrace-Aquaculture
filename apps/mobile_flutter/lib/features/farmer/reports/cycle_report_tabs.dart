import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/domain/cycle_report.dart';
import 'report_format.dart';
import 'report_statement_widgets.dart';
import 'report_studio_style.dart';

export 'cycle_report_breakdowns.dart' show ReportFeedTab, ReportCyclesTab;

class ReportOverviewTab extends StatelessWidget {
  const ReportOverviewTab({super.key, required this.report});
  final CycleReportResult report;

  @override
  Widget build(BuildContext context) {
    final r = report;
    return ListView(
      key: const PageStorageKey('report-overview-scroll'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        if (r.running > 0 ||
            r.incompleteCosts ||
            r.incompleteSales ||
            r.unavailable > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: _ReportNotice(
              '${r.running > 0 ? '${r.running} running · ' : ''}'
              '${r.incompleteCosts || r.incompleteSales ? 'Some records are incomplete. ' : ''}'
              '${r.unavailable > 0 ? '${r.unavailable} unavailable cycles excluded. ' : ''}'
              '${r.running > 0 || r.incompleteCosts || r.incompleteSales ? 'Results are to date.' : ''}',
            ),
          ),
        ReportProfitLoss(
          balance: r.balance,
          provisional: r.running > 0,
          incomplete: r.incompleteCosts || r.incompleteSales,
          costsIncomplete: r.incompleteCosts,
          valueKey: 'report-recorded-balance',
          summaryFooter: LayoutBuilder(
            builder: (context, constraints) {
              final revenue = _FinancialMeasure(
                r.incompleteSales
                    ? 'Recorded Harvest Revenue'
                    : 'Harvest revenue',
                reportMoney(r.sales),
              );
              final cost = _FinancialMeasure(
                r.incompleteCosts
                    ? 'Recorded Production Cost'
                    : 'Production cost',
                reportMoney(r.costs),
              );
              if (constraints.maxWidth < 280 ||
                  MediaQuery.textScalerOf(context).scale(14) > 21) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [revenue, const SizedBox(height: 12), cost],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: revenue),
                  const SizedBox(width: 12),
                  Expanded(child: cost),
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 17),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final items = [
                ReportStatementMeasure(
                  'Harvested',
                  reportNumber(r.harvestKg),
                  unit: 'kg',
                ),
                ReportStatementMeasure(
                  'Feed used',
                  reportNumber(r.feedKg),
                  unit: 'kg',
                ),
                ReportStatementMeasure('FCR', reportFcr(r.fcr)),
              ];
              if (constraints.maxWidth < 280 ||
                  MediaQuery.textScalerOf(context).scale(14) > 21) {
                return Wrap(spacing: 24, runSpacing: 16, children: items);
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [for (final item in items) Expanded(child: item)],
              );
            },
          ),
        ),
        const Divider(height: 1, color: AquaColors.line),
        const SizedBox(height: 22),
        _CostDistribution(
          costs: r.productionCosts,
          incomplete: r.incompleteCosts,
        ),
        const SizedBox(height: 22),
        Column(
          key: const ValueKey('report-single-statement'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Production details',
              style: ReportStudioStyle.text(15, weight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < r.productionCosts.length; i++) ...[
              ReportStatementRow(
                r.productionCosts[i].label,
                reportMoney(r.productionCosts[i].amount),
                color: reportCostColors[i],
              ),
              const Divider(height: 1, color: AquaColors.surfaceHigh),
            ],
            ReportStatementRow(
              r.incompleteCosts
                  ? 'Recorded Production Cost'
                  : 'Total Production Cost',
              reportMoney(r.costs),
              strong: true,
              valueKey: 'report-total-cost',
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          '${r.farmName} · ${r.incompleteCosts || r.incompleteSales ? 'Incomplete financial records' : 'Full cycle records'}\n'
          '${reportStamp(r.generatedAt)} · INR · kg',
          style: ReportStudioStyle.text(11, color: AquaColors.muted),
        ),
      ],
    );
  }
}

class _FinancialMeasure extends StatelessWidget {
  const _FinancialMeasure(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: ReportStudioStyle.text(11, color: const Color(0xFF3B666B)),
      ),
      const SizedBox(height: 4),
      Text(
        value,
        style: ReportStudioStyle.text(
          14,
          color: AquaColors.brand,
          weight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class _CostDistribution extends StatelessWidget {
  const _CostDistribution({required this.costs, required this.incomplete});
  final List<ReportCost> costs;
  final bool incomplete;

  @override
  Widget build(BuildContext context) {
    final total = costs.fold<double>(
      0,
      (sum, cost) => sum + (cost.amount ?? 0),
    );
    final signed = costs.any((cost) => (cost.amount ?? 0) < 0);
    final missing = incomplete || costs.any((cost) => cost.amount == null);
    // Incomplete reports compare recorded amounts only. Unknown costs are
    // excluded from the denominator and stay explicitly unrecorded below.
    final canChart = total > 0 && !signed;
    const labels = ['Feed', 'PL & Transport', 'Treatment', 'Other Expenses'];
    return _ReportCard(
      padding: EdgeInsets.zero,
      children: [
        Text(
          'Cost distribution',
          style: ReportStudioStyle.text(15, weight: FontWeight.w800),
        ),
        const SizedBox(height: 14),
        if (canChart)
          Semantics(
            key: const ValueKey('report-cost-distribution'),
            label:
                '${missing ? 'Recorded cost distribution. Some costs are missing and are not included. ' : 'Cost distribution. '}'
                '${[for (var i = 0; i < costs.length; i++) '${labels[i]} ${costs[i].amount == null ? 'not recorded' : '${(costs[i].amount! / total * 100).toStringAsFixed(1)} percent${missing ? ' of recorded costs' : ''}'}'].join(', ')}',
            child: ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 7,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < costs.length; i++)
                        if ((costs[i].amount ?? 0) > 0) ...[
                          if (costs.take(i).any((c) => (c.amount ?? 0) > 0))
                            const SizedBox(width: 3),
                          Expanded(
                            flex: ((costs[i].amount! / total) * 1000000)
                                .round()
                                .clamp(1, 1000000),
                            child: ColoredBox(color: reportCostColors[i]),
                          ),
                        ],
                    ],
                  ),
                ),
              ),
            ),
          )
        else
          Text(
            costs.every((cost) => cost.amount == null)
                ? 'Cost breakdown unavailable.'
                : signed
                ? 'Includes transferred costs. Signed amounts are shown below.'
                : missing
                ? 'No positive recorded costs to display yet.'
                : 'No production costs recorded yet.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (missing || !canChart) ...[
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final twoColumns =
                  canChart &&
                  constraints.maxWidth >= 280 &&
                  MediaQuery.textScalerOf(context).scale(11) <= 15;
              final width = twoColumns
                  ? (constraints.maxWidth - 16) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 16,
                runSpacing: 12,
                children: [
                  for (var i = 0; i < costs.length; i++)
                    SizedBox(
                      width: width,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: reportCostColors[i],
                                borderRadius: BorderRadius.circular(1),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              labels[i],
                              style: const TextStyle(
                                fontSize: 11,
                                height: 1.5,
                                color: AquaColors.muted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            costs[i].amount == null
                                ? 'Not recorded'
                                : canChart
                                ? '${(costs[i].amount! / total * 100).round()}%'
                                : reportMoney(costs[i].amount),
                            style: const TextStyle(
                              fontSize: 11,
                              height: 1.5,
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
          ),
        ],
        if (canChart) ...[
          const SizedBox(height: 12),
          Text(
            'Based on Recorded Costs',
            key: const ValueKey('report-recorded-costs-note'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AquaColors.muted,
              fontWeight: FontWeight.w400,
              height: 1.5,
            ),
          ),
        ],
      ],
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.children, this.padding = EdgeInsets.zero});
  final List<Widget> children;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class _ReportNotice extends StatelessWidget {
  const _ReportNotice(this.text);
  final String text;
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
        const Icon(Icons.info_outline, color: AquaColors.warning, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AquaColors.warning,
              height: 1.6,
            ),
          ),
        ),
      ],
    ),
  );
}
