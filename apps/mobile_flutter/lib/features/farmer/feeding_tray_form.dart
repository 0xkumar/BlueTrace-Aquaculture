import 'dart:async';
import '../../core/widgets/session_draft.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../app/theme.dart';
import '../../core/widgets/aqua_dropdown.dart';
import '../../core/widgets/daily_record_date_picker.dart';
import '../../core/data/daily_record_repository.dart';
import '../../core/data/feeding_tray_repository.dart';
import '../../core/data/quick_input_repository.dart';
import '../../core/domain/quick_input.dart';
import '../../core/domain/tray_observation.dart';
import 'compact_record_controls.dart';
import 'quick_input_screen.dart';
import 'record_form_design.dart';
import 'record_form_focus.dart';

class FeedingTrayForm extends ConsumerStatefulWidget {
  const FeedingTrayForm({
    super.key,
    required this.pond,
    this.initialDate,
    this.onSaved,
  });
  final QuickPond pond;
  final DateTime? initialDate;
  final VoidCallback? onSaved;
  @override
  ConsumerState<FeedingTrayForm> createState() => _FeedingTrayFormState();
}

class _TrayDraft {
  _TrayDraft(int count, {this.original, int? feedNumber, String? draftId})
    : id = draftId ?? original?.id ?? const Uuid().v4(),
      number = original?.feedNumber ?? feedNumber,
      minutes = original?.minutes,
      readings =
          original?.readings.cast<TrayReading?>().toList() ??
          List.filled(count, null);
  final String id;
  final anchor = GlobalKey();
  TrayObservation? original;
  int? number, minutes;
  List<TrayReading?> readings;
  bool get changed => original == null
      ? minutes != null || readings.any((r) => r != null)
      : number != original!.feedNumber ||
            minutes != original!.minutes ||
            !listEquals(readings, original!.readings);
}

class _FeedingTrayFormState extends ConsumerState<FeedingTrayForm>
    with WidgetsBindingObserver, SessionDraftMixin<FeedingTrayForm> {
  @override
  String get sessionDraftKey =>
      'trays/${widget.pond.id}/${widget.pond.data['current_crop_id'] ?? widget.pond.stockingDate}/${widget.initialDate}';
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<DateTime>('date', () => date, (value) => date = value),
    SessionDraftValue<bool>(
      'editing',
      () => editing,
      (value) => editing = value,
    ),
    SessionDraftValue<int?>(
      'expandedFeed',
      () => expandedFeed,
      (value) => expandedFeed = value,
    ),
    SessionDraftValue<List<Map<String, Object?>>>(
      'observations',
      () => [
        for (final row in rows)
          <String, Object?>{
            'id': row.id,
            'original': row.original,
            'number': row.number,
            'minutes': row.minutes,
            'readings': List<TrayReading?>.of(row.readings),
          },
      ],
      (value) {
        rows.clear();
        for (final data in value) {
          final row = _TrayDraft(
            widget.pond.trayCount,
            original: data['original'] as TrayObservation?,
            feedNumber: data['number'] as int?,
            draftId: data['id'] as String,
          );
          row.number = data['number'] as int?;
          row.minutes = data['minutes'] as int?;
          row.readings = List<TrayReading?>.of(
            data['readings'] as List<TrayReading?>,
          );
          rows.add(row);
        }
        syncFeeds();
      },
    ),
  ];
  @override
  bool get sessionDraftReady => !loading && !failed;
  @override
  bool get sessionDraftPending => changed;
  @override
  void restoreSessionDraftContext(Map<String, Object?> values) {
    date = values['date'] as DateTime? ?? date;
  }

  final rows = <_TrayDraft>[];
  final scroll = ScrollController();
  List<TrayFeedChoice> feeds = [];
  DateTime get today {
    final t = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateTime(t.year, t.month, t.day);
  }

  late DateTime date, lastDay;
  bool loading = true, busy = false, failed = false, editing = false;
  int? expandedFeed;
  String? error;
  int request = 0;
  bool get pending => rows.any((r) => r.original == null);
  bool get changed => rows.any((r) => r.changed);
  bool get hasSaved => rows.any((row) => row.original != null);

  // Keep one section for every recorded feed, preserving observations whose
  // original feed was subsequently corrected or deleted.
  void syncFeeds() {
    final available = feeds.map((feed) => feed.number).toSet();
    rows.removeWhere(
      (row) => row.original == null && !available.contains(row.number),
    );
    for (final feed in feeds) {
      if (!rows.any((row) => row.number == feed.number)) {
        rows.add(_TrayDraft(widget.pond.trayCount, feedNumber: feed.number));
      }
    }
    rows.sort((a, b) => a.number!.compareTo(b.number!));
    if (!rows.any((row) => row.number == expandedFeed)) {
      expandedFeed = rows
          .where((row) => row.original == null)
          .firstOrNull
          ?.number;
    }
  }

  void beginEdit([_TrayDraft? selected]) {
    final firstSaved = rows.where((row) => row.original != null).firstOrNull;
    setState(() {
      editing = true;
      error = null;
    });
    if (selected != null || firstSaved != null) reveal(selected ?? firstSaved!);
  }

  void reveal(_TrayDraft row) {
    setState(() => expandedFeed = row.number);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || row.anchor.currentContext == null) return;
      Scrollable.ensureVisible(
        row.anchor.currentContext!,
        alignment: 0,
        duration: const Duration(milliseconds: 180),
      );
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    lastDay = today;
    date = DateUtils.dateOnly(widget.initialDate ?? today);
    initializeSessionDraft(ref.read(sessionDraftStoreProvider));
    load();
  }

  @override
  void didUpdateWidget(covariant FeedingTrayForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pond.id != widget.pond.id ||
        oldWidget.initialDate != widget.initialDate ||
        oldWidget.pond.firstRecordDate != widget.pond.firstRecordDate ||
        oldWidget.pond.data['current_crop_id'] !=
            widget.pond.data['current_crop_id']) {
      saveSessionDraft();
      lastDay = today;
      date = DateUtils.dateOnly(widget.initialDate ?? today);
      busy = false;
      loading = true;
      initializeSessionDraft(ref.read(sessionDraftStoreProvider));
      load();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !DateUtils.isSameDay(lastDay, today)) {
      final follow = DateUtils.isSameDay(date, lastDay);
      lastDay = today;
      if (widget.initialDate == null && follow && !changed && !busy) {
        date = today;
        load();
      }
    }
  }

  @override
  void dispose() {
    ++request;
    WidgetsBinding.instance.removeObserver(this);
    scroll.dispose();
    super.dispose();
  }

  String message(Object e) => e is FormatException
      ? e.message
      : e is PostgrestException &&
            ['PGRST202', 'PGRST204', '42703'].contains(e.code)
      ? 'Feeding Tray needs the latest database update. Your selections are still here; apply the update and retry.'
      : e is PostgrestException
      ? e.message
      : 'Could not load or save observations. Check your connection and retry.';
  Future<void> load() async {
    final version = ++request;
    final pond = widget.pond, day = date;
    setState(() {
      loading = true;
      error = null;
      failed = false;
    });
    try {
      final repo = ref.read(feedingTrayRepositoryProvider);
      final results = await Future.wait([
        repo.observations(pond, day),
        ref.read(trayFeedChoicesProvider((pondId: pond.id, date: day)).future),
      ]);
      if (!mounted || version != request) return;
      setState(() {
        rows.clear();
        rows.addAll(
          (results[0] as List<TrayObservation>).map(
            (v) => _TrayDraft(pond.trayCount, original: v),
          ),
        );
        feeds = results[1] as List<TrayFeedChoice>;
        expandedFeed = null;
        syncFeeds();
        editing = false;
        loading = false;
        loadedSessionDraft();
      });
    } catch (e) {
      if (mounted && version == request) {
        setState(() {
          loading = false;
          failed = true;
          error = message(e);
        });
      }
    }
  }

  Future<bool> confirmDiscard(String title) async {
    if (!changed) return true;
    return await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(title),
            content: const Text('Your unsaved observations will be discarded.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Keep editing'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Continue'),
              ),
            ],
          ),
        ) ==
        true;
  }

  Future<void> chooseDate() async {
    if (widget.pond.firstRecordDate!.isAfter(today)) return;
    FocusScope.of(context).unfocus();
    final version = request;
    final picked = await showDailyRecordDatePicker(
      context: context,
      pond: widget.pond,
      kind: DailyRecordKind.tray,
      initialDate: date.isBefore(widget.pond.firstRecordDate!)
          ? widget.pond.firstRecordDate!
          : date,
      firstDate: widget.pond.firstRecordDate!,
      lastDate: today,
      currentDate: today,
    );
    if (picked == null ||
        !mounted ||
        busy ||
        version != request ||
        DateUtils.isSameDay(picked, date)) {
      return;
    }
    if (!await confirmDiscard('Change feeding date?') ||
        !mounted ||
        version != request) {
      return;
    }
    date = picked;
    await load();
  }

  TrayFeedChoice? choiceFor(_TrayDraft row) =>
      feeds.where((f) => f.number == row.number).firstOrNull ??
      (row.number == null ? null : TrayFeedChoice(row.number!));
  String quantityLabel(double value) =>
      '${NumberFormat('0.###').format(value)} kg recorded';
  void cancel() => setState(() {
    final saved = rows
        .map((r) => r.original)
        .whereType<TrayObservation>()
        .toList();
    rows.clear();
    rows.addAll(
      saved.map((v) => _TrayDraft(widget.pond.trayCount, original: v)),
    );
    expandedFeed = null;
    syncFeeds();
    editing = false;
    error = null;
  });
  Future<void> reloadSaved() async {
    final version = request;
    if (!await confirmDiscard('Reload saved observations?') ||
        !mounted ||
        version != request) {
      return;
    }
    await load();
  }

  Future<void> delete(_TrayDraft row) async {
    if (busy || editing || row.original == null) return;
    final version = request, pond = widget.pond, value = row.original!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete Feed ${value.feedNumber} observation?'),
        content: const Text(
          'This removes its check tray time and all tray readings. The recorded feed data will be kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete-tray'),
            style: FilledButton.styleFrom(backgroundColor: AquaColors.danger),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || version != request) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref.read(feedingTrayRepositoryProvider).delete(pond, value);
      if (!mounted) return;
      refreshQuickRecords(ref, pond.id, refreshPondList: false);
      if (version != request) return;
      // Update in place: do not lose other observations if a subsequent refresh fails.
      setState(() {
        rows.remove(row);
        expandedFeed = null;
        syncFeeds();
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Tray observation deleted')));
    } catch (e) {
      if (mounted && version == request) setState(() => error = message(e));
    } finally {
      if (mounted && version == request) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (busy) return;
    var pendingRows = rows.where((row) => row.changed).toList();
    if (pendingRows.isEmpty) {
      final firstPending = rows
          .where((row) => row.original == null)
          .firstOrNull;
      if (firstPending == null) return;
      pendingRows = [firstPending];
    }
    final numbers = <int>{};
    for (final row in rows) {
      if (row.number == null) {
        setState(() => error = 'Select a feed for this observation.');
        return;
      }
      if (!numbers.add(row.number!)) {
        setState(() => error = 'Choose a different feed for each observation.');
        return;
      }
    }
    for (final row in pendingRows) {
      if (row.minutes == null) {
        reveal(row);
        setState(
          () => error = 'Choose a Check Tray Time for Feed ${row.number}.',
        );
        return;
      }
      if (row.readings.isEmpty || row.readings.any((r) => r == null)) {
        reveal(row);
        setState(
          () => error =
              'Select a result for every feeding tray in Feed ${row.number}.',
        );
        return;
      }
    }
    final version = request, pond = widget.pond;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final saved = await submitSessionDraft(
        () => ref
            .read(feedingTrayRepositoryProvider)
            .saveAll(
              pond,
              pendingRows
                  .map(
                    (row) => TrayObservation(
                      id: row.id,
                      date: date,
                      feedNumber: row.number!,
                      minutes: row.minutes!,
                      readings: row.readings.cast<TrayReading>(),
                      revision: row.original?.revision,
                    ),
                  )
                  .toList(),
            ),
      );
      if (!mounted || version != request) return;
      clearSessionDraft();
      if (widget.onSaved != null) {
        ref.read(dailyRecordRepositoryProvider).invalidatePond(pond.id);
        widget.onSaved!();
        return;
      }
      refreshQuickRecords(ref, pond.id, refreshPondList: false);
      if (version != request) return;
      setState(() {
        for (final value in saved) {
          final row = rows.firstWhere((r) => r.id == value.id);
          row.original = value;
          row.number = value.feedNumber;
          row.minutes = value.minutes;
          row.readings = value.readings.cast<TrayReading?>().toList();
        }
        editing = false;
        expandedFeed = rows
            .where((row) => row.original == null)
            .firstOrNull
            ?.number;
      });
      final next = rows.where((row) => row.number == expandedFeed).firstOrNull;
      if (next != null) reveal(next);
    } catch (e) {
      if (mounted && version == request) setState(() => error = message(e));
    } finally {
      if (mounted && version == request) {
        setState(() {
          busy = false;
          syncFeeds();
        });
      }
    }
  }

  Widget observation(_TrayDraft row) {
    final editable = !busy && (editing || row.original == null),
        saved = row.original != null && !editing;
    final feed = choiceFor(row);
    return Container(
      key: row.anchor,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: saved ? const Color(0xFFC9D9DC) : const Color(0xFF6B9CA7),
        ),
      ),
      child: Column(
        key: ValueKey('tray-observation-feed-${row.number}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.only(bottom: 12),
            margin: const EdgeInsets.only(bottom: 16),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFE2EBEC))),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextButton(
                    key: ValueKey('tray-feed-selector-${row.id}'),
                    onPressed: null,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 44),
                      alignment: Alignment.centerLeft,
                      disabledForegroundColor: AquaColors.brand,
                      foregroundColor: AquaColors.brand,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Feed ${row.number} Check Tray',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                [
                                  if (feed?.quantity != null)
                                    quantityLabel(feed!.quantity!),
                                  if (saved)
                                    '${trayCheckTimeLabel(row.minutes!)} · Saved',
                                  if (!saved) 'Choose a time and tray results',
                                ].join(' · '),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AquaColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: saved
                        ? const Color(0xFFEAF5EF)
                        : const Color(0xFFEDF4F5),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (saved) ...[
                        const Icon(
                          Icons.check_circle_outline,
                          size: 13,
                          color: AquaColors.success,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        saved
                            ? 'Saved'
                            : row.original != null
                            ? 'Editing'
                            : 'New entry',
                        style: TextStyle(
                          fontSize: 10,
                          color: saved ? AquaColors.success : AquaColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (saved)
                  PopupMenuButton<String>(
                    key: ValueKey('tray-menu-${row.id}'),
                    enabled: !busy,
                    tooltip: 'Options for Feed ${row.number} observation',
                    onSelected: (action) {
                      if (action == 'delete') {
                        unawaited(delete(row));
                      } else {
                        beginEdit(row);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        key: ValueKey('edit-tray-${row.id}'),
                        value: 'edit',
                        child: const Text('Edit observation'),
                      ),
                      PopupMenuItem(
                        key: ValueKey('delete-tray-${row.id}'),
                        value: 'delete',
                        child: const Text(
                          'Delete observation',
                          style: TextStyle(color: AquaColors.danger),
                        ),
                      ),
                    ],
                    icon: const Icon(
                      Icons.more_vert,
                      size: 20,
                      color: AquaColors.muted,
                    ),
                  ),
              ],
            ),
          ),
          ...[
            CompactRecordLabel(
              'Check Tray Time',
              AquaDropdownFormField<int>(
                key: ValueKey('tray-time-${row.id}-${row.minutes}'),
                initialValue: row.minutes,
                isExpanded: true,
                style: CompactRecordControls.value,
                decoration: CompactRecordControls.input(
                  'Choose check tray time',
                ),
                icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                items: [
                  for (final minutes in {
                    if (row.minutes != null) row.minutes!,
                    ...trayCheckMinutes,
                  })
                    DropdownMenuItem(
                      value: minutes,
                      child: Text(
                        trayCheckTimeLabel(minutes),
                        style: CompactRecordControls.value,
                      ),
                    ),
                ],
                onChanged: editable
                    ? (v) => setState(() {
                        row.minutes = v;
                        error = null;
                      })
                    : null,
              ),
            ),
            Text(
              row.number == null
                  ? 'Check Tray Observation'
                  : 'Feed ${row.number} Check Tray Observation',
              style: CompactRecordControls.label,
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final reading in TrayReading.values)
                  Expanded(
                    child: Text(
                      '${reading.label}: ${reading.range}',
                      style: const TextStyle(
                        fontSize: 10,
                        color: AquaColors.muted,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (row.readings.isEmpty)
              const QuickError(
                'No check trays are configured for this pond. Set the tray count when creating the pond.',
              ),
            for (var i = 0; i < row.readings.length; i++) ...[
              Text('Feeding Tray ${i + 1}', style: CompactRecordControls.label),
              Row(
                children: [
                  for (final reading in TrayReading.values)
                    Expanded(
                      child: Semantics(
                        label:
                            'Feed ${row.number ?? 'not selected'}, Feeding Tray ${i + 1}: ${reading.label}',
                        checked: row.readings[i] == reading,
                        enabled: editable,
                        inMutuallyExclusiveGroup: true,
                        child: InkWell(
                          key: ValueKey(
                            row.number == null || row.number == 1
                                ? 'tray-${i + 1}-${reading.code}'
                                : 'feed-${row.number}-tray-${i + 1}-${reading.code}',
                          ),
                          onTap: editable
                              ? () => setState(() {
                                  row.readings[i] = reading;
                                  error = null;
                                })
                              : null,
                          borderRadius: BorderRadius.circular(8),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Row(
                              children: [
                                Icon(
                                  row.readings[i] == reading
                                      ? Icons.check_circle
                                      : Icons.radio_button_unchecked,
                                  size: 18,
                                  color: row.readings[i] == reading
                                      ? AquaColors.brand
                                      : AquaColors.muted,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    reading.label,
                                    style: CompactRecordControls.value,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pondId = widget.pond.id, day = date;
    ref.listen(trayFeedChoicesProvider((pondId: pondId, date: day)), (_, next) {
      if (!mounted ||
          widget.pond.id != pondId ||
          !DateUtils.isSameDay(date, day)) {
        return;
      }
      if (next.hasError && !loading) {
        setState(() => error = message(next.error!));
      } else if (next.hasValue) {
        setState(() {
          feeds = next.value!;
          if (!loading && !busy) syncFeeds();
        });
      }
    });
    final started = !widget.pond.firstRecordDate!.isAfter(today);
    return RecordFormFocus(
      child: PopScope(
        canPop: !busy,
        child: Theme(
          data: RecordFormDesign.theme(Theme.of(context)),
          child: ColoredBox(
            color: const Color(0xFFF7FAFA),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: loading
                      ? const Center(child: CircularProgressIndicator())
                      : ListView(
                          controller: scroll,
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                          children: [
                            CompactRecordLabel(
                              'Feeding Date',
                              OutlinedButton(
                                key: const ValueKey('tray-date'),
                                style: CompactRecordControls.date,
                                onPressed: busy || !started ? null : chooseDate,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        DateFormat('d MMMM yyyy').format(date),
                                      ),
                                    ),
                                    const Icon(
                                      Icons.calendar_today_outlined,
                                      size: 18,
                                    ),
                                  ],
                                ),
                              ),
                              required: true,
                            ),
                            if (!started)
                              QuickError(
                                'New records begin on ${DateFormat('d MMM yyyy').format(widget.pond.firstRecordDate!)}.',
                              ),
                            if (!failed) ...[
                              if (feeds.isEmpty &&
                                  rows.every((r) => r.original == null))
                                const Padding(
                                  padding: EdgeInsets.only(bottom: 12),
                                  child: Text(
                                    'Add feed data for this date. A check tray section will appear for each feed.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AquaColors.muted,
                                    ),
                                  ),
                                ),
                              for (final row in rows) observation(row),
                            ],
                            if (error != null) ...[
                              TextButton(
                                onPressed: busy ? null : reloadSaved,
                                child: const Text('Reload saved observations'),
                              ),
                            ],
                            if (failed)
                              TextButton(
                                onPressed: busy ? null : load,
                                child: const Text('Retry loading observations'),
                              ),
                            if (hasSaved && !failed)
                              Text(
                                !pending
                                    ? 'All feeds for this date have observations.'
                                    : 'Saved observations are kept. Complete the remaining feeds when ready.',
                                style: const TextStyle(
                                  color: AquaColors.success,
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: QuickError(error!),
                  ),
                if (editing || pending || !hasSaved)
                  Container(
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(top: BorderSide(color: AquaColors.line)),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: SafeArea(
                      top: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (editing || changed)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: busy ? null : cancel,
                                child: const Text('Cancel'),
                              ),
                            ),
                          FilledButton(
                            key: const ValueKey('save-tray'),
                            style: CompactRecordControls.save,
                            onPressed:
                                busy ||
                                    loading ||
                                    failed ||
                                    rows.isEmpty ||
                                    !started ||
                                    (editing && !changed)
                                ? null
                                : save,
                            child: busy
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text(editing ? 'Save changes' : 'Save'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
