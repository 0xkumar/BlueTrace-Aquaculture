import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import 'pond_page_design.dart';

// Keep the stronger hierarchy local to Insights, without changing other pages.
abstract final class _InsightsText {
  static final label = PondPageDesign.label.copyWith(fontSize: 14);
  static final detail = PondPageDesign.secondary.copyWith(
    color: const Color(0xFF40545A),
    fontSize: 12,
  );
  static final value = PondPageDesign.value.copyWith(
    fontSize: 14,
    fontWeight: FontWeight.w500,
  );
}

String _money(double? value, {bool wholeRupees = false}) =>
    value == null || !value.isFinite
    ? '—'
    : '₹${NumberFormat(wholeRupees ? '#,##,##0' : '#,##,##0.##', 'en_IN').format(wholeRupees ? value.round() : value)}';

String _count(double? value) => value == null || !value.isFinite || value <= 0
    ? '—'
    : '${NumberFormat('#,##,##0.##', 'en_IN').format(value)} pcs/kg';

class PondInsightsGrowth extends StatelessWidget {
  const PondInsightsGrowth({super.key, required this.data});
  final PondInsightsData data;

  @override
  Widget build(BuildContext context) => PondPageCard(
    child: Column(
      children: [
        _InsightsLine(
          'Daily growth',
          data.dailyGrowthG == null
              ? 'Unavailable'
              : '${data.dailyGrowthG!.toStringAsFixed(2)} g/day',
          detail: 'From last two valid samples',
        ),
        _InsightsLine(
          'Weekly growth',
          data.weeklyGrowthG == null
              ? 'Unavailable'
              : '${data.weeklyGrowthG!.toStringAsFixed(2)} g/week',
          detail: 'Normalized from sampling interval',
          last: true,
        ),
      ],
    ),
  );
}

class PondInsightsFinancials extends StatelessWidget {
  const PondInsightsFinancials({super.key, required this.data});
  final PondInsightsData data;

  @override
  Widget build(BuildContext context) => PondPageCard(
    child: Column(
      children: [
        _InsightsLine(
          'Feed cost',
          _money(data.feedCost),
          detail: 'Prices saved with your records',
        ),
        _InsightsLine(
          'Applications',
          _money(data.applicationCost),
          detail: 'Recorded amounts',
        ),
        _InsightsLine(
          'PL Cost',
          _money(data.plAndTransportationCost),
          detail: 'Includes transportation',
        ),
        _InsightsLine(
          'Other Expenses',
          _money(data.otherExpensesExcludingTransportation),
          detail: 'Other recorded costs',
        ),
        _InsightsLine(
          'Total costs',
          _money(data.totalExpenditure),
          detail: 'Recorded costs',
          emphasize: true,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final label = Text(
                    'Estimated Stock Value',
                    style: _InsightsText.label,
                  );
                  final value = Text(
                    _money(data.estimatedStockValue, wholeRupees: true),
                    textAlign: TextAlign.end,
                    style: _InsightsText.label.copyWith(
                      fontSize: 18,
                      color: AquaColors.brand,
                    ),
                  );
                  if (constraints.maxWidth < 300 ||
                      MediaQuery.textScalerOf(context).scale(14) > 18) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [label, const SizedBox(height: 6), value],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: label),
                      const SizedBox(width: 12),
                      Flexible(fit: FlexFit.tight, child: value),
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
              Text(
                'Count: ${_count(data.valuationCount)} · Price: ${data.valuationPricePerKg == null ? '—' : '${_money(data.valuationPricePerKg, wholeRupees: true)}/kg'}',
                key: const ValueKey('insights-stock-value-support'),
                style: _InsightsText.detail,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _InsightsLine extends StatelessWidget {
  const _InsightsLine(
    this.label,
    this.value, {
    required this.detail,
    this.emphasize = false,
    this.last = false,
  });
  final String label, value, detail;
  final bool emphasize, last;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 11),
    decoration: BoxDecoration(
      border: Border(
        bottom: last
            ? BorderSide.none
            : const BorderSide(color: AquaColors.line),
      ),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: _InsightsText.label),
              const SizedBox(height: 3),
              Text(detail, style: _InsightsText.detail),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: emphasize ? _InsightsText.label : _InsightsText.value,
          ),
        ),
      ],
    ),
  );
}
