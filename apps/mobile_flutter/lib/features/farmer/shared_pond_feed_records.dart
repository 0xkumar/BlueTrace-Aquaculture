import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/domain/pond_history_doc.dart';
import '../../core/models/models.dart';
import 'pond_history_tables.dart';
import 'shared_pond_design.dart';

/// Read-only feed weeks on the page's existing scroll view, built lazily.
class SharedPondFeedRecords extends StatelessWidget {
  const SharedPondFeedRecords({
    super.key,
    required this.history,
    required this.code,
    required this.weeks,
  });
  final PondHistory history;
  final String code;
  final List<PondHistoryWeek> weeks;

  @override
  Widget build(BuildContext context) {
    final byDay = <String, List<PondFeedHistoryEntry>>{};
    for (final entry in history.feedEntries) {
      byDay.putIfAbsent(_key(entry.date), () => []).add(entry);
    }
    final fasting = {
      for (final day in history.feedDays)
        if (day.fasting) _key(day.date),
    };
    if (weeks.isEmpty) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 28),
          child: SharedPondCard(
            padding: EdgeInsets.all(24),
            child: Column(
              children: [
                Text('No feed records yet', style: SharedPondDesign.section),
                SizedBox(height: 8),
                Text(
                  'Feed saved by the pond owner will appear here, grouped by week.',
                  textAlign: TextAlign.center,
                  style: SharedPondDesign.body,
                ),
              ],
            ),
          ),
        ),
      );
    }
    return SliverMainAxisGroup(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverList.builder(
            itemCount: weeks.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: _FeedWeek(
                key: ValueKey('shared-feed-week-${_key(weeks[index].start)}'),
                week: weeks[index],
                history: history,
                byDay: byDay,
                fasting: fasting,
                code: code,
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '— No saved record · 0 Fasting\nFuture dates are hidden.',
                  style: SharedPondDesign.small,
                ),
                const SizedBox(height: 20),
                Text(
                  'You’ve reached the start of this cycle.',
                  textAlign: TextAlign.center,
                  style: SharedPondDesign.small.copyWith(fontSize: 11),
                ),
                const SharedPondFooter(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _FeedWeek extends StatelessWidget {
  const _FeedWeek({
    super.key,
    required this.week,
    required this.history,
    required this.byDay,
    required this.fasting,
    required this.code,
  });
  final PondHistoryWeek week;
  final PondHistory history;
  final Map<String, List<PondFeedHistoryEntry>> byDay;
  final Set<String> fasting;
  final String code;

  @override
  Widget build(BuildContext context) {
    final entries = [
      for (final day in week.dates)
        ...byDay[_key(day)] ?? <PondFeedHistoryEntry>[],
    ];
    final total = entries.fold<double>(
      0,
      (sum, entry) => sum + entry.quantityKg,
    );
    final products = <String, (String, double)>{};
    for (final entry in entries) {
      final name = _productName(entry);
      final previous = products[name.toLowerCase()];
      products[name.toLowerCase()] = (
        previous?.$1 ?? name,
        (previous?.$2 ?? 0) + entry.quantityKg,
      );
    }
    final current = DateUtils.isSameDay(week.end, DateTime.now());
    return Semantics(
      label: 'Week ${week.weekNumber} feed records',
      child: SharedPondCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              decoration: const BoxDecoration(
                color: SharedPondDesign.tonal,
                border: Border(bottom: BorderSide(color: Color(0xFFD5E3E5))),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 7,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Week ${week.weekNumber}',
                              style: SharedPondDesign.section.copyWith(
                                fontSize: 15,
                              ),
                            ),
                            if (current)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF9FDFD),
                                  border: Border.all(
                                    color: const Color(0xFFC1D9DD),
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'Current',
                                  style: SharedPondDesign.small.copyWith(
                                    fontSize: 9,
                                    color: AquaColors.brand,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${DateFormat('dd MMM').format(week.start)} – ${DateFormat('dd MMM yyyy').format(week.end)}',
                          style: SharedPondDesign.small,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: SharedPondDesign.number(
                                  total,
                                  decimals: 2,
                                ),
                              ),
                              const TextSpan(
                                text: ' kg',
                                style: SharedPondDesign.small,
                              ),
                            ],
                          ),
                          key: ValueKey(
                            'shared-feed-total-${_key(week.start)}',
                          ),
                          textAlign: TextAlign.right,
                          style: SharedPondDesign.value.copyWith(
                            fontSize: 21,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Week total',
                          style: SharedPondDesign.small.copyWith(fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Table(
              key: ValueKey('shared-feed-table-$code-${_key(week.start)}'),
              columnWidths: const {
                0: FlexColumnWidth(29),
                1: FlexColumnWidth(43),
                2: FlexColumnWidth(28),
              },
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              border: const TableBorder(
                horizontalInside: BorderSide(color: Color(0xFFE5ECEB)),
              ),
              children: [
                TableRow(
                  decoration: const BoxDecoration(color: Color(0xFFFBFCFC)),
                  children: [
                    _cell('Date / DOC', heading: true),
                    _cell('Feed name', heading: true),
                    _cell('Total (kg)', heading: true, right: true),
                  ],
                ),
                for (final day in week.dates.reversed) _dayRow(context, day),
              ],
            ),
            if (products.isNotEmpty)
              Container(
                key: ValueKey('shared-feed-products-${_key(week.start)}'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 12,
                ),
                decoration: const BoxDecoration(
                  color: Color(0xFFFBFCFC),
                  border: Border(top: BorderSide(color: Color(0xFFE2EAE9))),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) => Wrap(
                    spacing: 14,
                    runSpacing: 8,
                    children: [
                      for (final product in products.values)
                        SizedBox(
                          width: (constraints.maxWidth - 14) / 2,
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(text: '${product.$1}: '),
                                TextSpan(
                                  text:
                                      '${SharedPondDesign.number(product.$2, decimals: 2)} kg',
                                  style: const TextStyle(color: AquaColors.ink),
                                ),
                              ],
                            ),
                            style: SharedPondDesign.small.copyWith(
                              height: 1.55,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  TableRow _dayRow(BuildContext context, DateTime day) {
    final entries = byDay[_key(day)] ?? const <PondFeedHistoryEntry>[];
    final isFasting = entries.isEmpty && fasting.contains(_key(day));
    final doc = pondHistoryCultureDay(history, day);
    final total = entries.fold<double>(
      0,
      (sum, entry) => sum + entry.quantityKg,
    );
    final today = DateUtils.isSameDay(day, DateTime.now());
    return TableRow(
      key: ValueKey('shared-feed-day-${_key(day)}'),
      decoration: today ? const BoxDecoration(color: Color(0xFFF4F9FA)) : null,
      children: [
        Padding(
          padding: _padding(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                DateFormat('dd MMM').format(day),
                style: SharedPondDesign.value.copyWith(
                  fontSize: 14,
                  color: today ? AquaColors.brand : AquaColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'DOC ${doc ?? '—'}',
                style: SharedPondDesign.small.copyWith(fontSize: 11),
              ),
            ],
          ),
        ),
        _cell(
          entries.isEmpty
              ? (isFasting ? 'Fasting' : 'Not recorded')
              : entries.map(_productName).toSet().join('\n'),
          color: isFasting
              ? AquaColors.success
              : entries.isEmpty
              ? SharedPondDesign.secondary
              : null,
          fontSize: entries.isEmpty ? 11 : 14,
        ),
        _cell(
          entries.isNotEmpty
              ? SharedPondDesign.number(total, decimals: 2)
              : isFasting
              ? '0'
              : '—',
          right: true,
          fontSize: 15,
        ),
      ],
    );
  }

  EdgeInsets _padding(BuildContext context) => EdgeInsets.symmetric(
    horizontal: MediaQuery.sizeOf(context).width <= 350 ? 9 : 12,
    vertical: 10,
  );

  Widget _cell(
    String value, {
    bool heading = false,
    bool right = false,
    Color? color,
    double fontSize = 14,
  }) => Builder(
    builder: (context) => Padding(
      padding: _padding(context),
      child: Text(
        value,
        textAlign: right ? TextAlign.right : TextAlign.left,
        style: heading
            ? SharedPondDesign.small
            : SharedPondDesign.value.copyWith(fontSize: fontSize, color: color),
      ),
    ),
  );
}

String _key(DateTime day) => DateFormat('yyyy-MM-dd').format(day);
String _productName(PondFeedHistoryEntry entry) {
  final name = entry.productName?.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (name != null && name.isNotEmpty) return name;
  return entry.label?.trim().toLowerCase() == 'daily balance'
      ? 'Daily balance'
      : 'Not recorded';
}
