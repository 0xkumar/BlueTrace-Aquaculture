import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/data/pond_cycle_history_repository.dart';
import '../../core/data/running_pond_cycle_provider.dart';
import '../../core/domain/pond_economics.dart';
import '../../core/models/models.dart';
import 'pond_history_tables.dart';

const _historyLine = AquaColors.line;
const _historyInk = AquaColors.ink;

/// Compact running-cycle economics. Every quantity and cost is cycle-scoped.
class PondHistoryEconomics extends StatelessWidget {
  const PondHistoryEconomics({
    super.key,
    required this.cycle,
    this.valuation,
    this.today,
  });
  final PondCycleArchive cycle;
  final PondCycleValuation? valuation;
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final history = cycle.history;
    final financials = history.financials;
    if (financials == null) {
      return Text(
        history.financialError ??
            'Financial details are unavailable for this account.',
      );
    }
    final counts = [...history.counts]
      ..sort((a, b) => b.date.compareTo(a.date));
    final count = counts.firstOrNull;
    final farmToday =
        today ??
        DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    String dayKey(DateTime date) => DateFormat('yyyy-MM-dd').format(date);
    final outgoing = history.feedTransfers.where(
      (transfer) => !transfer.incoming,
    );
    double feedForBiomass(PondFeedHistoryEntry entry) {
      var kg = entry.quantityKg;
      for (final transfer in outgoing) {
        if (dayKey(entry.date).compareTo(dayKey(transfer.date)) <= 0) {
          kg *= (transfer.remainingFraction ?? 1).clamp(0, 1);
        }
      }
      return kg;
    }

    final positiveDays = history.feedEntries
        .where((feed) => feed.quantityKg > 0)
        .map((feed) => dayKey(feed.date))
        .toSet();
    final dailyFeed = [
      for (final feed in history.feedEntries)
        DailyPondFeed(date: feed.date, kilograms: feedForBiomass(feed)),
      for (final day in history.feedDays)
        if (day.fasting && !positiveDays.contains(dayKey(day.date)))
          DailyPondFeed(date: day.date, kilograms: 0, fasting: true),
    ];
    // An unfinished calendar day is not a missed feeding day. When today has
    // no saved feed/fasting record, use the completed three-day window ending
    // yesterday, rather than reporting today as an absent day.
    final hasToday = dailyFeed.any(
      (feed) => dayKey(feed.date) == dayKey(farmToday),
    );
    final windowEnd = hasToday
        ? farmToday
        : farmToday.subtract(const Duration(days: 1));
    final result = PondEconomics.calculate(
      today: windowEnd,
      latestCountPerKg: count?.count,
      latestCountDate: count?.date,
      recentDailyFeed: dailyFeed,
      countPrices: valuation?.prices ?? const {},
      approvedFeedPercent: valuation?.feedPercent,
      seedAndTransportRupees: financials.seedAndTransportRupees,
      totalFeedCostRupees: financials.totalFeedCostRupees,
      applicationExpensesRupees: financials.applicationExpensesRupees,
      otherManualExpensesRupees: financials.otherManualExpensesRupees,
      realizedHarvestRevenueRupees: financials.realizedHarvestRevenueRupees,
      isCropClosed: !cycle.cycle.isRunning,
    );
    final costsComplete =
        cycle.costsComplete &&
        financials.costsComplete != false &&
        !history.feedEntries.any(
          (feed) => feed.quantityKg > 0 && feed.costRupees == null,
        ) &&
        !history.applications.any((entry) => entry.amount == null);
    final revenueComplete =
        cycle.revenueComplete &&
        financials.revenueComplete != false &&
        !history.harvestRecords.any(
          (harvest) =>
              !harvest.revenueExcludedFromEstimate &&
              harvest.totalPriceRupees == null,
        );
    final profit = costsComplete && revenueComplete
        ? result.projectedProfitRupees
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HistoryCard(
          title: 'Pond Economics',
          tint: AquaColors.brandSoft,
          children: [
            _HistoryValue(
              'Harvest Revenue',
              _money(result.realizedHarvestRevenueRupees),
            ),
            _HistoryValue(
              'Standing pond value',
              _money(result.pondValueRupees),
            ),
            _HistoryValue(
              'Total Cycle Expenses',
              _money(result.totalExpensesRupees),
            ),
            const Divider(height: 16),
            _HistoryValue(
              'Estimated profit/Loss',
              _money(profit),
              strong: true,
            ),
          ],
        ),
        const SizedBox(height: 12),
        _HistoryCard(
          title: 'Expense Breakdown',
          children: [
            _HistoryValue(
              'Seed & Transport',
              _money(financials.seedAndTransportRupees),
            ),
            _HistoryValue(
              'Total Feed used',
              '${_number(cycle.totalFeedUsed)} kg',
            ),
            _HistoryValue(
              'Fed in this pond',
              '${_number(pondHistoryActualFeedKg(history))} kg',
            ),
            _HistoryValue(
              'Feed Carried in',
              '${_number(pondHistoryCarriedFeedKg(history))} kg',
            ),
            _HistoryValue(
              'Feed shifted out',
              '${_number(pondHistoryTransferredOutFeedKg(history))} kg',
            ),
            _HistoryValue(
              'Total feed cost',
              _money(financials.totalFeedCostRupees),
            ),
            _HistoryValue(
              'Application Expenses',
              _money(financials.applicationExpensesRupees),
            ),
            _HistoryValue(
              'Other recorded Expenses',
              _money(financials.otherManualExpensesRupees),
            ),
            const Divider(height: 16),
            _HistoryValue(
              'Total pond Expenses',
              _money(result.totalExpensesRupees),
              strong: true,
            ),
            if (!costsComplete)
              const Text(
                'Known Store costs only',
                style: TextStyle(fontSize: 12, color: AquaColors.muted),
              ),
            if (!revenueComplete)
              const Text(
                'Some sale prices are not recorded',
                style: TextStyle(fontSize: 12, color: AquaColors.muted),
              ),
          ],
        ),
      ],
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({
    required this.title,
    required this.children,
    this.tint = Colors.white,
  });
  final String title;
  final List<Widget> children;
  final Color tint;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 9),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: tint,
      border: Border.all(color: _historyLine),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: _historyInk,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (children.isNotEmpty) const SizedBox(height: 8),
        ...children,
      ],
    ),
  );
}

class _HistoryValue extends StatelessWidget {
  const _HistoryValue(this.label, this.value, {this.strong = false});
  final String label, value;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 4,
          child: Text(
            label,
            style: TextStyle(
              color: strong ? _historyInk : AquaColors.muted,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
              fontSize: 13,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 4,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: _historyInk,
              fontSize: 13,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

String _money(double? value) => value == null
    ? 'Unavailable'
    : NumberFormat.currency(
        locale: 'en_IN',
        symbol: '₹',
        decimalDigits: 2,
      ).format(value);
String _number(double value) =>
    NumberFormat('#,##0.###', 'en_IN').format(value);
