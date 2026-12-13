import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/domain/pond_history_doc.dart';
import '../../core/models/models.dart';

class PondHistoryOtherExpenses extends StatelessWidget {
  const PondHistoryOtherExpenses({
    super.key,
    required this.history,
    this.emptyMessage = 'No other expenses recorded for this cycle.',
  });
  final PondHistory history;
  final String emptyMessage;

  static String money(double value) => NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: (value * 100).round() % 100 == 0 ? 0 : 2,
  ).format(value);

  IconData iconFor(String type) => switch (type) {
    'Labour' => Icons.people_outline,
    'Electricity' => Icons.bolt_outlined,
    'Machinery repairs' => Icons.build_outlined,
    'Generator costs' => Icons.electrical_services_outlined,
    _ => Icons.receipt_long_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final financials = history.financials;
    if (financials == null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          history.financialError ??
              'Financial details are unavailable for this account.',
          style: const TextStyle(color: AquaColors.muted),
        ),
      );
    }
    final entries =
        financials.expenses.where((e) => e.dailyInputType != null).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    final totalPaise = entries.fold<int>(
      0,
      (sum, e) => sum + (e.amountRupees * 100).round(),
    );
    final days = <DateTime, List<PondExpenseHistoryEntry>>{};
    for (final entry in entries) {
      days.putIfAbsent(DateUtils.dateOnly(entry.date), () => []).add(entry);
    }
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const ValueKey('total-other-expenses'),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: const Color(0xffc8d9da)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Total Other Expenses',
                  style: TextStyle(
                    fontSize: large ? 12 : 14,
                    fontWeight: FontWeight.w600,
                    color: AquaColors.ink,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                fit: FlexFit.tight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    money(totalPaise / 100),
                    key: const ValueKey('other-expenses-total-amount'),
                    style: TextStyle(
                      fontSize: large ? 18 : 23,
                      fontWeight: FontWeight.w700,
                      color: AquaColors.brand,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (entries.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AquaColors.line),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              emptyMessage,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: AquaColors.muted),
            ),
          ),
        for (final day in days.entries) ...[
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: const Color(0xffcbdadc)),
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  color: const Color(0xffedf5f5),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 16,
                    runSpacing: 3,
                    children: [
                      Text(
                        DateFormat('dd MMM yyyy').format(day.key),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AquaColors.brand,
                        ),
                      ),
                      Text(
                        'DOC ${pondHistoryCultureDay(history, day.key) ?? '—'}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AquaColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                for (final (index, entry) in day.value.indexed) ...[
                  const Divider(height: 1, color: AquaColors.line),
                  Padding(
                    key: ValueKey(
                      'history-expense-${day.key.toIso8601String()}-$index',
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 14,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!large) ...[
                          Container(
                            width: 32,
                            height: 35,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: const Color(0xfff0f6f5),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              iconFor(entry.dailyInputType!),
                              size: 18,
                              color: AquaColors.brand,
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (large) ...[
                                Text(
                                  entry.dailyInputType!,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  money(entry.amountRupees),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ] else
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        entry.dailyInputType!,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 9),
                                    Text(
                                      money(entry.amountRupees),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              if (entry.description?.trim().isNotEmpty ==
                                  true) ...[
                                const SizedBox(height: 4),
                                Text(
                                  entry.description!,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    height: 1.65,
                                    color: AquaColors.muted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }
}
