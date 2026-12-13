import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import 'pond_history_harvest.dart';

/// Saved expenses and harvest receipts for a cycle. Transfer adjustments are
/// reconciled to the saved net totals, so they are never added a second time.
class CycleRecordedFinancials extends StatelessWidget {
  const CycleRecordedFinancials({
    super.key,
    required this.history,
    this.totalExpenditure,
    this.summaryOnly = false,
    this.costsComplete = true,
    this.revenueComplete = true,
    this.scopeToCurrentCycle = false,
  });
  final PondHistory history;
  final double? totalExpenditure;
  final bool summaryOnly, costsComplete, revenueComplete, scopeToCurrentCycle;

  @override
  Widget build(BuildContext context) {
    final financial = history.financials;
    if (financial == null) {
      return Text(
        history.financialError != null
            ? 'Financial history is unavailable. Pull to refresh or try again.'
            : 'Financial details are unavailable for this account.',
        style: const TextStyle(fontSize: 13, color: AquaColors.muted),
      );
    }
    final scope = _ExpenseScope(history, scopeToCurrentCycle);
    final feed = history.feedEntries.where((row) => scope.contains(row.date));
    final applications = history.applications.where(
      (row) => scope.contains(row.date),
    );
    final expenses = financial.expenses.where(
      (row) => scope.contains(row.date, manual: true),
    );
    final harvests = history.harvestRecords
        .where((row) => scope.contains(row.date))
        .toList();
    final groups = <String, List<_ExpenseRow>>{
      'PL & transportation': [],
      'Feed': [],
      'Probiotics': [],
      'Minerals': [],
      'Supplements': [],
      'Chemicals': [],
      'Other expenses': [],
    };
    var seedRows = 0.0;
    var manualRows = 0.0;
    var feedRows = 0.0;
    var applicationRows = 0.0;
    var completeCosts = costsComplete && (financial.costsComplete ?? true);
    for (final expense in expenses) {
      final seed = _isSeed(expense.category);
      if (seed) {
        seedRows += expense.amountRupees;
      } else {
        manualRows += expense.amountRupees;
      }
      groups[seed ? 'PL & transportation' : _category(expense.category)]!.add(
        _ExpenseRow(
          title: expense.description?.trim().isNotEmpty == true
              ? expense.description!.trim()
              : expense.category.replaceAll('_', ' '),
          detail: DateFormat('d MMM yyyy').format(expense.date),
          amount: expense.amountRupees,
          date: expense.date,
        ),
      );
    }
    for (final entry in feed) {
      final amount = _finite(entry.costRupees);
      feedRows += amount ?? 0;
      if (amount == null && entry.quantityKg > 0) completeCosts = false;
      groups['Feed']!.add(
        _ExpenseRow(
          title: entry.productName?.trim().isNotEmpty == true
              ? entry.productName!.trim()
              : entry.displayLabel,
          detail:
              '${DateFormat('d MMM yyyy').format(entry.date)} · ${_number(entry.quantityKg)} kg · ${entry.displayLabel}',
          amount: amount,
          date: entry.date,
        ),
      );
    }
    for (final application in applications) {
      final amount = _finite(application.amount);
      applicationRows += amount ?? 0;
      if (amount == null) completeCosts = false;
      groups[_category(application.category)]!.add(
        _ExpenseRow(
          title: application.name,
          detail: [
            DateFormat('d MMM yyyy').format(application.date),
            application.detailLabel,
            if (application.notes?.trim().isNotEmpty == true)
              application.notes!.trim(),
          ].join(' · '),
          amount: amount,
          date: application.date,
        ),
      );
    }
    final hasTransfers = history.feedTransfers.isNotEmpty;
    void reconcile(String group, String name, double net, double saved) {
      final delta = _round(net - saved);
      if (delta.abs() < .005) return;
      groups[group]!.add(
        _ExpenseRow(
          title: hasTransfers ? '$name carried in / out' : '$name adjustment',
          detail: hasTransfers
              ? 'Included in the saved net expense total'
              : 'Saved total less the itemized records shown above',
          amount: delta,
        ),
      );
    }

    reconcile(
      'PL & transportation',
      'PL & transportation costs',
      financial.seedAndTransportRupees,
      seedRows,
    );
    reconcile('Feed', 'Feed costs', financial.totalFeedCostRupees, feedRows);
    reconcile(
      'Other expenses',
      'Treatment costs',
      financial.applicationExpensesRupees,
      applicationRows,
    );
    reconcile(
      'Other expenses',
      'Other costs',
      financial.otherManualExpensesRupees,
      manualRows,
    );
    final total =
        _finite(totalExpenditure) ??
        _round(
          financial.seedAndTransportRupees +
              financial.otherManualExpensesRupees +
              financial.totalFeedCostRupees +
              financial.applicationExpensesRupees,
        );
    var completeRevenue =
        revenueComplete && (financial.revenueComplete ?? true);
    for (final harvest in harvests) {
      if (!harvest.revenueExcludedFromEstimate &&
          _finite(harvest.totalPriceRupees) == null) {
        completeRevenue = false;
      }
    }
    final revenue = scopeToCurrentCycle
        ? _round(
            harvests
                .where((row) => !row.revenueExcludedFromEstimate)
                .fold<double>(
                  0,
                  (sum, row) => sum + (_finite(row.totalPriceRupees) ?? 0),
                ),
          )
        : financial.realizedHarvestRevenueRupees;
    final complete = completeCosts && completeRevenue;
    final profit = _round(revenue - total);
    final profitLabel = profit > 0
        ? 'Profit'
        : profit < 0
        ? 'Loss'
        : 'Break-even';
    if (summaryOnly) {
      return _Panel(
        children: [
          const Text('Recorded finances', style: _heading),
          const SizedBox(height: 8),
          _Value(
            completeCosts ? 'Total expenses' : 'Known expenses',
            _money(total),
          ),
          _Value(
            completeRevenue ? 'Total revenue' : 'Known revenue',
            _money(revenue),
          ),
          _Value(
            complete ? profitLabel : 'Profit / Loss',
            complete ? _money(profit.abs()) : '—',
            strong: true,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Expenses', style: _heading),
        const SizedBox(height: 8),
        _Panel(
          children: [
            for (final group in groups.entries) ...[
              if (group.key != groups.keys.first) const Divider(height: 22),
              _ExpenseGroup(name: group.key, rows: group.value),
            ],
            const Divider(height: 22),
            _Value(
              completeCosts ? 'Total expenses' : 'Known expenses',
              _money(total),
              strong: true,
              valueKey: const ValueKey('history-total-expenses'),
            ),
            if (!completeCosts)
              const _Note(
                'Some records have no saved cost. The total includes known costs only.',
              ),
          ],
        ),
        const SizedBox(height: 20),
        const Text('Harvest revenue', style: _heading),
        const SizedBox(height: 8),
        _Panel(
          children: [
            if (harvests.isEmpty)
              const _Note('No harvest revenue recorded for this cycle.'),
            for (final entry in numberedPondHarvests(
              harvests,
              newestFirst: false,
            )) ...[
              _Value(
                entry.label,
                entry.harvest.revenueExcludedFromEstimate
                    ? 'Already included'
                    : _money(entry.harvest.totalPriceRupees),
              ),
            ],
            if (financial.revenueReconciliationNote?.trim().isNotEmpty == true)
              _Note(financial.revenueReconciliationNote!.trim()),
            const Divider(height: 18),
            _Value(
              completeRevenue ? 'Total revenue' : 'Known revenue',
              _money(revenue),
              strong: true,
              valueKey: const ValueKey('history-total-revenue'),
            ),
            if (!completeRevenue)
              const _Note('Some harvests have no saved revenue.'),
          ],
        ),
        const SizedBox(height: 12),
        _Panel(
          tint: complete
              ? profit < 0
                    ? AquaColors.dangerSoft
                    : AquaColors.successSoft
              : Colors.white,
          children: [
            _Value(
              complete ? profitLabel : 'Profit / Loss',
              complete ? _money(profit.abs()) : '—',
              strong: true,
              valueKey: const ValueKey('history-profit-loss'),
            ),
            _Note(
              complete
                  ? 'Total revenue - total expenses'
                  : 'Available when all expense and harvest amounts are recorded.',
            ),
          ],
        ),
      ],
    );
  }
}

class _ExpenseScope {
  _ExpenseScope(this.history, this.currentOnly);
  final PondHistory history;
  final bool currentOnly;
  bool contains(DateTime date, {bool manual = false}) {
    final start = history.currentCropStartDate;
    if (!currentOnly || start == null) return true;
    final day = _calendar(date), first = _calendar(start);
    final cycles = history.cropCycles.where(
      (row) => _calendar(row.stockingDate) == first,
    );
    final end = cycles.isEmpty ? null : cycles.first.closedAt;
    if (end != null && day.isAfter(_calendar(end))) return false;
    final previousCrop = history.cropCycles.any(
      (row) => _calendar(row.stockingDate).isBefore(first),
    );
    // Initial pond setup bills can precede the first crop's stocking date.
    return (manual && !previousCrop) || !day.isBefore(first);
  }
}

class _ExpenseRow {
  const _ExpenseRow({
    required this.title,
    required this.detail,
    required this.amount,
    this.date,
  });
  final String title, detail;
  final double? amount;
  final DateTime? date;
}

class _ExpenseGroup extends StatelessWidget {
  const _ExpenseGroup({required this.name, required this.rows});
  final String name;
  final List<_ExpenseRow> rows;
  @override
  Widget build(BuildContext context) {
    final sorted = [...rows]
      ..sort((a, b) {
        if (a.date == null) return b.date == null ? 0 : 1;
        if (b.date == null) return -1;
        return b.date!.compareTo(a.date!);
      });
    final known = rows.fold<double>(0, (sum, row) => sum + (row.amount ?? 0));
    final unpriced = rows.any((row) => row.amount == null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Value(
          name,
          '${unpriced ? 'Known: ' : ''}${_money(known)}',
          strong: true,
        ),
        for (final row in sorted)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _AmountRow(
              gap: 12,
              label: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(row.title, style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 2),
                  Text(
                    row.detail,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AquaColors.muted,
                    ),
                  ),
                ],
              ),
              value: _money(row.amount),
              valueStyle: const TextStyle(
                fontSize: 12,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.children, this.tint = Colors.white});
  final List<Widget> children;
  final Color tint;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: tint,
      border: Border.all(color: AquaColors.line),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class _Value extends StatelessWidget {
  const _Value(this.label, this.value, {this.strong = false, this.valueKey});
  final String label, value;
  final bool strong;
  final Key? valueKey;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: _AmountRow(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          color: strong ? AquaColors.ink : AquaColors.muted,
          fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      value: value,
      valueKey: valueKey,
      valueStyle: TextStyle(
        fontSize: 13,
        fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
  );
}

/// Money stays together as one readable number. If the compact value column
/// is too narrow, it moves below the label and uses the card's full width.
class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.label,
    required this.value,
    required this.valueStyle,
    this.valueKey,
    this.gap = 10,
  });
  final Widget label;
  final String value;
  final TextStyle valueStyle;
  final Key? valueKey;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final text = TextPainter(
        text: TextSpan(
          text: value,
          style: DefaultTextStyle.of(context).style.merge(valueStyle),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = text.width;
      text.dispose();
      final valueText = Text(
        value,
        key: valueKey,
        textAlign: TextAlign.right,
        softWrap: false,
        style: valueStyle,
      );
      if (width > (constraints.maxWidth - gap) * .4) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            label,
            const SizedBox(height: 4),
            if (width > constraints.maxWidth)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true,
                child: valueText,
              )
            else
              valueText,
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: label),
          SizedBox(width: gap),
          Expanded(flex: 2, child: valueText),
        ],
      );
    },
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 5),
    child: Text(
      text,
      style: const TextStyle(fontSize: 11, color: AquaColors.muted),
    ),
  );
}

const _heading = TextStyle(fontSize: 15, fontWeight: FontWeight.w700);
bool _isSeed(String category) {
  final value = category.toLowerCase();
  return value.contains('seed') ||
      value.contains('pl purchase') ||
      value.contains('transport');
}

String _category(String? category) => switch (category?.trim().toLowerCase()) {
  'probiotic' || 'probiotics' => 'Probiotics',
  'mineral' || 'minerals' => 'Minerals',
  'supplement' || 'supplements' => 'Supplements',
  'chemical' || 'chemicals' => 'Chemicals',
  _ => 'Other expenses',
};
DateTime _calendar(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);
double? _finite(double? value) =>
    value != null && value.isFinite ? value : null;
double _round(double value) => (value * 100).round() / 100;
String _number(double value) =>
    NumberFormat('#,##0.###', 'en_IN').format(value);
String _money(double? value) => value == null || !value.isFinite
    ? '—'
    : NumberFormat.currency(
        locale: 'en_IN',
        symbol: '₹',
        decimalDigits: 2,
      ).format(value);
