import '../../core/widgets/session_draft.dart';
import 'dart:async';
import '../../core/widgets/aqua_dropdown.dart';
import '../../core/widgets/inline_manual_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../app/theme.dart';
import '../../core/data/daily_record_repository.dart';
import '../../core/widgets/daily_record_date_picker.dart';
import '../../core/data/quick_input_repository.dart';
import 'compact_record_controls.dart';
import 'quick_input_screen.dart';
import 'record_form_design.dart';
import 'record_form_focus.dart';

class WaterReportForm extends ConsumerStatefulWidget {
  const WaterReportForm({super.key, required this.pond, this.now});
  final QuickPond pond;
  final DateTime Function()? now;
  @override
  ConsumerState<WaterReportForm> createState() => _WaterReportFormState();
}

class _WaterReportFormState extends ConsumerState<WaterReportForm>
    with WidgetsBindingObserver, SessionDraftMixin<WaterReportForm> {
  @override
  String get sessionDraftKey =>
      'water/${widget.pond.id}/${widget.pond.data['current_crop_id'] ?? widget.pond.stockingDate}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    ...fields,
    'shrimpCondition': shrimpCondition,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<DateTime>('date', () => date, (value) => date = value),
    SessionDraftValue<String>(
      'recordId',
      () => recordId,
      (value) => recordId = value,
    ),
    SessionDraftValue<bool>('saved', () => saved, (value) => saved = value),
    SessionDraftValue<bool>(
      'editing',
      () => editing,
      (value) => editing = value,
    ),
    SessionDraftValue<Map<String, dynamic>?>(
      'original',
      () => original,
      (value) => original = value,
    ),
    SessionDraftValue<bool>(
      'alkalinityManual',
      () => alkalinityManual,
      (value) => alkalinityManual = value,
    ),
    SessionDraftValue<Map<String, String?>>(
      'selections',
      () => Map<String, String?>.of(selections),
      (value) {
        selections
          ..clear()
          ..addAll(value);
      },
    ),
  ];
  @override
  bool get sessionDraftReady => !loading && !loadFailed;
  @override
  bool get sessionDraftPending => !saved;
  @override
  void restoreSessionDraftContext(Map<String, Object?> values) {
    date = values['date'] as DateTime? ?? date;
  }

  static const labels = {
    'ph': 'pH',
    'salinity': 'Salinity',
    'carbonates': 'Carbonates (CO₃)',
    'bicarbonates': 'Bicarbonates (HCO₃)',
    'total_alkalinity': 'Total Alkalinity',
    'calcium': 'Calcium (Ca⁺⁺)',
    'magnesium': 'Magnesium (Mg⁺⁺)',
    'total_hardness': 'Total Hardness',
    'potassium': 'Potassium (K)',
    'sodium': 'Sodium (Na)',
    'total_ammonia': 'Total Ammonia (TAN)',
    'un_ionised_ammonia': 'U. Ammonia',
    'nitrites': 'Nitrite (NO₂)',
  };
  final fields = {for (final key in labels.keys) key: TextEditingController()};
  final shrimpCondition = TextEditingController();
  final scroll = ScrollController();
  final selections = <String, String?>{
    'ph': null,
    'salinity': null,
    'carbonates': null,
  };
  bool busy = false, alkalinityManual = false, loading = true;
  bool saved = false, loadFailed = false;
  bool editing = false;
  Map<String, dynamic>? original;
  List<Map<String, dynamic>> reportRows = [];
  String? error;
  String recordId = const Uuid().v4();
  int request = 0;
  Timer? dayTimer;
  late DateTime date, farmDay;
  DateTime get now => widget.now?.call() ?? DateTime.now();
  DateTime get today {
    final t = now.toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateTime(t.year, t.month, t.day);
  }

  bool get hasDraft =>
      !saved &&
      (shrimpCondition.text.isNotEmpty ||
          fields.values.any((field) => field.text.isNotEmpty) ||
          selections.values.any((value) => value != null));
  bool get editable => !busy && !loading && !saved && !loadFailed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    date = farmDay = today;
    initializeSessionDraft(ref.read(sessionDraftStoreProvider));
    _scheduleDayCheck();
    unawaited(load());
  }

  @override
  void didUpdateWidget(covariant WaterReportForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pond.id != widget.pond.id ||
        oldWidget.pond.firstRecordDate != widget.pond.firstRecordDate ||
        oldWidget.pond.data['current_crop_id'] !=
            widget.pond.data['current_crop_id']) {
      saveSessionDraft();
      date = farmDay = today;
      busy = false;
      _reset();
      loading = true;
      initializeSessionDraft(ref.read(sessionDraftStoreProvider));
      unawaited(load());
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
    if (state == AppLifecycleState.resumed) {
      _checkDay();
      _scheduleDayCheck();
    }
  }

  void _reset() {
    recordId = const Uuid().v4();
    original = null;
    editing = false;
    shrimpCondition.clear();
    for (final field in fields.values) {
      field.clear();
    }
    selections.updateAll((key, value) => null);
    alkalinityManual = false;
    saved = false;
    error = null;
    loadFailed = false;
  }

  String _number(num value) =>
      value.toDouble().toStringAsFixed(6).replaceFirst(RegExp(r'\.?0+$'), '');

  void _restore(Map<String, dynamic> report) {
    recordId = report['id'] as String;
    original = Map<String, dynamic>.from(report);
    shrimpCondition.text = report['notes']?.toString() ?? '';
    for (final key in labels.keys) {
      final value = report[key];
      fields[key]!.text = value is num
          ? _number(value)
          : value?.toString() ?? '';
    }
    for (final key in selections.keys) {
      final value = measured(key);
      selections[key] = value == null
          ? null
          : choices(key)
                    .where((choice) => double.tryParse(choice) == value)
                    .firstOrNull ??
                'manual';
    }
    alkalinityManual =
        fields['total_alkalinity']!.text !=
        calculated(measured('carbonates'), measured('bicarbonates'));
    saved = true;
    editing = false;
  }

  Future<void> load() async {
    final version = ++request;
    final pond = widget.pond, day = date;
    setState(() {
      loading = true;
      reportRows = [];
      _reset();
    });
    try {
      final reports = await ref.refresh(
        dailyRecordRowsProvider((
          pond: pond,
          kind: DailyRecordKind.water,
          date: day,
        )).future,
      );
      if (!mounted || version != request) return;
      setState(() {
        reportRows = reports;
        if (reports.isNotEmpty) _restore(reports.first);
        loading = false;
        loadedSessionDraft();
      });
    } catch (_) {
      if (!mounted || version != request) return;
      setState(() {
        loading = false;
        loadFailed = true;
        error =
            'Could not load saved water readings. Check your connection and retry.';
      });
    }
  }

  void beginEdit() {
    if (!saved || busy || original == null) return;
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      saved = false;
      editing = true;
      error = null;
    });
    _startAtTop();
  }

  void cancelEdit() {
    if (!editing || busy || original == null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      date = DateTime.parse(original!['report_date'] as String);
      _restore(original!);
      error = null;
    });
  }

  Future<void> deleteReport() async {
    final selected = original;
    if (!saved || busy || selected == null) return;
    final version = request, pond = widget.pond;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete water report?'),
        content: const Text(
          'This removes the saved water readings for this date from pond history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete-water-report'),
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
          .deleteDailyLabReport(pond, 'water', selected);
      if (!mounted || version != request) return;
      clearSessionDraft();
      refreshQuickRecords(ref, pond.id, refreshPondList: false);
      setState(() {
        reportRows.removeWhere((r) => r['id'] == selected['id']);
        _reset();
        if (reportRows.isNotEmpty) _restore(reportRows.first);
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Water report deleted')));
    } catch (e) {
      if (mounted && version == request) setState(() => error = '$e');
    } finally {
      if (mounted && version == request) setState(() => busy = false);
    }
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

  @override
  void dispose() {
    ++request;
    WidgetsBinding.instance.removeObserver(this);
    dayTimer?.cancel();
    scroll.dispose();
    shrimpCondition.dispose();
    for (final field in fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  double? measured(String key) {
    final n = double.tryParse(fields[key]!.text.trim());
    return n != null && n.isFinite && n >= 0 ? n : null;
  }

  String calculated(double? a, double? b, {bool hardness = false}) {
    if (a == null || b == null) return '';
    final value = hardness ? 2.497 * a + 4.118 * b : a + b;
    if (!value.isFinite) return '';
    if (value >= 1e21) return value.toString();
    return value.toStringAsFixed(6).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  void recalculate() {
    if (!alkalinityManual) {
      fields['total_alkalinity']!.text = calculated(
        measured('carbonates'),
        measured('bicarbonates'),
      );
    }
    fields['total_hardness']!.text = calculated(
      measured('calcium'),
      measured('magnesium'),
      hardness: true,
    );
  }

  void changed(String key) => setState(() {
    if (key == 'total_alkalinity') alkalinityManual = true;
    recalculate();
    error = null;
  });

  Future<void> chooseDate() async {
    FocusScope.of(context).unfocus();
    final version = request;
    final picked = await showDailyRecordDatePicker(
      context: context,
      pond: widget.pond,
      kind: DailyRecordKind.water,
      initialDate:
          date.isBefore(widget.pond.recordFirstDate(preparation: true)!)
          ? widget.pond.recordFirstDate(preparation: true)!
          : date,
      firstDate: widget.pond.recordFirstDate(preparation: true)!,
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
    if (hasDraft) {
      setState(() => date = picked);
      return;
    }
    date = picked;
    await load();
  }

  List<String> choices(String key) => switch (key) {
    'ph' => [for (var n = 70; n <= 90; n++) (n / 10).toStringAsFixed(1)],
    'salinity' => [for (var n = 1; n <= 40; n++) '$n'],
    _ => [for (var n = 0; n <= 40; n++) '$n'],
  };
  Widget numeric(String key, {bool manual = false}) => TextField(
    key: ValueKey('water-input-$key'),
    controller: fields[key],
    enabled: editable,
    readOnly: key == 'total_hardness',
    style: CompactRecordControls.value,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    textInputAction: TextInputAction.next,
    onChanged: (v) => changed(key),
    decoration: CompactRecordControls.input(
      manual ? 'Enter ${labels[key]}' : '',
    ),
  );

  Widget dropdown(String key) {
    if (selections[key] == 'manual') {
      return InlineManualInput(
        inputKey: ValueKey('water-input-$key'),
        controller: fields[key]!,
        enabled: editable,
        style: CompactRecordControls.value,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.next,
        decoration: CompactRecordControls.input('Enter ${labels[key]}'),
        onChanged: (_) => changed(key),
        onSelectSaved: () {
          FocusScope.of(context).unfocus();
          setState(() {
            selections[key] = null;
            fields[key]!.clear();
            recalculate();
            error = null;
          });
        },
      );
    }
    return AquaDropdownFormField<String>(
      key: ValueKey('water-select-$key-$recordId'),
      initialValue: selections[key],
      style: CompactRecordControls.value,
      isExpanded: true,
      decoration: CompactRecordControls.input('Choose ${labels[key]}'),
      icon: const Icon(Icons.keyboard_arrow_down, size: 20),
      menuMaxHeight: 320,
      items: [
        for (final value in choices(key))
          DropdownMenuItem(value: value, child: Text(value)),
        const DropdownMenuItem(value: 'manual', child: Text('Enter Manually')),
      ],
      onChanged: editable
          ? (value) => setState(() {
              selections[key] = value;
              fields[key]!.text = value == 'manual' ? '' : value ?? '';
              recalculate();
              error = null;
            })
          : null,
    );
  }

  Future<void> save() async {
    if (!editable) return;
    final version = request;
    final correcting = original != null;
    final pond = widget.pond, reportDate = date;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final readings = <String, double>{};
      for (final key in labels.keys) {
        if (waterReportOptionalReadingKeys.contains(key) &&
            fields[key]!.text.trim().isEmpty) {
          continue;
        }
        final n = measured(key);
        if (n == null) {
          throw FormatException('Enter a valid ${labels[key]}.');
        }
        readings[key] = n;
      }
      await submitSessionDraft(
        () => ref
            .read(quickInputRepositoryProvider)
            .saveWater(
              id: recordId,
              pond: pond,
              date: reportDate,
              readings: readings,
              notes: shrimpCondition.text,
              original: original,
            ),
      );
      if (!mounted || version != request) return;
      ref.invalidate(
        latestDailyRecordProvider((
          pond: pond,
          kind: DailyRecordKind.water,
          date: reportDate,
        )),
      );
      ref.invalidate(
        dailyRecordDatesProvider((pond: pond, kind: DailyRecordKind.water)),
      );
      clearSessionDraft();
      refreshQuickRecords(ref, pond.id, refreshPondList: false);
      setState(() {
        if (DateUtils.isSameDay(reportDate, today)) {
          saved = true;
        } else {
          date = today;
          _reset();
        }
      });
      setState(() => busy = false);
      await load();
      if (!mounted) return;
      if (!saved) _startAtTop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 130),
          content: Text(
            'Water report ${correcting ? 'updated' : 'added'} to ${pond.name}',
          ),
        ),
      );
    } catch (e) {
      if (mounted && version == request) {
        setState(
          () => error = e is FormatException
              ? e.message
              : e is PostgrestException &&
                    ['PGRST204', '42703', '23514'].contains(e.code)
              ? 'Water report was not saved. Apply the latest Add Water Report database update and retry. Your readings are still here.'
              : e is PostgrestException
              ? e.message
              : 'Could not save the water report. Check your connection and retry.',
        );
      }
    } finally {
      if (mounted && version == request) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final started =
        (widget.pond.active || widget.pond.supportsPreparation) &&
        !widget.pond.recordFirstDate(preparation: true)!.isAfter(today);
    return RecordFormFocus(
      child: Theme(
        data: RecordFormDesign.theme(Theme.of(context)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                controller: scroll,
                key: ValueKey('quick-record-scroll-water-${widget.pond.id}'),
                padding: const EdgeInsets.all(16),
                children: [
                  if (loading) const LinearProgressIndicator(),
                  CompactRecordLabel(
                    'Date',
                    OutlinedButton(
                      key: const ValueKey('water-date'),
                      style: CompactRecordControls.date,
                      onPressed: busy || loading || !started
                          ? null
                          : chooseDate,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              DateFormat('dd MMMM yyyy').format(date),
                            ),
                          ),
                          const Icon(Icons.calendar_today_outlined, size: 18),
                        ],
                      ),
                    ),
                  ),
                  if (reportRows.length > 1 && !editing)
                    CompactRecordLabel(
                      'Saved reports',
                      AquaDropdownFormField<String>(
                        key: ValueKey('water-report-selector-$recordId'),
                        initialValue: reportRows.any((r) => r['id'] == recordId)
                            ? recordId
                            : null,
                        items: [
                          for (final (index, row) in reportRows.indexed)
                            DropdownMenuItem(
                              value: row['id'] as String,
                              child: Text(
                                '${index + 1}. pH ${_number((row['ph'] as num?) ?? 0)}',
                              ),
                            ),
                        ],
                        onChanged: busy || loading
                            ? null
                            : (id) {
                                final row = reportRows
                                    .where((r) => r['id'] == id)
                                    .firstOrNull;
                                if (row != null) setState(() => _restore(row));
                              },
                      ),
                    ),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'One water report per pond per day.',
                      style: TextStyle(fontSize: 12, color: AquaColors.muted),
                    ),
                  ),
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
                                  ? 'Today’s water report is saved.'
                                  : 'Saved water report',
                              style: const TextStyle(color: AquaColors.success),
                            ),
                          ),
                        ],
                      ),
                    ),
                  for (final key in labels.keys) ...[
                    CompactRecordLabel(
                      labels[key]!,
                      selections.containsKey(key)
                          ? dropdown(key)
                          : numeric(key),
                    ),
                    if (key == 'total_alkalinity' && alkalinityManual)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          key: const ValueKey(
                            'water-use-calculated-alkalinity',
                          ),
                          onPressed: editable
                              ? () => setState(() {
                                  alkalinityManual = false;
                                  recalculate();
                                })
                              : null,
                          child: const Text(
                            'Use calculated value',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                  ],
                  CompactRecordLabel(
                    'Note',
                    TextField(
                      key: const ValueKey('water-shrimp-condition'),
                      controller: shrimpCondition,
                      enabled: editable,
                      style: CompactRecordControls.value,
                      keyboardType: TextInputType.multiline,
                      minLines: 2,
                      maxLines: 3,
                      onChanged: (_) => setState(() => error = null),
                      decoration: CompactRecordControls.input(
                        'Shrimp Condition',
                      ),
                    ),
                  ),
                  if (saved && original != null)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        key: const ValueKey('delete-water-report'),
                        onPressed: busy || loading || loadFailed
                            ? null
                            : deleteReport,
                        style: TextButton.styleFrom(
                          foregroundColor: AquaColors.danger,
                        ),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Delete report'),
                      ),
                    ),
                ],
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: QuickError(error!),
              ),
            if (loadFailed)
              TextButton(
                key: const ValueKey('retry-water-report'),
                onPressed: loading ? null : load,
                child: const Text('Retry loading water report'),
              ),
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
                    if (editing)
                      TextButton(
                        key: const ValueKey('cancel-water-edit'),
                        onPressed: busy ? null : cancelEdit,
                        child: const Text('Cancel'),
                      ),
                    FilledButton(
                      key: const ValueKey('save-water-report'),
                      style: CompactRecordControls.save,
                      onPressed: !started || busy || loading || loadFailed
                          ? null
                          : saved
                          ? beginEdit
                          : editable
                          ? save
                          : null,
                      child: Text(
                        busy
                            ? 'Saving…'
                            : loading
                            ? 'Loading…'
                            : saved
                            ? 'Edit report'
                            : editing
                            ? 'Save changes'
                            : 'Save',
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
}
