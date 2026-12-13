import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/domain/pond_history_doc.dart';

/// A Sunday–Saturday calendar week, clipped to a crop's start and end dates.
/// A midweek start has a shorter first week; separate crops restart at week 1.
class PondHistoryWeek {
  const PondHistoryWeek({
    required this.cropStart,
    required this.weekNumber,
    required this.dates,
  });

  final DateTime cropStart;
  final int weekNumber;
  final List<DateTime> dates;

  DateTime get start => dates.first;
  DateTime get end => dates.last;
}

DateTime _day(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);
String _dayKey(DateTime value) => DateFormat('yyyy-MM-dd').format(value);
String _shortDate(DateTime value) => DateFormat('dd MMM').format(value);
String _shortYearDate(DateTime value) => DateFormat('dd MMM yy').format(value);
String _number(num value, {int digits = 2}) =>
    value.toStringAsFixed(digits).replaceFirst(RegExp(r'\.?0+$'), '');

double pondHistoryActualFeedKg(PondHistory history) =>
    history.feedEntries.fold<double>(0, (sum, entry) => sum + entry.quantityKg);

double pondHistoryCarriedFeedKg(PondHistory history) => history.feedTransfers
    .where((entry) => entry.incoming)
    .fold<double>(0, (sum, entry) => sum + entry.feedKg);

double pondHistoryTransferredOutFeedKg(PondHistory history) => history
    .feedTransfers
    .where((entry) => !entry.incoming)
    .fold<double>(0, (sum, entry) => sum + entry.feedKg);

double pondHistoryTotalFeedKg(PondHistory history) =>
    pondHistoryActualFeedKg(history) +
    pondHistoryCarriedFeedKg(history) -
    pondHistoryTransferredOutFeedKg(history);

/// Builds weeks through the current day for an active crop, including weeks
/// without saved records. Closed crops end at their closing date or their last
/// recorded event. Blank elapsed days stay visible; future days are omitted.
List<PondHistoryWeek> buildPondHistoryWeeks(
  PondHistory history,
  Iterable<DateTime> eventDates, {
  DateTime? today,
}) {
  final events = eventDates.map(_day).toList()..sort();
  final currentDay = _day(today ?? DateTime.now());
  final cropByStart = <DateTime, DateTime?>{};
  for (final crop in history.cropCycles) {
    cropByStart[_day(crop.stockingDate)] = crop.closedAt == null
        ? null
        : _day(crop.closedAt!);
  }
  if (history.currentCropStartDate != null) {
    cropByStart.putIfAbsent(_day(history.currentCropStartDate!), () => null);
  }
  if (cropByStart.isEmpty && events.isEmpty) return const [];
  if (cropByStart.isEmpty) {
    cropByStart[events.first] = events.last;
  } else if (events.isNotEmpty &&
      events.first.isBefore(
        cropByStart.keys.reduce((a, b) => a.isBefore(b) ? a : b),
      )) {
    // Keep legacy entries that precede the earliest saved crop cycle.
    final earliestCrop = cropByStart.keys.reduce(
      (a, b) => a.isBefore(b) ? a : b,
    );
    cropByStart[events.first] = events.lastWhere(
      (date) => date.isBefore(earliestCrop),
    );
  }

  final starts = cropByStart.keys.toList()..sort();
  final result = <PondHistoryWeek>[];
  for (var cropIndex = 0; cropIndex < starts.length; cropIndex++) {
    final start = starts[cropIndex];
    final nextStart = cropIndex + 1 < starts.length
        ? starts[cropIndex + 1]
        : null;
    final lastPossible = nextStart?.subtract(const Duration(days: 1));
    final cropEvents = events.where(
      (date) =>
          !date.isBefore(start) &&
          (lastPossible == null || !date.isAfter(lastPossible)),
    );
    final lastEvent = cropEvents.isEmpty ? null : cropEvents.last;
    final closed = cropByStart[start];
    var end = closed ?? (nextStart == null ? currentDay : start);
    if (lastEvent != null && lastEvent.isAfter(end)) end = lastEvent;
    if (lastPossible != null && end.isAfter(lastPossible)) end = lastPossible;
    if (end.isAfter(currentDay)) end = currentDay;
    if (end.isBefore(start)) continue;
    var weekStart = start;
    var weekNumber = 1;
    while (!weekStart.isAfter(end)) {
      final saturday = weekStart.add(
        Duration(days: (DateTime.saturday - weekStart.weekday + 7) % 7),
      );
      final weekEnd = saturday.isAfter(end) ? end : saturday;
      result.add(
        PondHistoryWeek(
          cropStart: start,
          weekNumber: weekNumber,
          dates: List.generate(
            weekEnd.difference(weekStart).inDays + 1,
            (dayIndex) => weekStart.add(Duration(days: dayIndex)),
          ),
        ),
      );
      weekStart = saturday.add(const Duration(days: 1));
      weekNumber++;
    }
  }
  return result.reversed.toList();
}

DateTime? _pondHistoryDocOrigin(PondHistory history, PondHistoryWeek week) =>
    pondHistoryCultureOrigin(history, week.cropStart);

class PondFeedWeeklyTables extends StatefulWidget {
  const PondFeedWeeklyTables({
    super.key,
    required this.history,
    this.viewStorageId,
    this.compactLayout = false,
    this.onEditDate,
  });
  final PondHistory history;

  /// Keeps each pond/cycle's view choice separate within the current route.
  final String? viewStorageId;

  /// Selected-cycle history uses a small filter and tables that fit the page.
  final bool compactLayout;
  final ValueChanged<DateTime>? onEditDate;

  @override
  State<PondFeedWeeklyTables> createState() => _PondFeedWeeklyTablesState();
}

class _PondFeedWeeklyTablesState extends State<PondFeedWeeklyTables> {
  bool _detailed = false;

  String get _viewStorageIdentifier =>
      'pond-feed-history-view:${widget.viewStorageId ?? 'default'}';

  void _restoreView({bool reset = false}) {
    final saved = PageStorage.maybeOf(
      context,
    )?.readState(context, identifier: _viewStorageIdentifier);
    if (saved is bool) {
      _detailed = saved;
    } else if (reset) {
      _detailed = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restoreView();
  }

  @override
  void didUpdateWidget(covariant PondFeedWeeklyTables oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewStorageId != widget.viewStorageId) {
      _restoreView(reset: true);
    }
  }

  void _selectView(bool detailed) {
    setState(() => _detailed = detailed);
    // An explicit identifier keeps this bool separate from saved scroll offsets.
    PageStorage.maybeOf(
      context,
    )?.writeState(context, detailed, identifier: _viewStorageIdentifier);
  }

  @override
  Widget build(BuildContext context) {
    final history = widget.history;
    final byDay = <String, List<PondFeedHistoryEntry>>{};
    for (final feed in history.feedEntries) {
      byDay.putIfAbsent(_dayKey(feed.date), () => []).add(feed);
    }
    final fastingDays = {
      for (final day in history.feedDays)
        if (day.fasting) _dayKey(day.date),
    };
    final weeks = buildPondHistoryWeeks(history, [
      ...history.feedEntries.map((entry) => entry.date),
      ...history.feedDays.map((entry) => entry.date),
    ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.compactLayout)
          Row(
            children: [
              Expanded(
                child: Text(
                  'Feed records',
                  style: _feedHistoryLabel.copyWith(fontSize: 17),
                ),
              ),
              _FeedHistoryCompactFilter(
                detailed: _detailed,
                onChanged: _selectView,
              ),
            ],
          )
        else
          _FeedHistoryViewSelector(detailed: _detailed, onChanged: _selectView),
        const SizedBox(height: 16),
        if (weeks.isEmpty)
          const _EmptyTableMessage('No feed records or crop dates yet.'),
        for (final week in weeks) ...[
          _FeedHistoryWeekCard(
            key: ValueKey('feed-history-week-${_dayKey(week.start)}'),
            week: week,
            history: history,
            byDay: byDay,
            fastingDays: fastingDays,
            detailed: _detailed,
            compactLayout: widget.compactLayout,
            onEditDate: widget.onEditDate,
          ),
          const SizedBox(height: 36),
        ],
      ],
    );
  }
}

const _feedHistoryText = TextStyle(
  fontSize: 13,
  height: 1.4,
  color: AquaColors.ink,
);
const _feedHistoryLabel = TextStyle(
  fontSize: 13,
  height: 1.4,
  fontWeight: FontWeight.w600,
  color: AquaColors.ink,
);

class _FeedHistoryViewSelector extends StatelessWidget {
  const _FeedHistoryViewSelector({
    required this.detailed,
    required this.onChanged,
  });
  final bool detailed;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: AquaColors.informationSoft,
      border: Border.all(color: AquaColors.line),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      children: [
        _option('General View', false),
        const SizedBox(width: 4),
        _option('Detailed View', true),
      ],
    ),
  );

  Widget _option(String label, bool value) {
    final selected = detailed == value;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? AquaColors.brand : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            key: ValueKey(
              value
                  ? 'feed-history-view-detailed'
                  : 'feed-history-view-general',
            ),
            onTap: () => onChanged(value),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              constraints: const BoxConstraints(minHeight: 42),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: _feedHistoryLabel.copyWith(
                  color: selected ? Colors.white : AquaColors.brandStrong,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeedHistoryCompactFilter extends StatelessWidget {
  const _FeedHistoryCompactFilter({
    required this.detailed,
    required this.onChanged,
  });
  final bool detailed;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: PopupMenuButton<bool>(
      key: const ValueKey('feed-history-view-filter'),
      tooltip: 'Filter feed view',
      initialValue: detailed,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      onSelected: onChanged,
      itemBuilder: (context) => [
        CheckedPopupMenuItem<bool>(
          key: const ValueKey('feed-history-view-general'),
          value: false,
          checked: !detailed,
          child: const Text('General View', style: _feedHistoryText),
        ),
        CheckedPopupMenuItem<bool>(
          key: const ValueKey('feed-history-view-detailed'),
          value: true,
          checked: detailed,
          child: const Text('Detailed View', style: _feedHistoryText),
        ),
      ],
      child: Semantics(
        button: true,
        label: 'Feed view, ${detailed ? 'Detailed View' : 'General View'}',
        child: Container(
          constraints: BoxConstraints(
            minHeight: 36,
            maxWidth: math.min(180, MediaQuery.sizeOf(context).width * .48),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: AquaColors.line),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  detailed ? 'Detailed view' : 'General view',
                  style: _feedHistoryLabel.copyWith(
                    fontSize: 12,
                    color: AquaColors.brandStrong,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.expand_more_rounded,
                size: 16,
                color: AquaColors.brand,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _FeedHistoryWeekCard extends StatelessWidget {
  const _FeedHistoryWeekCard({
    super.key,
    required this.week,
    required this.history,
    required this.byDay,
    required this.fastingDays,
    required this.detailed,
    required this.compactLayout,
    this.onEditDate,
  });
  final PondHistoryWeek week;
  final PondHistory history;
  final Map<String, List<PondFeedHistoryEntry>> byDay;
  final Set<String> fastingDays;
  final bool detailed;
  final bool compactLayout;
  final ValueChanged<DateTime>? onEditDate;

  DateTime? get _docOrigin => _pondHistoryDocOrigin(history, week);

  @override
  Widget build(BuildContext context) {
    final entries = [
      for (final date in week.dates)
        ...byDay[_dayKey(date)] ?? const <PondFeedHistoryEntry>[],
    ];
    final total = entries.fold<double>(
      0,
      (sum, entry) => sum + entry.quantityKg,
    );
    final products = <String, _FeedHistoryProductTotal>{};
    for (final entry in entries) {
      final name = _feedHistoryProductName(entry);
      final key = name.toLowerCase();
      final previous = products[key];
      products[key] = _FeedHistoryProductTotal(
        name: previous?.name ?? name,
        quantity: (previous?.quantity ?? 0) + entry.quantityKg,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          key: ValueKey('feed-history-week-heading-${_dayKey(week.start)}'),
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                'Week ${week.weekNumber}',
                style: _feedHistoryLabel.copyWith(fontSize: 14),
              ),
              Text(
                '${_shortDate(week.start)} – ${_shortDate(week.end)}',
                style: const TextStyle(
                  color: AquaColors.muted,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        Container(
          key: ValueKey('feed-history-week-table-card-${_dayKey(week.start)}'),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: AquaColors.line),
            borderRadius: BorderRadius.circular(10),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (detailed && compactLayout)
                _table(detailed: true)
              else if (detailed) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.swipe_left_alt_rounded,
                        size: 18,
                        color: AquaColors.muted,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          entries.any((entry) => entry.session > 4)
                              ? 'Swipe for totals · Feed 5+ included in Total Feed'
                              : 'Swipe to see all feeding times and totals',
                          style: const TextStyle(
                            color: AquaColors.muted,
                            fontSize: 11,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    key: PageStorageKey(
                      'feed-history-detailed-scroll-${_dayKey(week.start)}',
                    ),
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: math.max(
                        constraints.maxWidth,
                        620 * MediaQuery.textScalerOf(context).scale(1),
                      ),
                      child: _table(detailed: true),
                    ),
                  ),
                ),
              ] else
                _table(detailed: false),
              if (products.isNotEmpty)
                _FeedHistoryProductTotals(
                  key: ValueKey(
                    'feed-history-product-totals-${_dayKey(week.start)}',
                  ),
                  products: products.values.toList(),
                ),
              Container(
                key: ValueKey('feed-history-week-total-${_dayKey(week.start)}'),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(
                    top: BorderSide(color: AquaColors.line, width: .6),
                  ),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('Weekly total', style: _feedHistoryLabel),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '${_number(total)} kg',
                        textAlign: TextAlign.right,
                        style: _feedHistoryLabel.copyWith(
                          fontSize: 18,
                          color: AquaColors.ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _table({required bool detailed}) => Table(
    key: ValueKey(
      'feed-history-${detailed ? 'detailed' : 'general'}-table-${_dayKey(week.start)}',
    ),
    columnWidths: detailed && compactLayout
        ? const {
            0: FlexColumnWidth(.22),
            1: FlexColumnWidth(.1525),
            2: FlexColumnWidth(.1525),
            3: FlexColumnWidth(.1525),
            4: FlexColumnWidth(.1525),
            5: FlexColumnWidth(.17),
          }
        : detailed
        ? const {
            0: FixedColumnWidth(98),
            1: FlexColumnWidth(),
            2: FlexColumnWidth(),
            3: FlexColumnWidth(),
            4: FlexColumnWidth(),
            5: FlexColumnWidth(1.15),
          }
        : const {
            0: FlexColumnWidth(.9),
            1: FlexColumnWidth(1.65),
            2: FlexColumnWidth(.9),
          },
    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
    border: TableBorder(
      horizontalInside: const BorderSide(color: AquaColors.line, width: .6),
      verticalInside: detailed && compactLayout
          ? const BorderSide(color: AquaColors.line, width: .6)
          : BorderSide.none,
    ),
    children: [
      TableRow(
        decoration: const BoxDecoration(color: AquaColors.informationSoft),
        children: [
          _FeedHistoryCell(
            'Date / DOC',
            heading: true,
            compact: detailed && compactLayout,
          ),
          if (detailed)
            for (var session = 1; session <= 4; session++)
              _FeedHistoryCell(
                'Feed $session',
                heading: true,
                right: true,
                compact: compactLayout,
              )
          else
            const _FeedHistoryCell('Feed Name', heading: true),
          _FeedHistoryCell(
            'Total Feed\n(kg)',
            heading: true,
            right: true,
            compact: detailed && compactLayout,
          ),
        ],
      ),
      for (final date in week.dates.reversed) _row(date, detailed: detailed),
    ],
  );

  TableRow _row(DateTime date, {required bool detailed}) {
    final entries = byDay[_dayKey(date)] ?? const <PondFeedHistoryEntry>[];
    final fasting = entries.isEmpty && fastingDays.contains(_dayKey(date));
    final total = entries.fold<double>(
      0,
      (sum, entry) => sum + entry.quantityKg,
    );
    final products = <String, String>{};
    final sessions = List<double?>.filled(4, null);
    for (final entry in entries) {
      final name = _feedHistoryProductName(entry);
      products.putIfAbsent(name.toLowerCase(), () => name);
      if (entry.session >= 1 && entry.session <= 4) {
        sessions[entry.session - 1] =
            (sessions[entry.session - 1] ?? 0) + entry.quantityKg;
      }
    }
    final origin = _docOrigin;
    final doc = origin == null ? null : _day(date).difference(origin).inDays;
    return TableRow(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: detailed && compactLayout ? 4 : 10,
            vertical: 10,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _shortDate(date),
                style: detailed && compactLayout
                    ? _feedHistoryText.copyWith(fontSize: 12)
                    : _feedHistoryText,
              ),
              const SizedBox(height: 2),
              Text(
                doc == null ? 'DOC —' : 'DOC $doc',
                style: TextStyle(
                  fontSize: detailed && compactLayout ? 10.5 : 11,
                  height: 1.4,
                  color: AquaColors.muted,
                ),
              ),
            ],
          ),
        ),
        if (detailed)
          for (final quantity in sessions)
            _FeedHistoryCell(
              quantity == null ? '—' : _number(quantity),
              right: true,
              compact: compactLayout,
            )
        else
          _FeedHistoryCell(
            products.isEmpty
                ? fasting
                      ? 'Fasting'
                      : '—'
                : products.values.join('\n'),
            minimumLines: 2,
          ),
        if (!detailed && onEditDate != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: _HistoryEditableValue(
              key: ValueKey('edit-feed-${_dayKey(date)}'),
              label: 'Edit feed for ${_shortDate(date)}',
              onEdit: () => onEditDate!(date),
              value: Text(
                entries.isNotEmpty
                    ? _number(total)
                    : fasting
                    ? '0'
                    : '—',
                key: ValueKey('feed-daily-total-${_dayKey(date)}'),
                style: _feedHistoryText.copyWith(
                  color: entries.isEmpty && !fasting ? AquaColors.muted : null,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          )
        else
          _FeedHistoryCell(
            entries.isNotEmpty
                ? _number(total)
                : fasting
                ? '0'
                : '—',
            right: true,
            muted: entries.isEmpty && !fasting,
            compact: detailed && compactLayout,
          ),
      ],
    );
  }
}

String _feedHistoryProductName(PondFeedHistoryEntry entry) {
  final name = entry.productName?.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (name != null && name.isNotEmpty) return name;
  if (entry.label?.trim().toLowerCase() == 'daily balance') {
    return 'Daily balance';
  }
  return 'Not recorded';
}

class _FeedHistoryProductTotal {
  const _FeedHistoryProductTotal({required this.name, required this.quantity});
  final String name;
  final double quantity;
}

class _FeedHistoryProductTotals extends StatelessWidget {
  const _FeedHistoryProductTotals({super.key, required this.products});
  final List<_FeedHistoryProductTotal> products;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: AquaColors.line, width: .6)),
    ),
    padding: const EdgeInsets.fromLTRB(12, 7, 12, 10),
    child: Table(
      columnWidths: const {0: FlexColumnWidth(.64), 1: FlexColumnWidth(.36)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          children: [
            for (final (label, alignment) in [
              ('Feed type', TextAlign.left),
              ('Total feed (kg)', TextAlign.right),
            ])
              Padding(
                padding: const EdgeInsets.only(top: 3, bottom: 5),
                child: Text(
                  label,
                  textAlign: alignment,
                  style: _feedHistoryText.copyWith(
                    fontSize: 12,
                    color: AquaColors.muted,
                  ),
                ),
              ),
          ],
        ),
        for (final product in products)
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 4, 12, 4),
                child: Text(
                  product.name,
                  style: _feedHistoryText.copyWith(fontSize: 14),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  _number(product.quantity),
                  textAlign: TextAlign.right,
                  style: _feedHistoryLabel.copyWith(
                    fontSize: 14,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
      ],
    ),
  );
}

class _FeedHistoryCell extends StatelessWidget {
  const _FeedHistoryCell(
    this.text, {
    this.heading = false,
    this.right = false,
    this.muted = false,
    this.compact = false,
    this.minimumLines = 0,
  });
  final String text;
  final bool heading, right, muted, compact;
  final int minimumLines;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 10, vertical: 10),
    constraints: BoxConstraints(
      // Reserve two lines for one or two feed names, while allowing additional
      // names, wrapping and accessibility text sizes to grow naturally.
      minHeight: minimumLines == 0
          ? 0
          : MediaQuery.textScalerOf(context).scale(compact ? 12 : 13) *
                    1.4 *
                    minimumLines +
                20,
    ),
    alignment: right ? Alignment.centerRight : Alignment.centerLeft,
    child: Text(
      text,
      textAlign: right ? TextAlign.right : TextAlign.left,
      style: (heading ? _feedHistoryLabel : _feedHistoryText).copyWith(
        color: muted || text == '—' ? AquaColors.muted : null,
        fontSize: compact ? 12 : null,
        fontFeatures: right ? const [FontFeature.tabularFigures()] : null,
      ),
    ),
  );
}

class PondTreatmentWeeklyTables extends StatelessWidget {
  const PondTreatmentWeeklyTables({
    super.key,
    required this.history,
    this.onEdit,
  });
  final PondHistory history;
  final ValueChanged<PondApplicationHistoryEntry>? onEdit;

  @override
  Widget build(BuildContext context) {
    if (history.applications.isEmpty && onEdit == null) {
      return const _EmptyTableMessage(
        'No medicine or application records yet.',
      );
    }
    final weeks = buildPondHistoryWeeks(
      history,
      history.applications.map((entry) => entry.date),
    );
    List<PondApplicationHistoryEntry> entriesFor(PondHistoryWeek week) {
      final entries = history.applications
          .where(
            (entry) =>
                !_day(entry.date).isBefore(week.start) &&
                !_day(entry.date).isAfter(week.end),
          )
          .toList();
      if (onEdit != null) {
        for (final date in week.dates) {
          if (!entries.any((entry) => DateUtils.isSameDay(entry.date, date))) {
            entries.add(
              PondApplicationHistoryEntry(
                date: date,
                name: '—',
                quantity: null,
                unit: '',
                amount: null,
              ),
            );
          }
        }
      }
      return entries..sort((a, b) => b.date.compareTo(a.date));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final week in weeks) ...[
          if (onEdit != null ||
              history.applications.any(
                (entry) =>
                    !_day(entry.date).isBefore(week.start) &&
                    !_day(entry.date).isAfter(week.end),
              )) ...[
            _TreatmentHistoryWeekCard(
              week: week,
              history: history,
              onEdit: onEdit,
              entries: entriesFor(week),
            ),
            const SizedBox(height: 32),
          ],
        ],
      ],
    );
  }
}

class _TreatmentHistoryWeekCard extends StatelessWidget {
  const _TreatmentHistoryWeekCard({
    required this.week,
    required this.history,
    required this.entries,
    this.onEdit,
  });
  final PondHistoryWeek week;
  final PondHistory history;
  final List<PondApplicationHistoryEntry> entries;
  final ValueChanged<PondApplicationHistoryEntry>? onEdit;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AquaColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  'Week ${week.weekNumber}',
                  style: _feedHistoryLabel.copyWith(fontSize: 15),
                ),
                Text(
                  '${_shortDate(week.start)} – ${_shortDate(week.end)}',
                  style: _feedHistoryText.copyWith(
                    fontSize: 11,
                    color: AquaColors.muted,
                  ),
                ),
              ],
            ),
          ),
          Table(
            key: ValueKey('treatment-history-table-${_dayKey(week.start)}'),
            columnWidths: const {
              0: FlexColumnWidth(.25),
              1: FlexColumnWidth(.49),
              2: FlexColumnWidth(.26),
            },
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            border: const TableBorder(
              horizontalInside: BorderSide(color: AquaColors.line, width: .6),
            ),
            children: [
              TableRow(
                decoration: const BoxDecoration(color: AquaColors.brandSoft),
                children: [
                  for (final (label, alignment) in [
                    ('Date / DOC', TextAlign.left),
                    ('Application Name', TextAlign.left),
                    ('Quantity', TextAlign.right),
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 12,
                      ),
                      child: Text(
                        label,
                        textAlign: alignment,
                        style: _feedHistoryLabel.copyWith(fontSize: 12),
                      ),
                    ),
                ],
              ),
              for (final entry in entries)
                TableRow(
                  children: [
                    Container(
                      constraints: const BoxConstraints(minHeight: 62),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 11,
                      ),
                      alignment: Alignment.centerLeft,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_shortDate(entry.date), style: _feedHistoryText),
                          const SizedBox(height: 3),
                          Text(
                            pondHistoryCultureDay(history, entry.date) == null
                                ? 'DOC —'
                                : 'DOC ${pondHistoryCultureDay(history, entry.date)}',
                            style: _feedHistoryText.copyWith(
                              fontSize: 11,
                              color: AquaColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 11,
                      ),
                      child: Text(
                        entry.name,
                        style: _feedHistoryText.copyWith(fontSize: 14),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 11,
                      ),
                      child: _HistoryEditableValue(
                        key: ValueKey(
                          entry.id == null
                              ? 'edit-treatment-date-${_dayKey(entry.date)}'
                              : 'edit-treatment-${entry.id}',
                        ),
                        label: 'Open treatment for ${_shortDate(entry.date)}',
                        onEdit: onEdit == null ? null : () => onEdit!(entry),
                        value: Text.rich(
                          TextSpan(
                            text: entry.quantity == null
                                ? '—'
                                : _number(entry.quantity!, digits: 3),
                            children: [
                              if (entry.quantity != null &&
                                  entry.unit.trim().isNotEmpty)
                                TextSpan(
                                  text: ' ${entry.unit.trim()}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w400,
                                    color: AquaColors.muted,
                                  ),
                                ),
                            ],
                          ),
                          textAlign: TextAlign.right,
                          style: _feedHistoryLabel.copyWith(
                            fontSize: 14,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Number and pencil share a tap target without adding another table column.
class _HistoryEditableValue extends StatelessWidget {
  const _HistoryEditableValue({
    super.key,
    required this.value,
    required this.label,
    this.onEdit,
    this.shrinkWrap = false,
  });
  final Widget value;
  final String label;
  final VoidCallback? onEdit;
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) {
    if (onEdit == null) return value;
    return Align(
      alignment: Alignment.centerRight,
      widthFactor: shrinkWrap ? 1 : null,
      child: Semantics(
        button: true,
        label: label,
        child: InkWell(
          onTap: onEdit,
          borderRadius: BorderRadius.circular(4),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: value),
                const SizedBox(width: 10),
                const Icon(
                  Icons.edit_outlined,
                  size: 16,
                  color: AquaColors.brand,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PondTrayWeeklyTables extends StatefulWidget {
  const PondTrayWeeklyTables({
    super.key,
    required this.history,
    required this.trayCount,
    this.viewStorageId,
    this.onEditDate,
  });
  final PondHistory history;
  final int trayCount;
  final String? viewStorageId;
  final ValueChanged<DateTime>? onEditDate;

  @override
  State<PondTrayWeeklyTables> createState() => _PondTrayWeeklyTablesState();
}

class _PondTrayWeeklyTablesState extends State<PondTrayWeeklyTables> {
  String? _selectedWeekStart;
  String get _storageId =>
      'pond-tray-history-week:${widget.viewStorageId ?? 'default'}';
  List<PondHistoryWeek> get _weeks => buildPondHistoryWeeks(
    widget.history,
    widget.history.trayChecks.map((entry) => entry.date),
  );

  void _restoreWeek() {
    final saved = PageStorage.maybeOf(
      context,
    )?.readState(context, identifier: _storageId);
    _selectedWeekStart = saved is String && saved != 'all' ? saved : null;
  }

  void _validateWeek() {
    if (!_weeks.any((week) => _dayKey(week.start) == _selectedWeekStart)) {
      _selectedWeekStart = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restoreWeek();
    _validateWeek();
  }

  @override
  void didUpdateWidget(covariant PondTrayWeeklyTables oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewStorageId != widget.viewStorageId) _restoreWeek();
    _validateWeek();
  }

  void _selectWeek(String start) {
    setState(() => _selectedWeekStart = start == 'all' ? null : start);
    PageStorage.maybeOf(
      context,
    )?.writeState(context, start, identifier: _storageId);
  }

  @override
  Widget build(BuildContext context) {
    final history = widget.history;
    final count = math.max(
      widget.trayCount,
      history.trayChecks.fold<int>(
        0,
        (max, entry) => math.max(max, entry.readings.length),
      ),
    );
    if (count == 0) {
      return const _EmptyTableMessage(
        'No feeding trays are configured for this pond.',
      );
    }
    final weeks = _weeks;
    if (weeks.isEmpty) {
      return const _EmptyTableMessage('No check tray observations yet.');
    }
    final selected = weeks
        .where((week) => _dayKey(week.start) == _selectedWeekStart)
        .firstOrNull;
    final byDay = <String, List<PondTrayHistoryEntry>>{};
    for (final check in history.trayChecks) {
      if (selected == null ||
          (!_day(check.date).isBefore(selected.start) &&
              !_day(check.date).isAfter(selected.end))) {
        byDay.putIfAbsent(_dayKey(check.date), () => []).add(check);
      }
    }
    if (widget.onEditDate != null) {
      for (final week in selected == null ? weeks : [selected]) {
        for (final day in week.dates) {
          byDay.putIfAbsent(_dayKey(day), () => []);
        }
      }
    }
    for (final checks in byDay.values) {
      checks.sort((a, b) {
        final feedOrder = (b.feedNumber ?? 0).compareTo(a.feedNumber ?? 0);
        if (feedOrder != 0) return feedOrder;
        final elapsedOrder = (b.checkAfterMinutes ?? -1).compareTo(
          a.checkAfterMinutes ?? -1,
        );
        if (elapsedOrder != 0) return elapsedOrder;
        return (b.checkingAt ?? b.date).compareTo(a.checkingAt ?? a.date);
      });
    }
    final displayedWeeks = selected == null
        ? weeks
              .where(
                (week) =>
                    week.dates.any((day) => byDay.containsKey(_dayKey(day))),
              )
              .toList()
        : [selected];
    List<Widget> weekContent(PondHistoryWeek week) {
      final origin = _pondHistoryDocOrigin(history, week);
      return [
        for (final day in week.dates.reversed)
          if (byDay[_dayKey(day)] case final checks?) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text.rich(
                    TextSpan(
                      text: _shortDate(day),
                      children: [
                        TextSpan(
                          text: origin == null
                              ? '  DOC —'
                              : '  DOC ${day.difference(origin).inDays}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                            color: AquaColors.muted,
                          ),
                        ),
                      ],
                    ),
                    style: _feedHistoryLabel.copyWith(fontSize: 13),
                  ),
                  _HistoryEditableValue(
                    key: ValueKey('edit-tray-${_dayKey(day)}'),
                    shrinkWrap: true,
                    label:
                        'Edit check tray observations for ${_shortDate(day)}',
                    onEdit: widget.onEditDate == null
                        ? null
                        : () => widget.onEditDate!(day),
                    value: Text(
                      '${checks.length} ${checks.length == 1 ? 'check' : 'checks'}',
                      style: _feedHistoryText.copyWith(
                        fontSize: 12,
                        color: AquaColors.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (checks.isNotEmpty)
              _TrayHistoryDayTable(day: day, checks: checks, trayCount: count),
            const SizedBox(height: 38),
          ],
      ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Feed left: Empty <10% · Few 10–35% · A lot >35%',
          style: TextStyle(fontSize: 11, color: AquaColors.muted, height: 1.6),
        ),
        const SizedBox(height: 14),
        Wrap(
          key: const ValueKey('tray-history-week-heading'),
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            PopupMenuButton<String>(
              key: const ValueKey('tray-history-week-filter'),
              tooltip: 'Choose check tray week',
              initialValue: selected == null ? 'all' : _dayKey(selected.start),
              position: PopupMenuPosition.under,
              onSelected: _selectWeek,
              itemBuilder: (context) => [
                CheckedPopupMenuItem<String>(
                  key: const ValueKey('tray-history-week-option-all'),
                  value: 'all',
                  checked: selected == null,
                  child: const Text('All', style: _feedHistoryText),
                ),
                for (final week in weeks)
                  CheckedPopupMenuItem<String>(
                    key: ValueKey(
                      'tray-history-week-option-${_dayKey(week.start)}',
                    ),
                    value: _dayKey(week.start),
                    checked: week.start == selected?.start,
                    child: Text(
                      'Week ${week.weekNumber} · ${_shortYearDate(week.start)} – ${_shortYearDate(week.end)}',
                      style: _feedHistoryText,
                    ),
                  ),
              ],
              child: Container(
                constraints: const BoxConstraints(minHeight: 40),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: AquaColors.inputLine),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      selected == null ? 'All' : 'Week ${selected.weekNumber}',
                      style: _feedHistoryLabel,
                    ),
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.expand_more_rounded,
                      size: 18,
                      color: AquaColors.brand,
                    ),
                  ],
                ),
              ),
            ),
            Text(
              selected == null
                  ? 'All weeks'
                  : '${_shortDate(selected.start)} – ${_shortDate(selected.end)}',
              style: _feedHistoryText.copyWith(
                fontSize: 11,
                color: AquaColors.muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (selected != null && byDay.isEmpty)
          const _EmptyTableMessage('No check tray observations for this week.'),
        if (selected == null && displayedWeeks.isEmpty)
          const _EmptyTableMessage('No check tray observations yet.'),
        for (final week in displayedWeeks) ...[
          if (selected == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(
                    'Week ${week.weekNumber}',
                    style: _feedHistoryLabel.copyWith(fontSize: 14),
                  ),
                  Text(
                    '${_shortDate(week.start)} – ${_shortDate(week.end)}',
                    style: _feedHistoryText.copyWith(
                      fontSize: 11,
                      color: AquaColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ...weekContent(week),
        ],
      ],
    );
  }
}

String _trayHistoryCheckTime(PondTrayHistoryEntry check) {
  final minutes = check.checkAfterMinutes;
  if (minutes != null) {
    final hours = minutes ~/ 60;
    final remaining = minutes % 60;
    return 'After ${hours == 0 ? '$remaining min' : '$hours hr${remaining == 0 ? '' : ' $remaining min'}'}';
  }
  if (check.checkingAt != null) {
    return 'Checked at ${DateFormat('HH:mm').format(check.checkingAt!.toLocal())}';
  }
  return 'Time not recorded';
}

String _trayHistoryReading(PondTrayHistoryEntry check, int tray) =>
    tray >= check.readings.length
    ? '—'
    : switch (check.readings[tray].trim().toUpperCase()) {
        'EMPTY' => 'Empty',
        'FEW' => 'Few',
        'LOT' => 'A lot',
        '' => '—',
        _ => check.readings[tray],
      };

class _TrayHistoryDayTable extends StatelessWidget {
  const _TrayHistoryDayTable({
    required this.day,
    required this.checks,
    required this.trayCount,
  });
  final DateTime day;
  final List<PondTrayHistoryEntry> checks;
  final int trayCount;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final minimumWidth =
          (96 + trayCount * 54) * MediaQuery.textScalerOf(context).scale(1);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (minimumWidth > constraints.maxWidth)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text(
                'Swipe to see all trays',
                style: TextStyle(fontSize: 11, color: AquaColors.muted),
              ),
            ),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AquaColors.line),
              borderRadius: BorderRadius.circular(10),
            ),
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              key: PageStorageKey('tray-history-scroll-${_dayKey(day)}'),
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: math.max(constraints.maxWidth - 2, minimumWidth),
                child: Table(
                  key: ValueKey('tray-history-table-${_dayKey(day)}'),
                  columnWidths: {
                    0: const FlexColumnWidth(1.7),
                    for (var tray = 1; tray <= trayCount; tray++)
                      tray: const FlexColumnWidth(),
                  },
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  border: const TableBorder(
                    horizontalInside: BorderSide(
                      color: AquaColors.line,
                      width: .6,
                    ),
                  ),
                  children: [
                    TableRow(
                      decoration: const BoxDecoration(
                        color: AquaColors.brandSoft,
                      ),
                      children: [
                        for (var column = 0; column <= trayCount; column++)
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              column == 0 ? 10 : 4,
                              10,
                              4,
                              10,
                            ),
                            child: Text(
                              column == 0 ? 'Feed / Check' : 'Tray $column',
                              textAlign: column == 0
                                  ? TextAlign.left
                                  : TextAlign.center,
                              style: _feedHistoryLabel.copyWith(fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                    for (final check in checks)
                      TableRow(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 12, 4, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  check.feedNumber == null
                                      ? 'Feed —'
                                      : 'Feed ${check.feedNumber}',
                                  style: _feedHistoryLabel,
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  _trayHistoryCheckTime(check),
                                  style: _feedHistoryText.copyWith(
                                    fontSize: 11,
                                    color: AquaColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          for (var tray = 0; tray < trayCount; tray++)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 12,
                              ),
                              child: Text(
                                _trayHistoryReading(check, tray),
                                textAlign: TextAlign.center,
                                style: _feedHistoryText.copyWith(fontSize: 12),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

int? _historyReportDoc(PondHistory history, DateTime date) =>
    pondHistoryCultureDay(history, date);

class PondSamplingTable extends StatelessWidget {
  const PondSamplingTable({super.key, required this.history});
  final PondHistory history;

  @override
  Widget build(BuildContext context) {
    if (history.counts.isEmpty) {
      return const _EmptyTableMessage('No shrimp count records yet.');
    }
    final samples = [...history.counts]
      ..sort((a, b) => b.date.compareTo(a.date));
    final weeks = buildPondHistoryWeeks(
      history,
      samples.map((sample) => sample.date),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final week in weeks)
          if (samples
                  .where(
                    (sample) =>
                        !_day(sample.date).isBefore(week.start) &&
                        !_day(sample.date).isAfter(week.end),
                  )
                  .toList()
              case final entries when entries.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(
                    'Week ${week.weekNumber}',
                    style: _feedHistoryLabel.copyWith(fontSize: 14),
                  ),
                  Text(
                    '${_shortDate(week.start)} – ${_shortDate(week.end)}',
                    style: _feedHistoryText.copyWith(
                      fontSize: 11,
                      color: AquaColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: AquaColors.line),
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: Table(
                key: ValueKey('sampling-history-table-${_dayKey(week.start)}'),
                columnWidths: const {
                  0: FlexColumnWidth(.32),
                  1: FlexColumnWidth(.32),
                  2: FlexColumnWidth(.36),
                },
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                border: const TableBorder(
                  horizontalInside: BorderSide(
                    color: AquaColors.line,
                    width: .6,
                  ),
                ),
                children: [
                  const TableRow(
                    decoration: BoxDecoration(color: AquaColors.brandSoft),
                    children: [
                      _HistoryReportTableCell('Date / DOC', heading: true),
                      _HistoryReportTableCell(
                        'Count\n(shrimp/kg)',
                        heading: true,
                        right: true,
                      ),
                      _HistoryReportTableCell(
                        'Avg. weight\n(g)',
                        heading: true,
                        right: true,
                      ),
                    ],
                  ),
                  for (final sample in entries)
                    TableRow(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _shortDate(sample.date),
                                style: _feedHistoryText,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'DOC ${_historyReportDoc(history, sample.date) ?? '—'}',
                                style: _feedHistoryText.copyWith(
                                  fontSize: 11,
                                  color: AquaColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        _HistoryReportTableCell(
                          _number(sample.count),
                          right: true,
                        ),
                        _HistoryReportTableCell(
                          _number(sample.averageBodyWeightG),
                          right: true,
                          strong: true,
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 36),
          ],
        if (samples.any((sample) => sample.notes?.trim().isNotEmpty == true))
          _HistoryReportNotes(
            title: 'Sample notes',
            notes: [
              for (final sample in samples)
                if (sample.notes?.trim().isNotEmpty == true)
                  (_shortYearDate(sample.date), sample.notes!.trim()),
            ],
          ),
      ],
    );
  }
}

class _HistoryReportTableCell extends StatelessWidget {
  const _HistoryReportTableCell(
    this.text, {
    this.heading = false,
    this.right = false,
    this.strong = false,
  });
  final String text;
  final bool heading, right, strong;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
    child: Text(
      text,
      textAlign: right ? TextAlign.right : TextAlign.left,
      style: _feedHistoryText.copyWith(
        fontSize: heading ? 12 : 14,
        fontWeight: heading || strong ? FontWeight.w600 : FontWeight.w400,
        fontFeatures: right ? const [FontFeature.tabularFigures()] : null,
      ),
    ),
  );
}

class PondWaterMatrix extends StatelessWidget {
  const PondWaterMatrix({super.key, required this.history});
  final PondHistory history;

  static const _measurementOrder = [
    'ph',
    'ph_morning',
    'ph_evening',
    'dissolved_oxygen',
    'salinity',
    'temperature',
    'total_alkalinity',
    'carbonates',
    'bicarbonates',
    'calcium',
    'magnesium',
    'total_hardness',
    'potassium',
    'sodium',
    'chloride',
    'total_ammonia',
    'ionised_ammonia',
    'un_ionised_ammonia',
    'nitrites',
    'nitrates',
    'total_green_colonies',
    'total_yellow_colonies',
    'pond_area_acres',
    'water_depth_feet',
  ];

  @override
  Widget build(BuildContext context) {
    if (history.waterReports.isEmpty) {
      return const _EmptyTableMessage('No pond water reports yet.');
    }
    final reports = [...history.waterReports]
      ..sort((a, b) => b.date.compareTo(a.date));
    final keys =
        reports.expand((report) => report.measurements.keys).toSet().toList()
          ..sort((a, b) {
            final aIndex = _measurementOrder.indexOf(a);
            final bIndex = _measurementOrder.indexOf(b);
            if (aIndex < 0 && bIndex < 0) return a.compareTo(b);
            if (aIndex < 0) return 1;
            if (bIndex < 0) return -1;
            return aIndex.compareTo(bIndex);
          });
    String value(PondWaterHistoryEntry report, String key) =>
        report.measurements[key] == null
        ? '-'
        : _number(report.measurements[key]!);
    return _HistoryReportMatrix(
      keyPrefix: 'water-history',
      showMissingLegend: false,
      parameters: [
        for (final key in keys)
          (key: key, label: _waterLabel(key), unit: _waterUnit(key).trim()),
      ],
      reports: [
        for (final report in reports)
          _HistoryMatrixReport(
            date: report.date,
            doc:
                report.daysOfCulture ?? _historyReportDoc(history, report.date),
            values: {for (final key in keys) key: value(report, key)},
            notes: report.notes,
          ),
      ],
    );
  }

  String _waterLabel(String key) => switch (key) {
    'ph' => 'pH',
    'ph_morning' => 'Morning pH',
    'ph_evening' => 'Evening pH',
    'dissolved_oxygen' => 'Dissolved oxygen',
    'carbonates' => 'Carbonates (CO₃)',
    'total_alkalinity' => 'Total alkalinity',
    'total_hardness' => 'Total hardness',
    'total_ammonia' => 'Total ammonia',
    'ionised_ammonia' => 'Ionised ammonia',
    'un_ionised_ammonia' => 'Un-ionised ammonia',
    'nitrites' => 'Nitrites (NO₂)',
    'nitrates' => 'Nitrates',
    'total_green_colonies' => 'Green colonies',
    'total_yellow_colonies' => 'Yellow colonies',
    'pond_area_acres' => 'Pond area',
    'water_depth_feet' => 'Water depth',
    'temperature' => 'Water temperature',
    _ => '${key[0].toUpperCase()}${key.substring(1).replaceAll('_', ' ')}',
  };

  String _waterUnit(String key) => switch (key) {
    'ph' || 'ph_morning' || 'ph_evening' => '',
    'salinity' => ' ppt',
    'temperature' => ' °C',
    'water_depth_feet' => ' ft',
    'pond_area_acres' => ' acres',
    'total_green_colonies' || 'total_yellow_colonies' => ' CFU/ml',
    'total_alkalinity' || 'total_hardness' => ' mg/L as CaCO₃',
    'bicarbonates' => ' mg/L as HCO₃',
    'chloride' => ' mg/L as Cl',
    _ => ' mg/L',
  };
}

/// Microbiology follows the same parameter/date comparison as water reports.
class PondMicrobiologyMatrix extends StatelessWidget {
  const PondMicrobiologyMatrix({super.key, required this.history});
  final PondHistory history;

  @override
  Widget build(BuildContext context) {
    if (history.vibrioReports.isEmpty) {
      return const _EmptyTableMessage('No microbiology reports yet.');
    }
    final reports = [...history.vibrioReports]
      ..sort((a, b) => b.date.compareTo(a.date));
    final hasBacteriaCount = reports.any(
      (report) => report.totalBacteriaCount != null,
    );
    return _HistoryReportMatrix(
      keyPrefix: 'microbiology-history',
      parameters: [
        (key: 'yellow_colonies', label: 'Yellow colonies', unit: 'CFU/ml'),
        (key: 'green_colonies', label: 'Green colonies', unit: 'CFU/ml'),
        (key: 'total_vibrio', label: 'Total Vibrio', unit: 'CFU/ml'),
        if (hasBacteriaCount)
          (key: 'total_bacteria', label: 'Total bacteria', unit: 'CFU/ml'),
      ],
      reports: [
        for (final report in reports)
          _HistoryMatrixReport(
            date: report.date,
            doc: _historyReportDoc(history, report.date),
            values: {
              'yellow_colonies': _number(report.yellowColonies),
              'green_colonies': _number(report.greenColonies),
              'total_vibrio': _number(report.totalVibrioCount),
              'total_bacteria': report.totalBacteriaCount == null
                  ? '—'
                  : _number(report.totalBacteriaCount!),
            },
            notes: report.notes,
          ),
      ],
    );
  }
}

class _HistoryMatrixReport {
  const _HistoryMatrixReport({
    required this.date,
    required this.doc,
    required this.values,
    required this.notes,
  });
  final DateTime date;
  final int? doc;
  final Map<String, String> values;
  final String notes;
}

/// Shared layout keeps report row alignment, typography and scrolling consistent.
class _HistoryReportMatrix extends StatelessWidget {
  const _HistoryReportMatrix({
    required this.keyPrefix,
    required this.parameters,
    required this.reports,
    this.showMissingLegend = true,
  });
  final String keyPrefix;
  final List<({String key, String label, String unit})> parameters;
  final List<_HistoryMatrixReport> reports;
  final bool showMissingLegend;

  @override
  Widget build(BuildContext context) {
    final seenDates = <String, int>{};
    final dateLabels = [
      for (final report in reports)
        () {
          final key = _dayKey(report.date);
          final sequence = (seenDates[key] ?? 0) + 1;
          seenDates[key] = sequence;
          return '${_shortYearDate(report.date)}${sequence == 1 ? '' : ' ($sequence)'}';
        }(),
    ];
    final reportStyle = _feedHistoryText.copyWith(
      fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
    );
    final headerStyle = reportStyle.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w600,
    );
    final valueStyle = reportStyle.copyWith(
      fontSize: 13,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final labelSpans = <TextSpan>[
      TextSpan(text: 'Parameter', style: headerStyle),
      for (final parameter in parameters)
        TextSpan(
          text: parameter.label,
          style: reportStyle.copyWith(fontSize: 13),
          children: [
            if (parameter.unit.isNotEmpty)
              TextSpan(
                text: '\n${parameter.unit}',
                style: const TextStyle(fontSize: 11, color: AquaColors.muted),
              ),
          ],
        ),
    ];
    final reportSpans = <List<TextSpan>>[
      for (var index = 0; index < reports.length; index++)
        [
          TextSpan(
            text: dateLabels[index],
            style: headerStyle,
            children: [
              TextSpan(
                text: '\nDOC ${reports[index].doc ?? '—'}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w400,
                  color: AquaColors.muted,
                ),
              ),
            ],
          ),
          for (final parameter in parameters)
            TextSpan(
              text: reports[index].values[parameter.key] ?? '—',
              style: valueStyle,
            ),
        ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context);
            final available = constraints.maxWidth - 2;
            final labelWidth = math.min(172 * scale.scale(1), available * .44);
            final viewportWidth = available - labelWidth;
            final reportWidth = math.max(
              88 * scale.scale(1),
              viewportWidth / math.min(2, reports.length),
            );
            double textHeight(TextSpan span, double width) {
              final painter = TextPainter(
                text: span,
                textDirection: Directionality.of(context),
                textScaler: scale,
              )..layout(maxWidth: width - 20);
              final height = painter.height;
              painter.dispose();
              return height;
            }

            final heights = [
              for (var row = 0; row < labelSpans.length; row++)
                math.max(
                  48.0,
                  [
                        textHeight(labelSpans[row], labelWidth),
                        for (final spans in reportSpans)
                          textHeight(spans[row], reportWidth),
                      ].reduce(math.max) +
                      21,
                ),
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (reportWidth * reports.length > viewportWidth + .5)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Swipe to compare more report dates',
                      style: TextStyle(fontSize: 11, color: AquaColors.muted),
                    ),
                  ),
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: AquaColors.line),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Column(
                        children: [
                          for (var row = 0; row < labelSpans.length; row++)
                            _ReportHistoryCell(
                              key: ValueKey(
                                row == 0
                                    ? '$keyPrefix-parameter-heading'
                                    : '$keyPrefix-parameter-${parameters[row - 1].key}',
                              ),
                              span: labelSpans[row],
                              width: labelWidth,
                              height: heights[row],
                              header: row == 0,
                              left: true,
                            ),
                        ],
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          key: PageStorageKey('$keyPrefix-dates'),
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (
                                var report = 0;
                                report < reports.length;
                                report++
                              )
                                Column(
                                  children: [
                                    for (
                                      var row = 0;
                                      row < labelSpans.length;
                                      row++
                                    )
                                      _ReportHistoryCell(
                                        key: ValueKey(
                                          row == 0
                                              ? '$keyPrefix-report-$report'
                                              : '$keyPrefix-reading-$report-${parameters[row - 1].key}',
                                        ),
                                        span: reportSpans[report][row],
                                        width: reportWidth,
                                        height: heights[row],
                                        header: row == 0,
                                      ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
        if (showMissingLegend)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              '— Not recorded',
              style: TextStyle(fontSize: 11, color: AquaColors.muted),
            ),
          ),
        if (reports.any((report) => report.notes.trim().isNotEmpty)) ...[
          const SizedBox(height: 12),
          _HistoryReportNotes(
            title: 'Report notes',
            notes: [
              for (var index = 0; index < reports.length; index++)
                if (reports[index].notes.trim().isNotEmpty)
                  (dateLabels[index], reports[index].notes.trim()),
            ],
          ),
        ],
      ],
    );
  }
}

class _EmptyTableMessage extends StatelessWidget {
  const _EmptyTableMessage(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Text(message, style: const TextStyle(color: AquaColors.muted)),
  );
}

class _ReportHistoryCell extends StatelessWidget {
  const _ReportHistoryCell({
    super.key,
    required this.span,
    required this.width,
    required this.height,
    this.header = false,
    this.left = false,
  });
  final TextSpan span;
  final double width, height;
  final bool header, left;
  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    alignment: left ? Alignment.centerLeft : Alignment.centerRight,
    decoration: BoxDecoration(
      color: header ? AquaColors.brandSoft : Colors.white,
      border: const Border(
        bottom: BorderSide(color: AquaColors.line, width: .6),
      ),
    ),
    child: Text.rich(span, textAlign: left ? TextAlign.left : TextAlign.right),
  );
}

class _HistoryReportNotes extends StatelessWidget {
  const _HistoryReportNotes({required this.title, required this.notes});
  final String title;
  final List<(String, String)> notes;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AquaColors.line),
      borderRadius: BorderRadius.circular(10),
    ),
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      title: Text(title, style: _feedHistoryLabel),
      tilePadding: const EdgeInsets.symmetric(horizontal: 12),
      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      shape: const Border(),
      collapsedShape: const Border(),
      children: [
        for (final (date, note) in notes)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('$date: $note', style: _feedHistoryText),
            ),
          ),
      ],
    ),
  );
}
