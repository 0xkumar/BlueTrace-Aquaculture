import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/data/pond_cycle_history_repository.dart';
import '../../core/domain/cycle_overview_summary.dart';
import 'pond_page_design.dart';

/// The selected cycle's saved results, without live pond estimates or prices.
class CycleOverviewContent extends StatelessWidget {
  const CycleOverviewContent({super.key, required this.archive});

  final PondCycleArchive archive;

  @override
  Widget build(BuildContext context) {
    final summary = CycleOverviewSummary.fromArchive(archive);
    final running = archive.cycle.isRunning;
    final canShowProfit =
        summary.hasFinancialAccess &&
        summary.costsComplete &&
        summary.revenueComplete;
    final rawProfit = canShowProfit ? summary.profitLoss : null;
    final profit = rawProfit == null || !rawProfit.isFinite
        ? null
        : rawProfit.abs() < .005
        ? 0.0
        : rawProfit;
    String cost(String label, double? value) => _money(
      summary.hasFinancialAccess ? value : null,
      known: summary.unknownCostCategories.contains(label),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _OverviewSection(
          key: const ValueKey('cycle-overview-expenses'),
          title: 'Cycle Expenses',
          children: [
            _OverviewLine('Stocking Date', _date(summary.stockingDate)),
            _OverviewLine('Harvest Date', _date(summary.harvestDate)),
            _OverviewLine('DOC', summary.doc?.toString() ?? '—'),
            _OverviewLine('Total PL Stocked', _count(summary.totalPlStocked)),
            _OverviewLine('Total Survival', _count(summary.totalSurvival)),
            _OverviewLine(
              'FCR',
              _decimal(running ? null : summary.fcr),
              last: true,
            ),
            if (running)
              const _OverviewNote('Harvest figures recorded to date'),
          ],
        ),
        const SizedBox(height: 16),
        _OverviewSection(
          key: const ValueKey('cycle-overview-economics'),
          title: 'Cycle Economics',
          children: [
            _OverviewLine(
              'Total Feed Cost',
              cost('Total Feed Cost', summary.totalFeedCost),
            ),
            _OverviewLine(
              'Total PL & Transport Cost',
              cost('Total PL & Transport Cost', summary.plAndTransportCost),
            ),
            _OverviewLine(
              'Total Probiotics Cost',
              cost('Total Probiotics Cost', summary.probioticsCost),
            ),
            _OverviewLine(
              'Total Minerals Cost',
              cost('Total Minerals Cost', summary.mineralsCost),
            ),
            _OverviewLine(
              'Total Chemicals Cost',
              cost('Total Chemicals Cost', summary.chemicalsCost),
            ),
            _OverviewLine(
              'Total Supplements Cost',
              cost('Total Supplements Cost', summary.supplementsCost),
            ),
            _OverviewLine(
              'Other Expenses',
              cost('Other Expenses', summary.otherExpenses),
              last: true,
            ),
            if (!summary.hasFinancialAccess)
              const _OverviewNote(
                'Financial details are unavailable for this account.',
              )
            else ...[
              if (!summary.costsComplete)
                const _OverviewNote('Some saved costs are unavailable.'),
              if (summary.nurseryTreatmentAdjustment != 0 ||
                  summary.hasUnclassifiedTreatments)
                const _OverviewNote(
                  'Other Expenses includes unclassified treatment costs or adjustments.',
                ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        _OverviewSection(
          key: const ValueKey('cycle-overview-result'),
          title: 'Cycle Result',
          children: [
            _OverviewLine(
              'Total Harvest Price',
              _money(
                summary.hasFinancialAccess ? summary.totalHarvestPrice : null,
                known: !summary.revenueComplete,
              ),
            ),
            _OverviewLine(
              'Total Cycle Expenses',
              _money(
                summary.hasFinancialAccess ? summary.totalCycleExpenses : null,
                known: !summary.costsComplete,
              ),
            ),
            _OverviewLine(
              'Profit/Loss',
              profit == null
                  ? '—'
                  : '${profit > 0 ? '+' : ''}${_money(profit)}',
              valueColor: profit == null || profit == 0
                  ? AquaColors.ink
                  : profit > 0
                  ? AquaColors.success
                  : AquaColors.danger,
              emphasize: true,
              last: true,
            ),
            if (summary.hasFinancialAccess && !summary.revenueComplete)
              const _OverviewNote('Some harvest sale prices are not recorded.'),
          ],
        ),
      ],
    );
  }
}

class _OverviewSection extends StatelessWidget {
  const _OverviewSection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PondPageCard(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: PondPageDesign.section),
        const SizedBox(height: 6),
        ...children,
      ],
    ),
  );
}

class _OverviewLine extends StatelessWidget {
  const _OverviewLine(
    this.label,
    this.value, {
    this.last = false,
    this.emphasize = false,
    this.valueColor,
  });

  final String label, value;
  final bool last, emphasize;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 8),
    decoration: BoxDecoration(
      border: last
          ? null
          : const Border(bottom: BorderSide(color: AquaColors.line, width: .6)),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final labelText = Text(
          label,
          style: PondPageDesign.value.copyWith(color: AquaColors.muted),
        );
        final valueText = Text(
          value,
          textAlign: TextAlign.right,
          style: (emphasize ? PondPageDesign.label : PondPageDesign.value)
              .copyWith(color: valueColor ?? AquaColors.ink),
        );
        if (constraints.maxWidth < 280 ||
            MediaQuery.textScalerOf(context).scale(1) > 1.25) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [labelText, const SizedBox(height: 4), valueText],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: labelText),
            const SizedBox(width: 12),
            Flexible(flex: 2, fit: FlexFit.tight, child: valueText),
          ],
        );
      },
    ),
  );
}

class _OverviewNote extends StatelessWidget {
  const _OverviewNote(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 7),
    child: Text(text, style: PondPageDesign.secondary.copyWith(fontSize: 11)),
  );
}

String _date(DateTime? date) =>
    date == null ? '—' : DateFormat('d MMM yyyy').format(date);

String _count(int? value) =>
    value == null ? '—' : NumberFormat.decimalPattern('en_IN').format(value);

String _decimal(double? value) =>
    value == null || !value.isFinite ? '—' : value.toStringAsFixed(2);

String _money(double? value, {bool known = false}) {
  if (value == null || !value.isFinite) return '—';
  final formatted = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  ).format(value);
  return known ? 'Known $formatted' : formatted;
}
