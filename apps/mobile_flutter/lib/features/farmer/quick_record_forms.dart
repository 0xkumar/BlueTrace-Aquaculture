import '../../core/widgets/session_draft.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../app/theme.dart';
import '../../core/data/sampling_repository.dart';
import '../../core/data/daily_record_repository.dart';
import '../../core/widgets/daily_record_date_picker.dart';
import '../../core/widgets/aqua_dropdown.dart';
import '../../core/data/quick_input_repository.dart';
import '../../core/domain/count_protocol.dart';
import '../../core/domain/harvest_revenue.dart';
import 'quick_input_screen.dart';
import 'record_form_design.dart';
import 'record_form_focus.dart';
import 'inline_pond_record_form.dart';
import 'feeding_tray_form.dart';
import 'compact_record_controls.dart';
import 'water_report_form.dart';

class QuickRecordForm extends ConsumerStatefulWidget {
  const QuickRecordForm({
    super.key,
    required this.pond,
    required this.kind,
    this.onAddOtherPond,
    this.now,
    this.initialDate,
    this.initialRecordId,
    this.onSaved,
  });
  final QuickPond pond;
  final QuickInputKind kind;
  final DateTime Function()? now;
  final DateTime? initialDate;
  final String? initialRecordId;
  final VoidCallback? onSaved;
  final Future<void> Function()? onAddOtherPond;
  @override
  ConsumerState<QuickRecordForm> createState() => _QuickRecordFormState();
}

class _QuickRecordFormState extends ConsumerState<QuickRecordForm>
    with WidgetsBindingObserver, SessionDraftMixin<QuickRecordForm> {
  @override
  String get sessionDraftKey =>
      'quick-record/${widget.pond.id}/${widget.pond.data['current_crop_id'] ?? widget.pond.stockingDate}/${widget.kind}/${widget.initialDate}/${widget.initialRecordId}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => fields;
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<DateTime>('date', () => date, (value) => date = value),
    SessionDraftValue<bool>(
      'partial',
      () => partial,
      (value) => partial = value,
    ),
    SessionDraftValue<String>(
      'recordId',
      () => recordId,
      (value) => recordId = value,
    ),
    SessionDraftValue<bool>('saved', () => saved, (value) => saved = value),
    SessionDraftValue<Map<String, dynamic>?>(
      'samplingOriginal',
      () => samplingOriginal,
      (value) => samplingOriginal = value,
    ),
    SessionDraftValue<bool>(
      'samplingEditing',
      () => samplingEditing,
      (value) => samplingEditing = value,
    ),
    SessionDraftValue<Map<String, dynamic>?>(
      'harvestOriginal',
      () => harvestOriginal,
      (value) => harvestOriginal = value,
    ),
    SessionDraftValue<bool>(
      'harvestEditing',
      () => harvestEditing,
      (value) => harvestEditing = value,
    ),
    SessionDraftValue<Map<String, dynamic>?>(
      'microbiologyOriginal',
      () => microbiologyOriginal,
      (value) => microbiologyOriginal = value,
    ),
    SessionDraftValue<bool>(
      'microbiologyEditing',
      () => microbiologyEditing,
      (value) => microbiologyEditing = value,
    ),
    SessionDraftValue<List<String>>('fieldNames', () => fields.keys.toList(), (
      value,
    ) {
      for (final name in value) {
        controller(name);
      }
    }),
  ];
  @override
  bool get sessionDraftReady => !loading && !loadFailed;
  @override
  bool get sessionDraftPending => !saved;
  @override
  void restoreSessionDraftContext(Map<String, Object?> values) {
    date = values['date'] as DateTime? ?? date;
  }

  final fields = <String, TextEditingController>{};
  final scroll = ScrollController();
  late DateTime date, farmDay;
  bool partial = true, busy = false, loading = false;
  bool saved = false, loadFailed = false;
  bool _addingAnother = false;
  String? error;
  Map<String, dynamic>? samplingOriginal;
  bool samplingEditing = false;
  Map<String, dynamic>? harvestOriginal;
  List<Map<String, dynamic>> harvestRows = [];
  bool harvestEditing = false, harvestFinancialAccess = true;
  bool _initialHarvestPending = true;
  Map<String, dynamic>? microbiologyOriginal;
  List<Map<String, dynamic>> microbiologyRows = [];
  bool microbiologyEditing = false;
  String recordId = const Uuid().v4();
  Timer? dayTimer;
  int request = 0;

  DailyRecordKind? get recordKind => switch (widget.kind) {
    QuickInputKind.sampling => DailyRecordKind.sampling,
    QuickInputKind.harvest => DailyRecordKind.harvest,
    QuickInputKind.vibrio => DailyRecordKind.microbiology,
    _ => null,
  };
  DateTime get now => widget.now?.call() ?? DateTime.now();
  DateTime get today {
    final india = now.toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateTime(india.year, india.month, india.day);
  }

  bool get hasDraft =>
      !saved &&
      (fields.values.any((field) => field.text.trim().isNotEmpty) || !partial);
  bool get editable => !busy && !loading && !saved && !loadFailed;

  @override
  void initState() {
    super.initState();
    farmDay = today;
    date = DateUtils.dateOnly(widget.initialDate ?? today);
    if (recordKind != null) loading = true;
    initializeSessionDraft(ref.read(sessionDraftStoreProvider));
    WidgetsBinding.instance.addObserver(this);
    if (recordKind != null) {
      _scheduleDayCheck();
      unawaited(load());
    }
  }

  @override
  void didUpdateWidget(covariant QuickRecordForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pond.id != widget.pond.id ||
        oldWidget.kind != widget.kind ||
        oldWidget.pond.firstRecordDate != widget.pond.firstRecordDate ||
        oldWidget.pond.data['current_crop_id'] !=
            widget.pond.data['current_crop_id']) {
      saveSessionDraft();
      farmDay = today;
      date = DateUtils.dateOnly(widget.initialDate ?? today);
      _initialHarvestPending = true;
      ++request;
      busy = false;
      loading = false;
      _reset();
      loading = recordKind != null;
      initializeSessionDraft(ref.read(sessionDraftStoreProvider));
      dayTimer?.cancel();
      if (recordKind != null) {
        _scheduleDayCheck();
        unawaited(load());
      }
    }
  }

  void _scheduleDayCheck() {
    dayTimer?.cancel();
    final utc = now.toUtc();
    final india = utc.add(const Duration(hours: 5, minutes: 30));
    final midnight = DateTime.utc(
      india.year,
      india.month,
      india.day + 1,
    ).subtract(const Duration(hours: 5, minutes: 30));
    dayTimer = Timer(midnight.difference(utc), () {
      if (!mounted) return;
      _checkDay();
      _scheduleDayCheck();
    });
  }

  void _checkDay() {
    final day = today;
    if (DateUtils.isSameDay(day, farmDay)) return;
    farmDay = day;
    if (!busy && !hasDraft) {
      date = day;
      unawaited(load());
      _startAtTop();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (recordKind == null) return;
    if (state == AppLifecycleState.resumed) {
      final previousDay = farmDay;
      _checkDay();
      _scheduleDayCheck();
      if (DateUtils.isSameDay(previousDay, farmDay) &&
          !busy &&
          !loading &&
          !hasDraft &&
          !_addingAnother) {
        unawaited(load());
      }
    }
  }

  void _reset() {
    recordId = const Uuid().v4();
    samplingOriginal = null;
    samplingEditing = false;
    harvestOriginal = null;
    harvestEditing = false;
    harvestFinancialAccess = true;
    microbiologyOriginal = null;
    microbiologyEditing = false;
    for (final field in fields.values) {
      field.clear();
    }
    partial = true;
    saved = false;
    loadFailed = false;
    error = null;
    _addingAnother = false;
  }

  String _storedValue(Object? value) {
    if (value == null) return '';
    if (value is num) {
      return value
          .toDouble()
          .toStringAsFixed(6)
          .replaceFirst(RegExp(r'\.?0+$'), '');
    }
    return value.toString();
  }

  void _restore(Map<String, dynamic> row) {
    recordId = row['id'] as String? ?? const Uuid().v4();
    switch (widget.kind) {
      case QuickInputKind.sampling:
        samplingOriginal = Map<String, dynamic>.from(row);
        controller('count per kg').text = _storedValue(row['count_value']);
        controller('notes').text = row['notes']?.toString() ?? '';
      case QuickInputKind.harvest:
        harvestOriginal = Map<String, dynamic>.from(row);
        harvestFinancialAccess =
            row['_can_view_financials'] as bool? ??
            row.containsKey('price_per_kg');
        partial = row['is_partial'] != false;
        controller('harvest weight').text = _storedValue(row['weight_kg']);
        controller('count per kg').text = _storedValue(row['count_per_kg']);
        controller('price per kg').text = _storedValue(row['price_per_kg']);
        controller('buyer').text = row['buyer_name']?.toString() ?? '';
        controller('notes').text = row['notes']?.toString() ?? '';
      case QuickInputKind.vibrio:
        microbiologyOriginal = Map<String, dynamic>.from(row);
        controller('yellow colonies').text = _storedValue(
          row['yellow_colonies'],
        );
        controller('green colonies').text = _storedValue(row['green_colonies']);
      default:
        break;
    }
    saved = true;
  }

  Future<void> load() async {
    final kind = recordKind;
    if (kind == null) return;
    final version = ++request;
    final pond = widget.pond, day = date;
    setState(() {
      loading = true;
      harvestRows = [];
      microbiologyRows = [];
      _reset();
    });
    try {
      final Map<String, dynamic>? row;
      if (widget.kind == QuickInputKind.harvest ||
          widget.kind == QuickInputKind.vibrio) {
        final list = await ref.refresh(
          dailyRecordRowsProvider((pond: pond, kind: kind, date: day)).future,
        );
        if (!mounted || version != request) return;
        if (widget.kind == QuickInputKind.harvest) {
          harvestRows = list;
        } else {
          microbiologyRows = list;
        }
        if (widget.kind == QuickInputKind.harvest &&
            _initialHarvestPending &&
            widget.initialRecordId != null) {
          row = list
              .where((entry) => entry['id'] == widget.initialRecordId)
              .firstOrNull;
          if (row == null) {
            throw const FormatException(
              'This harvest was removed or moved to another date. Return to History and refresh.',
            );
          }
        } else {
          row = list.firstOrNull;
        }
      } else {
        row = await ref.refresh(
          latestDailyRecordProvider((pond: pond, kind: kind, date: day)).future,
        );
      }
      if (!mounted || version != request) return;
      setState(() {
        if (row != null) _restore(row);
        if (widget.kind == QuickInputKind.harvest &&
            _initialHarvestPending &&
            widget.initialRecordId != null) {
          _initialHarvestPending = false;
          saved = false;
          harvestEditing = true;
        }
        loading = false;
        loadedSessionDraft();
      });
    } catch (e) {
      if (!mounted || version != request) return;
      setState(() {
        loading = false;
        loadFailed = true;
        error = e is FormatException
            ? e.message
            : 'Could not load saved records. Check your connection and retry.';
      });
    }
  }

  void addOrEdit() {
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      if (widget.kind == QuickInputKind.sampling ||
          widget.kind == QuickInputKind.vibrio) {
        saved = false;
        if (widget.kind == QuickInputKind.sampling) {
          samplingEditing = true;
        } else {
          microbiologyEditing = true;
        }
      } else {
        _reset();
        _addingAnother = true;
      }
    });
    _startAtTop();
  }

  void _startAtTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) {
        unawaited(
          scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          ),
        );
      }
    });
  }

  Future<void> chooseDate() async {
    FocusScope.of(context).unfocus();
    final picked = await showDailyRecordDatePicker(
      context: context,
      pond: widget.pond,
      kind: recordKind!,
      initialDate: date,
      firstDate: widget.pond.recordFirstDate(
        preparation:
            widget.kind == QuickInputKind.vibrio ||
            widget.kind == QuickInputKind.treatment ||
            widget.kind == QuickInputKind.water,
      )!,
      lastDate: today,
      currentDate: today,
    );
    if (picked == null ||
        !mounted ||
        busy ||
        DateUtils.isSameDay(picked, date)) {
      return;
    }
    if (hasDraft) {
      // A farmer may fill the form first and then choose its measurement date.
      // Keep that unfinished input rather than replace it with saved values.
      setState(() {
        date = picked;
        error = null;
      });
    } else {
      date = picked;
      await load();
    }
  }

  @override
  void dispose() {
    ++request;
    WidgetsBinding.instance.removeObserver(this);
    dayTimer?.cancel();
    scroll.dispose();
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController controller(String key) =>
      fields.putIfAbsent(key, TextEditingController.new);
  double number(String key, {bool zeroAllowed = false}) {
    final value = double.tryParse(controller(key).text.trim());
    if (value == null ||
        !value.isFinite ||
        (zeroAllowed ? value < 0 : value <= 0)) {
      throw FormatException('Enter a valid $key.');
    }
    return value;
  }

  Future<void> save() async {
    if (!editable) return;
    final version = request;
    final pond = widget.pond, recordDay = date;
    FocusScope.of(context).unfocus();
    final firstRecordDate = widget.pond.recordFirstDate(
      preparation:
          widget.kind == QuickInputKind.vibrio ||
          widget.kind == QuickInputKind.treatment ||
          widget.kind == QuickInputKind.water,
    )!;
    final recordDate = switch (widget.kind) {
      QuickInputKind.close => null,
      QuickInputKind.treatment => null,
      QuickInputKind.tray => null,
      _ => date,
    };
    if (recordDate != null && recordDate.isBefore(firstRecordDate)) {
      setState(
        () => error =
            'New records for this shifted pond begin on ${DateFormat('d MMM yyyy').format(firstRecordDate)}.',
      );
      return;
    }
    if (widget.kind == QuickInputKind.close) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Close ${widget.pond.name} cycle?'),
          content: const Text(
            'Your saved records will remain available. New feed, treatment, tray and test records will stop for this cycle.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Close Cycle'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final repo = ref.read(quickInputRepositoryProvider);
      switch (widget.kind) {
        case QuickInputKind.expenses:
        case QuickInputKind.tray:
        case QuickInputKind.treatment:
          return;
        case QuickInputKind.sampling:
          final result = await submitSessionDraft(
            () => ref
                .read(samplingRepositoryProvider)
                .save(
                  pond: pond,
                  id: recordId,
                  date: recordDay,
                  count: PondCountProtocol.parseSampleCount(
                    controller('count per kg').text,
                  ),
                  notes: controller('notes').text.trim(),
                  original: samplingOriginal,
                ),
          );
          if (mounted && version == request) {
            samplingOriginal = result;
            samplingEditing = false;
          }
        case QuickInputKind.water:
          return;
        case QuickInputKind.vibrio:
          await submitSessionDraft(
            () => repo.saveVibrio(
              id: recordId,
              pond: pond,
              date: recordDay,
              yellowColonies: number('yellow colonies', zeroAllowed: true),
              greenColonies: number('green colonies', zeroAllowed: true),
              totalBacteriaCount:
                  (microbiologyOriginal?['total_bacteria_count'] as num?)
                      ?.toDouble(),
              notes: microbiologyOriginal?['notes']?.toString() ?? '',
              original: microbiologyOriginal,
            ),
          );
        case QuickInputKind.harvest:
          final result = await submitSessionDraft(
            () => repo.saveHarvest(
              id: recordId,
              pond: pond,
              date: recordDay,
              partial: partial,
              weight: number('harvest weight'),
              count: number('count per kg'),
              pricePerKg:
                  harvestOriginal != null &&
                      (!harvestFinancialAccess ||
                          controller('price per kg').text.trim().isEmpty)
                  ? null
                  : number('price per kg'),
              buyer: harvestOriginal != null && !harvestFinancialAccess
                  ? null
                  : controller('buyer').text,
              notes: controller('notes').text,
              original: harvestOriginal,
            ),
          );
          if (mounted && version == request) {
            harvestRows.removeWhere(
              (r) =>
                  r['id'] == result['id'] ||
                  r['harvest_date'] != result['harvest_date'],
            );
            harvestRows.insert(0, result);
            _restore(result);
            harvestEditing = false;
          }
        case QuickInputKind.close:
          await repo.closeCycle(widget.pond.id);
        case QuickInputKind.feed:
          return;
      }
      if (!mounted) return;
      refreshQuickRecords(
        ref,
        pond.id,
        refreshPondList: widget.kind == QuickInputKind.close,
      );
      if (version != request) return;
      clearSessionDraft();
      if (widget.onSaved != null) {
        widget.onSaved!();
        return;
      }
      if (widget.kind != QuickInputKind.tray) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior:
                widget.kind == QuickInputKind.sampling ||
                    widget.kind == QuickInputKind.harvest ||
                    widget.kind == QuickInputKind.vibrio
                ? SnackBarBehavior.floating
                : SnackBarBehavior.fixed,
            margin:
                widget.kind == QuickInputKind.sampling ||
                    widget.kind == QuickInputKind.harvest ||
                    widget.kind == QuickInputKind.vibrio
                ? const EdgeInsets.fromLTRB(16, 0, 16, 130)
                : null,
            content: Text(
              '${widget.kind == QuickInputKind.close ? 'Cycle closed' : 'Record saved'} for ${widget.pond.name}',
            ),
          ),
        );
      }
      setState(() {
        if (recordKind != null && DateUtils.isSameDay(recordDay, today)) {
          saved = true;
          _addingAnother = false;
        } else {
          date = today;
          harvestRows = [];
          _reset();
        }
      });
      if (widget.kind == QuickInputKind.harvest && !saved ||
          widget.kind == QuickInputKind.vibrio) {
        // A backdated save returns to today; load today's saved harvest before
        // allowing another entry so it remains one harvest per pond per day.
        setState(() => busy = false);
        await load();
      }
      if (!saved) _startAtTop();
    } catch (e) {
      if (mounted && version == request) {
        setState(() => error = '$e');
      }
    } finally {
      if (mounted && version == request) setState(() => busy = false);
    }
  }

  void beginHarvestEdit() {
    if (busy || !saved || harvestOriginal == null) return;
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      saved = false;
      harvestEditing = true;
      error = null;
    });
    _startAtTop();
  }

  void cancelObservationEdit() {
    final original = widget.kind == QuickInputKind.harvest
        ? harvestOriginal
        : widget.kind == QuickInputKind.vibrio
        ? microbiologyOriginal
        : samplingOriginal;
    if (original == null || busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      date = DateTime.parse(
        original[widget.kind == QuickInputKind.harvest
                ? 'harvest_date'
                : widget.kind == QuickInputKind.vibrio
                ? 'report_date'
                : 'sample_date']
            as String,
      );
      _restore(original);
      samplingEditing = false;
      harvestEditing = false;
      microbiologyEditing = false;
      error = null;
    });
  }

  Future<void> deleteHarvest() async {
    final original = harvestOriginal;
    if (!saved || busy || original == null) return;
    FocusScope.of(context).unfocus();
    final version = request, pond = widget.pond;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          'Delete ${original['is_partial'] == true ? 'partial harvest' : 'harvest'}?',
        ),
        content: const Text(
          'This removes this harvest from recorded weight and revenue. Pond Economics and cycle totals will update. Feed and sampling records are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete-harvest'),
            style: FilledButton.styleFrom(backgroundColor: AquaColors.danger),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || version != request || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(quickInputRepositoryProvider)
          .deleteHarvest(pond, original);
      if (!mounted) return;
      refreshQuickRecords(ref, pond.id, refreshPondList: false);
      if (version != request) return;
      setState(() {
        harvestRows.removeWhere((r) => r['id'] == original['id']);
        _reset();
        if (harvestRows.isNotEmpty) _restore(harvestRows.first);
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Harvest record deleted')));
    } catch (e) {
      if (mounted && version == request) setState(() => error = '$e');
    } finally {
      if (mounted && version == request) setState(() => busy = false);
    }
  }

  Future<void> deleteMicrobiology() async {
    final selected = microbiologyOriginal;
    if (!saved || busy || selected == null) return;
    final version = request, pond = widget.pond;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete microbiology report?'),
        content: const Text(
          'This removes the saved colony counts for this date from pond history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete-microbiology'),
            style: FilledButton.styleFrom(backgroundColor: AquaColors.danger),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || busy || version != request) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(quickInputRepositoryProvider)
          .deleteDailyLabReport(pond, 'microbiology', selected);
      if (!mounted || version != request) return;
      refreshQuickRecords(ref, pond.id, refreshPondList: false);
      setState(() {
        microbiologyRows.removeWhere((r) => r['id'] == selected['id']);
        _reset();
        if (microbiologyRows.isNotEmpty) _restore(microbiologyRows.first);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Microbiology report deleted')),
      );
    } catch (e) {
      if (mounted && version == request) setState(() => error = '$e');
    } finally {
      if (mounted && version == request) setState(() => busy = false);
    }
  }

  Future<void> deleteSampling() async {
    final original = samplingOriginal;
    if (!saved || busy || original == null) return;
    FocusScope.of(context).unfocus();
    final version = request, pond = widget.pond;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete sampling observation?'),
        content: const Text(
          'This removes the count and notes for this date. Pond Insights and weekly growth will use the remaining samples. Feed records will be kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete-sampling'),
            style: FilledButton.styleFrom(backgroundColor: AquaColors.danger),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || version != request || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref.read(samplingRepositoryProvider).delete(pond, original);
      if (!mounted) return;
      refreshQuickRecords(ref, pond.id, refreshPondList: false);
      if (version != request) return;
      setState(_reset);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sampling observation deleted')),
      );
    } catch (e) {
      if (mounted && version == request) setState(() => error = '$e');
    } finally {
      if (mounted && version == request) setState(() => busy = false);
    }
  }

  bool get compactLayout =>
      widget.kind == QuickInputKind.sampling ||
      widget.kind == QuickInputKind.harvest ||
      widget.kind == QuickInputKind.vibrio;
  TextStyle get fieldValue =>
      compactLayout ? CompactRecordControls.value : RecordFormDesign.value;
  TextStyle get fieldLabel => compactLayout
      ? CompactRecordControls.label
      : const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: AquaColors.ink,
        );
  InputDecoration get fieldDecoration =>
      compactLayout ? CompactRecordControls.input('') : RecordFormDesign.input;

  Widget input(
    String key,
    String label, {
    String? suffix,
    bool optional = false,
    bool numeric = true,
    bool available = true,
    bool compact = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: compactLayout
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.start,
      children: [
        Text('$label${optional ? ' (Optional)' : ''}', style: fieldLabel),
        SizedBox(height: compactLayout ? 6 : 7),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: compact ? 320 : double.infinity,
          ),
          child: TextField(
            style: fieldValue,
            key: ValueKey('quick-record-$key'),
            controller: controller(key),
            enabled: editable && available,
            keyboardType: numeric
                ? const TextInputType.numberWithOptions(decimal: true)
                : TextInputType.text,
            onChanged:
                key == 'harvest weight' ||
                    key == 'price per kg' ||
                    key == 'yellow colonies' ||
                    key == 'green colonies'
                ? (_) => setState(() {})
                : null,
            decoration: fieldDecoration.copyWith(suffixText: suffix),
          ),
        ),
      ],
    ),
  );
  Widget dateButton(String label) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: fieldLabel),
        SizedBox(height: compactLayout ? 6 : 7),
        OutlinedButton(
          key: ValueKey('quick-record-date-${widget.kind.name}'),
          style: CompactRecordControls.date,
          onPressed:
              busy ||
                  loading ||
                  widget.pond
                      .recordFirstDate(
                        preparation:
                            widget.kind == QuickInputKind.vibrio ||
                            widget.kind == QuickInputKind.treatment ||
                            widget.kind == QuickInputKind.water,
                      )!
                      .isAfter(today)
              ? null
              : chooseDate,
          child: Row(
            children: [
              Expanded(child: Text(DateFormat('dd MMMM yyyy').format(date))),
              const Icon(Icons.calendar_today_outlined, size: 18),
            ],
          ),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    if (widget.kind == QuickInputKind.water) {
      return WaterReportForm(pond: widget.pond, now: widget.now);
    }
    if (widget.kind == QuickInputKind.tray) {
      return FeedingTrayForm(
        pond: widget.pond,
        initialDate: widget.initialDate,
        onSaved: widget.onSaved,
      );
    }
    if (widget.kind == QuickInputKind.treatment) {
      return InlinePondRecordForm(
        pond: widget.pond,
        feed: false,
        initialDate: widget.initialDate,
        onSaved: widget.onSaved,
      );
    }
    final firstRecordDate = widget.pond.recordFirstDate(
      preparation:
          widget.kind == QuickInputKind.vibrio ||
          widget.kind == QuickInputKind.treatment ||
          widget.kind == QuickInputKind.water,
    )!;
    final recordsStarted =
        (widget.pond.active ||
            (widget.pond.supportsPreparation &&
                widget.kind == QuickInputKind.vibrio)) &&
        !firstRecordDate.isAfter(today);
    return RecordFormFocus(
      child: Theme(
        data: RecordFormDesign.theme(Theme.of(context)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                controller: scroll,
                key: ValueKey(
                  'quick-record-scroll-${widget.kind.name}-${widget.pond.id}',
                ),
                padding: const EdgeInsets.all(16),
                children: [
                  if (!recordsStarted && widget.kind != QuickInputKind.close)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        'This pond was shifted from a nursery. New records begin on ${DateFormat('d MMM yyyy').format(firstRecordDate)}.',
                        style: const TextStyle(color: AquaColors.muted),
                      ),
                    ),
                  if (loading) const LinearProgressIndicator(),
                  if (saved)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.check_circle_outline,
                            color: AquaColors.success,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              DateUtils.isSameDay(date, today)
                                  ? 'Saved for today'
                                  : 'Saved record',
                              key: ValueKey(
                                'daily-record-saved-${widget.kind.name}',
                              ),
                              style: const TextStyle(color: AquaColors.success),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (widget.kind == QuickInputKind.sampling) ...[
                    dateButton('Date'),
                    CompactRecordLabel(
                      'Count (Shrimp/kg)',
                      TextField(
                        key: const ValueKey('quick-record-count per kg'),
                        style: fieldValue,
                        controller: controller('count per kg'),
                        enabled: editable,
                        onChanged: (_) => setState(() {}),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: fieldDecoration,
                      ),
                    ),
                    CompactRecordLabel(
                      'Average Shrimp Weight (gms)',
                      InputDecorator(
                        decoration: fieldDecoration,
                        child: Text(() {
                          final count = double.tryParse(
                            controller('count per kg').text.trim(),
                          );
                          return count == null || count <= 0
                              ? ''
                              : (1000 / count).toStringAsFixed(3);
                        }(), style: fieldValue),
                      ),
                    ),
                    input('notes', 'Notes', optional: true, numeric: false),
                  ],
                  if (widget.kind == QuickInputKind.vibrio) ...[
                    dateButton('Date'),
                    if (microbiologyRows.length > 1 && !microbiologyEditing)
                      CompactRecordLabel(
                        'Saved reports',
                        AquaDropdownFormField<String>(
                          key: ValueKey(
                            'microbiology-report-selector-$recordId',
                          ),
                          decoration: fieldDecoration,
                          style: fieldValue,
                          initialValue:
                              microbiologyRows.any((r) => r['id'] == recordId)
                              ? recordId
                              : null,
                          items: [
                            for (final (index, row) in microbiologyRows.indexed)
                              DropdownMenuItem(
                                value: row['id'] as String,
                                child: Text(
                                  '${index + 1}. ${_storedValue(row['total_vibrio_count'] ?? (row['yellow_colonies'] as num) + (row['green_colonies'] as num))} colonies',
                                ),
                              ),
                          ],
                          onChanged: busy || loading
                              ? null
                              : (id) {
                                  final row = microbiologyRows
                                      .where((r) => r['id'] == id)
                                      .firstOrNull;
                                  if (row != null) {
                                    setState(() => _restore(row));
                                  }
                                },
                        ),
                      ),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        'One microbiology report per pond per day.',
                        style: TextStyle(fontSize: 12, color: AquaColors.muted),
                      ),
                    ),
                    input('yellow colonies', 'Yellow Colonies'),
                    input('green colonies', 'Green Colonies'),
                    CompactRecordLabel(
                      'Total Count',
                      InputDecorator(
                        key: const ValueKey('microbiology-total-count'),
                        decoration: fieldDecoration,
                        child: Text(() {
                          final yellow = double.tryParse(
                            controller('yellow colonies').text.trim(),
                          );
                          final green = double.tryParse(
                            controller('green colonies').text.trim(),
                          );
                          return yellow == null ||
                                  green == null ||
                                  !yellow.isFinite ||
                                  !green.isFinite ||
                                  yellow < 0 ||
                                  green < 0 ||
                                  !(yellow + green).isFinite
                              ? ''
                              : (yellow + green).toStringAsFixed(2);
                        }(), style: fieldValue),
                      ),
                    ),
                  ],
                  if (widget.kind == QuickInputKind.harvest) ...[
                    dateButton('Harvest Date'),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        'One harvest per pond per day.',
                        style: TextStyle(fontSize: 12, color: AquaColors.muted),
                      ),
                    ),
                    if (harvestRows.length > 1 && !_addingAnother)
                      CompactRecordLabel(
                        'Saved harvests',
                        AquaDropdownFormField<String>(
                          key: ValueKey('harvest-record-selector-$recordId'),
                          initialValue:
                              harvestRows.any((r) => r['id'] == recordId)
                              ? recordId
                              : null,
                          isExpanded: true,
                          style: fieldValue,
                          decoration: fieldDecoration,
                          items: [
                            for (final (index, row) in harvestRows.indexed)
                              DropdownMenuItem(
                                value: row['id'] as String,
                                child: Text(
                                  '${index + 1}. ${row['is_partial'] == true ? 'Partial' : 'Full'} · ${_storedValue(row['weight_kg'])} kg',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: busy || loading || harvestEditing
                              ? null
                              : (id) {
                                  final row = harvestRows
                                      .where((r) => r['id'] == id)
                                      .firstOrNull;
                                  if (row != null) {
                                    setState(() {
                                      _restore(row);
                                      error = null;
                                    });
                                  }
                                },
                        ),
                      ),

                    Text('Harvest Type *', style: fieldLabel),
                    SizedBox(height: compactLayout ? 6 : 7),
                    SegmentedButton<bool>(
                      style: SegmentedButton.styleFrom(
                        textStyle: CompactRecordControls.value,
                        minimumSize: const Size(0, 40),
                        visualDensity: VisualDensity.standard,
                      ),
                      segments: const [
                        ButtonSegment(value: true, label: Text('Partial')),
                        ButtonSegment(
                          value: false,
                          label: Text('Full harvest'),
                        ),
                      ],
                      selected: {partial},
                      onSelectionChanged: !editable
                          ? null
                          : (v) => setState(() => partial = v.single),
                    ),
                    const SizedBox(height: 16),
                    input('harvest weight', 'Total Weight', suffix: 'kg'),
                    input('count per kg', 'Count', suffix: 'tail/kg'),
                    input(
                      'price per kg',
                      'Price per kg',
                      suffix: '₹',
                      available:
                          harvestOriginal == null || harvestFinancialAccess,
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      margin: const EdgeInsets.only(bottom: 16),
                      color: AquaColors.surfaceLow,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text('Total Price', style: fieldValue),
                          ),
                          Text(
                            !harvestFinancialAccess ||
                                    (harvestOriginal != null &&
                                        controller(
                                          'price per kg',
                                        ).text.trim().isEmpty)
                                ? '—'
                                : (() {
                                    final total = harvestRevenueRupees(
                                      double.tryParse(
                                        controller('harvest weight').text,
                                      ),
                                      double.tryParse(
                                        controller('price per kg').text,
                                      ),
                                    );
                                    return total == null
                                        ? '—'
                                        : '₹${total.toStringAsFixed(2)}';
                                  })(),
                            style: fieldValue.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text('Buyer (Optional)', style: fieldLabel),
                    SizedBox(height: compactLayout ? 6 : 7),
                    TextField(
                      style: fieldValue,
                      controller: controller('buyer'),
                      enabled:
                          editable &&
                          (harvestOriginal == null || harvestFinancialAccess),
                      decoration: fieldDecoration,
                    ),
                    if (!harvestFinancialAccess)
                      const Text(
                        'Saved price and buyer details are kept when editing this harvest.',
                        style: TextStyle(fontSize: 12, color: AquaColors.muted),
                      ),
                    if (!partial) ...[
                      const SizedBox(height: 14),
                      const Text(
                        'Save the harvest, then use Close Cycle when cultivation is finished.',
                      ),
                    ],
                    const SizedBox(height: 14),
                  ],
                  if (widget.kind == QuickInputKind.harvest) ...[
                    Text('Notes (Optional)', style: fieldLabel),
                    SizedBox(height: compactLayout ? 6 : 7),
                    TextField(
                      style: fieldValue,
                      controller: controller('notes'),
                      enabled: editable,
                      minLines: compactLayout ? 1 : 3,
                      maxLines: 3,
                      decoration: fieldDecoration.copyWith(
                        hintText: 'Add a note',
                      ),
                    ),
                  ],
                  if (widget.kind == QuickInputKind.close) ...[
                    const Icon(
                      Icons.task_alt_rounded,
                      size: 56,
                      color: AquaColors.brand,
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Finish ${widget.pond.name}’s cycle',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Save all harvest and daily records before closing. Your existing records will remain available.',
                    ),
                  ],
                  if (saved &&
                      (widget.kind == QuickInputKind.sampling ||
                          widget.kind == QuickInputKind.harvest ||
                          widget.kind == QuickInputKind.vibrio))
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        key: ValueKey(switch (widget.kind) {
                          QuickInputKind.sampling =>
                            'delete-sampling-observation',
                          QuickInputKind.harvest =>
                            'delete-harvest-observation',
                          _ => 'delete-microbiology-report',
                        }),
                        onPressed: busy || loading || loadFailed
                            ? null
                            : switch (widget.kind) {
                                QuickInputKind.sampling => deleteSampling,
                                QuickInputKind.harvest => deleteHarvest,
                                _ => deleteMicrobiology,
                              },
                        style: TextButton.styleFrom(
                          foregroundColor: AquaColors.danger,
                        ),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: Text(switch (widget.kind) {
                          QuickInputKind.sampling => 'Delete observation',
                          QuickInputKind.harvest => 'Delete harvest',
                          _ => 'Delete report',
                        }),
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
            if (loadFailed)
              TextButton(
                key: ValueKey('retry-daily-${widget.kind.name}'),
                onPressed: loading ? null : load,
                child: const Text('Retry loading saved records'),
              ),
            if (samplingEditing || harvestEditing || microbiologyEditing)
              TextButton(
                onPressed: busy ? null : cancelObservationEdit,
                child: const Text('Cancel'),
              ),
            if (saved &&
                widget.kind != QuickInputKind.harvest &&
                widget.kind != QuickInputKind.vibrio &&
                widget.kind != QuickInputKind.sampling)
              TextButton.icon(
                key: ValueKey('add-or-edit-daily-${widget.kind.name}'),
                onPressed: busy ? null : addOrEdit,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text(switch (widget.kind) {
                  QuickInputKind.sampling => 'Edit sampling data',
                  _ => 'Add another report',
                }),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton(
                key: ValueKey('save-daily-${widget.kind.name}'),
                style: compactLayout
                    ? CompactRecordControls.save
                    : RecordFormDesign.save,
                onPressed:
                    busy ||
                        loading ||
                        loadFailed ||
                        (!recordsStarted && widget.kind != QuickInputKind.close)
                    ? null
                    : saved && widget.kind == QuickInputKind.sampling
                    ? addOrEdit
                    : saved && widget.kind == QuickInputKind.harvest
                    ? beginHarvestEdit
                    : saved && widget.kind == QuickInputKind.vibrio
                    ? addOrEdit
                    : editable
                    ? save
                    : null,
                child: Text(
                  busy
                      ? 'Saving…'
                      : loading
                      ? 'Loading…'
                      : saved && widget.kind == QuickInputKind.sampling
                      ? 'Edit observation'
                      : saved && widget.kind == QuickInputKind.harvest
                      ? 'Edit harvest'
                      : saved && widget.kind == QuickInputKind.vibrio
                      ? 'Edit report'
                      : saved
                      ? 'Saved'
                      : samplingEditing || harvestEditing || microbiologyEditing
                      ? 'Save changes'
                      : widget.kind == QuickInputKind.close
                      ? 'Close Cycle'
                      : 'Save',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
