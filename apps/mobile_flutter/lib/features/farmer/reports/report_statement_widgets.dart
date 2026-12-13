import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import 'report_format.dart';
import 'report_studio_style.dart';

const reportCostColors = [
  AquaColors.brand,
  Color(0xFF699B9E),
  Color(0xFFA5C6B8),
  Color(0xFFB69A64),
];

class ReportStatementRow extends StatelessWidget {
  const ReportStatementRow(
    this.label,
    this.value, {
    super.key,
    this.color,
    this.strong = false,
    this.valueKey,
  });
  final String label, value;
  final Color? color;
  final bool strong;
  final String? valueKey;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final caption = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (color != null) ...[
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Container(width: 6, height: 6, color: color),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: strong ? AquaColors.ink : AquaColors.muted,
                  fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ],
        );
        final amount = Text(
          value,
          key: valueKey == null ? null : ValueKey<String>(valueKey!),
          style: TextStyle(
            fontSize: strong ? 15 : 13,
            height: 1.3,
            color: strong ? AquaColors.brand : AquaColors.ink,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        );
        if (constraints.maxWidth < 260 ||
            MediaQuery.textScalerOf(context).scale(13) > 20) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [caption, const SizedBox(height: 6), amount],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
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

class ReportStatementMeasure extends StatelessWidget {
  const ReportStatementMeasure(this.label, this.value, {super.key, this.unit});
  final String label, value;
  final String? unit;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 11, color: AquaColors.muted),
      ),
      const SizedBox(height: 7),
      Text.rich(
        TextSpan(
          text: value,
          children: [
            if (unit != null)
              TextSpan(
                text: ' $unit',
                style: const TextStyle(fontSize: 12, color: AquaColors.muted),
              ),
          ],
        ),
        style: TextStyle(
          fontSize: value == 'Unavailable' ? 13 : 15,
          fontWeight: FontWeight.w700,
          height: 1.3,
          color: AquaColors.ink,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

class ReportProfitLoss extends StatelessWidget {
  const ReportProfitLoss({
    super.key,
    required this.balance,
    required this.provisional,
    this.incomplete = false,
    this.costsIncomplete = false,
    this.valueKey,
    this.summaryFooter,
    this.resultKey = 'report-statement-result',
    this.headingKey = 'report-result-heading',
  });
  final double? balance;
  final bool provisional, incomplete, costsIncomplete;
  final String? valueKey;
  final Widget? summaryFooter;
  final String resultKey, headingKey;

  @override
  Widget build(BuildContext context) {
    final pending = incomplete || balance == null;
    final color = pending || provisional
        ? AquaColors.muted
        : balance! < 0
        ? AquaColors.danger
        : AquaColors.brand;
    final label = pending
        ? costsIncomplete
              ? 'Costs incomplete'
              : 'Records incomplete'
        : provisional
        ? 'Recorded balance'
        : balance! < 0
        ? 'Loss'
        : balance! == 0
        ? 'Break-even'
        : 'Profit';
    final note = pending
        ? costsIncomplete
              ? 'Profit or loss will appear after missing costs are recorded.'
              : 'Profit or loss will appear when financial records are complete and available.'
        : provisional
        ? 'Revenue minus recorded costs. Results are to date.'
        : 'Harvest revenue minus production cost.';
    return Container(
      key: ValueKey<String>(resultKey),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: pending || provisional
            ? AquaColors.surfaceLow
            : balance! < 0
            ? AquaColors.dangerSoft
            : ReportStudioStyle.soft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            key: ValueKey<String>(headingKey),
            style: ReportStudioStyle.text(
              12,
              color: color,
              weight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                pending
                    ? 'Pending'
                    : reportMoney(provisional ? balance : balance?.abs()),
                maxLines: 1,
                softWrap: false,
                key: valueKey == null ? null : ValueKey<String>(valueKey!),
                style: ReportStudioStyle.text(
                  30,
                  color: color,
                  weight: FontWeight.w800,
                  height: 1.3,
                ),
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            note,
            style: ReportStudioStyle.text(
              11,
              color: pending || provisional ? AquaColors.muted : color,
            ),
          ),
          if (summaryFooter != null) ...[
            const SizedBox(height: 16),
            const Divider(height: 1, color: Color(0xFFB7D4D5)),
            const SizedBox(height: 13),
            summaryFooter!,
          ],
        ],
      ),
    );
  }
}
