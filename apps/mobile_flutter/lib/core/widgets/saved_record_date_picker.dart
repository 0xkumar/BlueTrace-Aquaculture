import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../data/seed_repository.dart';
import 'aqua_dropdown.dart';

/// Shared calendar for saved daily records and Store purchases.
class SavedRecordDatePickerDialog extends StatefulWidget {
  const SavedRecordDatePickerDialog({
    super.key,
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    required this.dates,
    required this.recordLabel,
    required this.onRetry,
    this.currentDate,
    this.markerAboveDate = false,
    this.keyPrefix = 'record',
  });

  final DateTime initialDate, firstDate, lastDate;
  final DateTime? currentDate;
  final AsyncValue<List<DateTime>> dates;
  final String recordLabel, keyPrefix;
  final VoidCallback onRetry;
  final bool markerAboveDate;

  @override
  State<SavedRecordDatePickerDialog> createState() =>
      _SavedRecordDatePickerDialogState();
}

class _SavedRecordDatePickerDialogState
    extends State<SavedRecordDatePickerDialog> {
  final inputForm = GlobalKey<FormState>();
  late DateTime selected, month;
  bool enteringDate = false;

  DateTime get first => DateUtils.dateOnly(widget.firstDate);
  DateTime get last => DateUtils.dateOnly(widget.lastDate);
  DateTime get today {
    final india = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    return DateUtils.dateOnly(widget.currentDate ?? india);
  }

  @override
  void initState() {
    super.initState();
    assert(!first.isAfter(last));
    selected = DateUtils.dateOnly(widget.initialDate);
    if (selected.isBefore(first)) selected = first;
    if (selected.isAfter(last)) selected = last;
    month = DateTime(selected.year, selected.month);
  }

  bool available(DateTime value) =>
      !value.isBefore(first) && !value.isAfter(last);

  void confirm() {
    if (enteringDate) {
      if (!inputForm.currentState!.validate()) return;
      inputForm.currentState!.save();
    }
    Navigator.of(context).pop(selected);
  }

  void moveMonth(int change) => setState(() {
    month = DateTime(month.year, month.month + change);
  });

  Future<void> chooseMonth() async {
    final choice = await showDialog<DateTime>(
      context: context,
      builder: (context) =>
          _MonthYearDialog(initialMonth: month, first: first, last: last),
    );
    if (choice != null && mounted) setState(() => month = choice);
  }

  Widget calendar(Set<String> savedDays) {
    final localizations = MaterialLocalizations.of(context);
    final locale = Localizations.localeOf(context).toString();
    final firstWeekday = localizations.firstDayOfWeekIndex;
    final offset = (month.weekday % 7 - firstWeekday + 7) % 7;
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final cellCount = ((offset + days + 6) ~/ 7) * 7;
    final previous = DateTime(month.year, month.month - 1);
    final next = DateTime(month.year, month.month + 1);
    final canPrevious = !previous.isBefore(DateTime(first.year, first.month));
    final canNext = !next.isAfter(DateTime(last.year, last.month));
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous month',
              onPressed: canPrevious ? () => moveMonth(-1) : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: TextButton(
                onPressed: chooseMonth,
                style: TextButton.styleFrom(
                  foregroundColor: AquaColors.ink,
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                ),
                child: Semantics(
                  label: 'Choose month and year',
                  child: Text(
                    DateFormat.yMMMM(locale).format(month),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next month',
              onPressed: canNext ? () => moveMonth(1) : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: ExcludeSemantics(
                    child: Text(
                      localizations.narrowWeekdays[(firstWeekday + i) % 7],
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AquaColors.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        GridView.builder(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisExtent: 44,
          ),
          itemCount: cellCount,
          itemBuilder: (context, index) {
            final day = DateTime(month.year, month.month, index - offset + 1);
            if (day.month != month.month) return const SizedBox();
            final enabled = available(day);
            final saved = enabled && savedDays.contains(seedDate(day));
            final active = DateUtils.isSameDay(day, selected);
            final isToday = DateUtils.isSameDay(day, today);
            final ink = !enabled
                ? AquaColors.muted.withValues(alpha: .45)
                : active
                ? Colors.white
                : AquaColors.ink;
            return Semantics(
              key: ValueKey('${widget.keyPrefix}-date-${seedDate(day)}'),
              button: true,
              enabled: enabled,
              selected: active,
              onTap: !enabled ? null : () => setState(() => selected = day),
              label:
                  '${DateFormat.yMMMMEEEEd(locale).format(day)}'
                  '${isToday ? ', today' : ''}'
                  '${saved ? ', saved ${widget.recordLabel.toLowerCase()}' : ''}',
              excludeSemantics: true,
              child: InkResponse(
                onTap: !enabled ? null : () => setState(() => selected = day),
                radius: 22,
                child: Center(
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: active ? AquaColors.brand : null,
                      borderRadius: BorderRadius.circular(20),
                      border: isToday && !active
                          ? Border.all(color: AquaColors.brand)
                          : null,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (!widget.markerAboveDate)
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${day.day}',
                              maxLines: 1,
                              style: TextStyle(
                                color: ink,
                                fontSize: 13,
                                height: 1.15,
                                fontWeight: saved || active
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        if (!widget.markerAboveDate) const SizedBox(height: 2),
                        SizedBox(
                          width: 4,
                          height: 4,
                          child: saved
                              ? DecoratedBox(
                                  key: ValueKey(
                                    '${widget.keyPrefix}-date-marker-${seedDate(day)}',
                                  ),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: active
                                        ? Colors.white
                                        : AquaColors.brand,
                                  ),
                                )
                              : null,
                        ),
                        if (widget.markerAboveDate) ...[
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${day.day}',
                              maxLines: 1,
                              style: TextStyle(
                                color: ink,
                                fontSize: 13,
                                height: 1.15,
                                fontWeight: saved || active
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final dates = widget.dates;
    final savedDays = (dates.value ?? const <DateTime>[]).map(seedDate).toSet();
    final locale = Localizations.localeOf(context).toString();
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
      constraints: const BoxConstraints(maxWidth: 400),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Select date',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          tooltip: enteringDate
                              ? 'Show calendar'
                              : 'Enter date',
                          icon: Icon(
                            enteringDate
                                ? Icons.calendar_month_outlined
                                : Icons.edit_outlined,
                          ),
                          onPressed: () => setState(() {
                            if (enteringDate &&
                                inputForm.currentState!.validate()) {
                              inputForm.currentState!.save();
                              month = DateTime(selected.year, selected.month);
                            }
                            enteringDate = !enteringDate;
                          }),
                        ),
                      ],
                    ),
                    Text(
                      DateFormat.yMMMEd(locale).format(selected),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AquaColors.brand,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (enteringDate)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Form(
                          key: inputForm,
                          child: InputDatePickerFormField(
                            initialDate: selected,
                            firstDate: first,
                            lastDate: last,
                            autofocus: true,
                            onDateSaved: (day) => selected = day,
                            onDateSubmitted: (day) =>
                                setState(() => selected = day),
                          ),
                        ),
                      )
                    else
                      calendar(savedDays),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(
                          Icons.circle,
                          size: 6,
                          color: AquaColors.brand,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Saved ${widget.recordLabel.toLowerCase()}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AquaColors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (dates.isLoading)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                    if (dates.hasError)
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Saved dates could not load.',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          TextButton(
                            onPressed: widget.onRetry,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: confirm,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(64, 48),
                  ),
                  child: const Text('OK'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthYearDialog extends StatefulWidget {
  const _MonthYearDialog({
    required this.initialMonth,
    required this.first,
    required this.last,
  });
  final DateTime initialMonth, first, last;
  @override
  State<_MonthYearDialog> createState() => _MonthYearDialogState();
}

class _MonthYearDialogState extends State<_MonthYearDialog> {
  late int year = widget.initialMonth.year;
  late int month = widget.initialMonth.month;

  int get firstMonth => year == widget.first.year ? widget.first.month : 1;
  int get lastMonth => year == widget.last.year ? widget.last.month : 12;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Choose month and year'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AquaDropdownFormField<int>(
            key: const ValueKey('record-calendar-year'),
            initialValue: year,
            decoration: const InputDecoration(labelText: 'Year'),
            items: [
              for (
                var value = widget.first.year;
                value <= widget.last.year;
                value++
              )
                DropdownMenuItem(value: value, child: Text('$value')),
            ],
            onChanged: (value) => setState(() {
              year = value!;
              month = month.clamp(firstMonth, lastMonth);
            }),
          ),
          const SizedBox(height: 16),
          AquaDropdownFormField<int>(
            key: const ValueKey('record-calendar-month'),
            initialValue: month,
            decoration: const InputDecoration(labelText: 'Month'),
            items: [
              for (var value = firstMonth; value <= lastMonth; value++)
                DropdownMenuItem(
                  value: value,
                  child: Text(
                    DateFormat.MMMM(
                      Localizations.localeOf(context).toString(),
                    ).format(DateTime(year, value)),
                  ),
                ),
            ],
            onChanged: (value) => setState(() => month = value!),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(DateTime(year, month)),
        style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
        child: const Text('Show month'),
      ),
    ],
  );
}
