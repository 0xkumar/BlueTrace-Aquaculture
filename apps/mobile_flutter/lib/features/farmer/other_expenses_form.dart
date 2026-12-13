import '../../core/data/session_drafts.dart'
    show SessionDraftSnapshot, draftValuesEqual;
import '../../core/widgets/session_draft.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme.dart';
import '../../core/data/other_expenses_repository.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/data/pond_expenses_repository.dart';
import '../../core/data/quick_input_repository.dart';
import '../../core/data/reports_repository.dart';
import '../../core/data/seed_repository.dart';
import '../../core/widgets/aqua_dropdown.dart';
import '../../core/widgets/saved_record_date_picker.dart';
import 'quick_input_screen.dart';
import 'record_form_design.dart';

class OtherExpensesForm extends ConsumerStatefulWidget {
  const OtherExpensesForm({
    super.key,
    required this.pond,
    this.initialDate,
    this.now,
    this.onSaved,
  });
  final QuickPond pond;
  final DateTime? initialDate;
  final DateTime Function()? now;
  final VoidCallback? onSaved;

  @override
  ConsumerState<OtherExpensesForm> createState() => _OtherExpensesFormState();
}

class _ExpenseDraft {
  _ExpenseDraft([this.original, String? draftId])
    : id = draftId ?? original?['id'] as String? ?? const Uuid().v4(),
      type = TextEditingController(
        text: original?['daily_input_type'] as String? ?? '',
      ),
      amount = TextEditingController(
        text: original == null
            ? ''
            : (original['amount'] as num).toStringAsFixed(2),
      ),
      note = TextEditingController(
        text: original?['description'] as String? ?? '',
      ),
      editing = original == null {
    manual = type.text.isNotEmpty && !otherExpenseTypes.contains(type.text);
  }
  final String id;
  Map<String, dynamic>? original;
  final TextEditingController type, amount, note;
  final typeFocus = FocusNode();
  late bool manual;
  bool editing;
  bool get hasContent =>
      type.text.trim().isNotEmpty ||
      amount.text.trim().isNotEmpty ||
      note.text.trim().isNotEmpty;
  void dispose() {
    type.dispose();
    amount.dispose();
    note.dispose();
    typeFocus.dispose();
  }
}

class _OtherExpensesFormState extends ConsumerState<OtherExpensesForm>
    with WidgetsBindingObserver, SessionDraftMixin<OtherExpensesForm> {
  @override
  String get sessionDraftKey =>
      'expenses/${widget.pond.id}/${widget.pond.data['current_crop_id'] ?? widget.pond.stockingDate}/${widget.initialDate}';
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<DateTime>('date', () => date, (value) => date = value),
    SessionDraftValue<Map<String, List<Map<String, Object?>>>>(
      'entries',
      () => <String, List<Map<String, Object?>>>{
        for (final entry in drafts.entries)
          if (entry.value.any(
            (row) => row.editing && (row.original != null || row.hasContent),
          ))
            entry.key: [
              for (final row in entry.value)
                if (row.editing && (row.original != null || row.hasContent))
                  <String, Object?>{
                    'id': row.id,
                    'original': row.original,
                    'type': row.type.text,
                    'amount': row.amount.text,
                    'note': row.note.text,
                    'manual': row.manual,
                    'editing': row.editing,
                  },
            ],
      },
      (value) {
        clearDrafts();
        for (final entry in value.entries) {
          final restored = loaded!.rows
              .where((row) => row['expense_date'] == entry.key)
              .map(_ExpenseDraft.new)
              .toList();
          for (final data in entry.value) {
            final row = _ExpenseDraft(
              data['original'] as Map<String, dynamic>?,
              data['id'] as String,
            );
            row.type.text = data['type'] as String;
            row.amount.text = data['amount'] as String;
            row.note.text = data['note'] as String;
            row.manual = data['manual'] == true;
            row.editing = data['editing'] == true;
            final replaced = restored.where((old) => old.id == row.id).toList();
            for (final old in replaced) {
              old.dispose();
            }
            restored.removeWhere((old) => old.id == row.id);
            restored.add(row);
          }
          drafts[entry.key] = restored;
        }
        prepareDate();
      },
    ),
  ];
  @override
  bool get sessionDraftReady => !loading && loaded != null;
  @override
  bool get sessionDraftPending => hasDraft;
  @override
  void restoreSessionDraftContext(Map<String, Object?> values) {
    date = values['date'] as DateTime? ?? date;
  }

  final form = GlobalKey<FormState>();
  final scroll = ScrollController();
  final drafts = <String, List<_ExpenseDraft>>{};
  OtherExpenseContext? loaded;
  late DateTime date;
  bool loading = true, busy = false;
  String? error;
  int request = 0;
  DateTime get today {
    final india = (widget.now?.call() ?? DateTime.now()).toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    return DateTime(india.year, india.month, india.day);
  }

  List<_ExpenseDraft> get rows => drafts[seedDate(date)] ?? const [];
  bool get pending => rows.any((row) => row.editing);
  bool get hasDraft => drafts.values
      .expand((rows) => rows)
      .any((row) => row.editing && (row.original != null || row.hasContent));

  @override
  void initState() {
    super.initState();
    date = DateUtils.dateOnly(widget.initialDate ?? today);
    initializeSessionDraft(ref.read(sessionDraftStoreProvider));
    WidgetsBinding.instance.addObserver(this);
    unawaited(load());
  }

  @override
  void didUpdateWidget(covariant OtherExpensesForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pond.id != widget.pond.id ||
        oldWidget.pond.stockingDate != widget.pond.stockingDate ||
        oldWidget.pond.data['current_crop_id'] !=
            widget.pond.data['current_crop_id']) {
      saveSessionDraft();
      clearDrafts();
      loaded = null;
      busy = false;
      date = DateUtils.dateOnly(widget.initialDate ?? today);
      loading = true;
      initializeSessionDraft(ref.read(sessionDraftStoreProvider));
      unawaited(load());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy && !loading && !hasDraft) {
      unawaited(load());
    }
  }

  void clearDrafts() {
    for (final row in drafts.values.expand((rows) => rows)) {
      row.dispose();
    }
    drafts.clear();
  }

  @override
  void dispose() {
    ++request;
    WidgetsBinding.instance.removeObserver(this);
    clearDrafts();
    scroll.dispose();
    super.dispose();
  }

  void prepareDate() {
    drafts.putIfAbsent(seedDate(date), () {
      final saved = loaded!.rows
          .where((row) => row['expense_date'] == seedDate(date))
          .map(_ExpenseDraft.new)
          .toList();
      return saved.isEmpty ? [_ExpenseDraft()] : saved;
    });
  }

  Future<void> load() async {
    final token = ++request;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final context = await ref
          .read(otherExpensesRepositoryProvider)
          .load(widget.pond);
      if (!mounted || token != request) return;
      clearDrafts();
      loaded = context;
      if (date.isBefore(context.firstDate)) date = context.firstDate;
      if (date.isAfter(today)) date = today;
      prepareDate();
      setState(() {
        loading = false;
        loadedSessionDraft();
      });
    } catch (e) {
      if (mounted && token == request) {
        setState(() {
          loading = false;
          error = '$e';
        });
      }
    }
  }

  Future<void> chooseDate() async {
    if (loaded == null || loaded!.firstDate.isAfter(today)) return;
    final next = await showDialog<DateTime>(
      context: context,
      builder: (_) => SavedRecordDatePickerDialog(
        initialDate: date,
        firstDate: loaded!.firstDate,
        lastDate: today,
        currentDate: today,
        dates: AsyncData(
          loaded!.rows
              .map((row) => DateTime.parse(row['expense_date'] as String))
              .toList(),
        ),
        recordLabel: 'Expense records',
        keyPrefix: 'expense',
        onRetry: () {},
      ),
    );
    if (next == null || !mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      date = next;
      error = null;
      prepareDate();
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void invalidate() {
    refreshQuickRecords(ref, widget.pond.id);
    ref.invalidate(pondExpensesProvider(widget.pond.id));
    ref.invalidate(reportsRepositoryProvider);
  }

  Future<void> save() async {
    if (busy || loaded == null || rows.isEmpty) return;
    if (!pending) {
      setState(() {
        for (final row in rows) {
          row.editing = true;
        }
      });
      return;
    }
    if (!form.currentState!.validate()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final consumption = ref.read(storeConsumptionRevisionProvider.notifier);
    final token = request;
    final changed = rows.where((row) => row.editing).toList();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final submittedDate = seedDate(date);
      final submittedEntries =
          (sessionDraftValues['entries']
              as Map<String, List<Map<String, Object?>>>)[submittedDate];
      final saved = await submitSessionDraft(
        () => ref
            .read(otherExpensesRepositoryProvider)
            .save(
              pond: widget.pond,
              cycleId: loaded!.cycleId,
              date: date,
              entries: changed
                  .map(
                    (row) => <String, dynamic>{
                      'id': row.id,
                      'type': row.type.text.trim(),
                      'amount': double.parse(row.amount.text.trim()),
                      'note': row.note.text.trim(),
                      'revision': row.original?['updated_at'],
                    },
                  )
                  .toList(),
            ),
        retain: (snapshot) {
          final entries = Map<String, List<Map<String, Object?>>>.of(
            snapshot.values['entries']
                as Map<String, List<Map<String, Object?>>>,
          );
          if (draftValuesEqual(entries[submittedDate], submittedEntries)) {
            entries.remove(submittedDate);
          }
          return SessionDraftSnapshot(
            text: snapshot.text,
            values: {...snapshot.values, 'entries': entries},
          );
        },
      );
      consumption.changed();
      if (!mounted) return;
      if (token != request) return;
      for (final row in changed) {
        final result = saved.firstWhere((entry) => entry['id'] == row.id);
        loaded!.rows.removeWhere((entry) => entry['id'] == row.id);
        loaded!.rows.add(result);
        row.original = result;
        row.editing = false;
        row.type.text = result['daily_input_type'] as String;
        row.amount.text = (result['amount'] as num).toStringAsFixed(2);
        row.note.text = result['description'] as String? ?? '';
      }
      invalidate();
      setState(() => busy = false);
      clearSessionDraft(keepOtherDrafts: hasDraft);
      widget.onSaved?.call();
    } catch (e) {
      if (mounted && token == request) {
        setState(() {
          busy = false;
          error = '$e';
        });
      }
    }
  }

  Future<void> remove(_ExpenseDraft row) async {
    if (busy) return;
    final token = request;
    if (row.original != null) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Delete expense?'),
          content: Text(
            '${row.type.text} · ₹${row.amount.text}\nThis removes the saved expense from this pond cycle.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              key: const ValueKey('confirm-delete-expense'),
              onPressed: () => Navigator.pop(context, true),
              style: TextButton.styleFrom(foregroundColor: AquaColors.danger),
              child: const Text('Delete expense'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted || token != request) return;
      setState(() {
        busy = true;
        error = null;
      });
      final consumption = ref.read(storeConsumptionRevisionProvider.notifier);
      try {
        await ref
            .read(otherExpensesRepositoryProvider)
            .delete(widget.pond, loaded!.cycleId, row.original!);
        consumption.changed();
        if (!mounted || token != request) return;
        loaded!.rows.removeWhere((entry) => entry['id'] == row.id);
        invalidate();
      } catch (e) {
        if (mounted && token == request) {
          setState(() {
            busy = false;
            error = '$e';
          });
        }
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      rows.remove(row);
      busy = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => row.dispose());
  }

  void add() {
    final row = _ExpenseDraft();
    setState(() {
      rows.add(row);
      error = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) {
        scroll.animateTo(
          scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  InputDecoration decoration(String hint) => RecordFormDesign.input.copyWith(
    hintText: hint,
    hintStyle: RecordFormDesign.value.copyWith(
      fontSize: 13,
      color: AquaColors.muted,
    ),
    errorMaxLines: 3,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: AquaColors.line),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: AquaColors.line),
    ),
  );
  Widget label(String title, {bool optional = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(text: title),
          if (optional)
            const TextSpan(
              text: ' (optional)',
              style: TextStyle(fontSize: 12, color: AquaColors.muted),
            )
          else
            const TextSpan(
              text: ' *',
              style: TextStyle(color: AquaColors.danger),
            ),
        ],
      ),
      style: RecordFormDesign.label.copyWith(fontSize: 13),
    ),
  );

  Widget card(_ExpenseDraft row, int index) {
    final enabled = row.editing && !busy;
    return Container(
      key: ValueKey('expense-card-${row.id}'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          color: row.original != null && !row.editing
              ? const Color(0xFFC9D9DC)
              : const Color(0xFF6B9CA7),
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Expense ${index + 1}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AquaColors.brand,
                  ),
                ),
              ),
              Text(
                row.original == null
                    ? 'New'
                    : row.editing
                    ? 'Editing'
                    : 'Saved',
                style: TextStyle(
                  fontSize: 12,
                  color: row.original != null && !row.editing
                      ? AquaColors.success
                      : AquaColors.muted,
                ),
              ),
              PopupMenuButton<String>(
                key: ValueKey('expense-menu-${row.id}'),
                enabled: !busy,
                tooltip: 'Options for expense ${index + 1}',
                onSelected: (action) {
                  if (action == 'delete') {
                    unawaited(remove(row));
                  } else {
                    setState(() => row.editing = true);
                  }
                },
                itemBuilder: (_) => [
                  if (row.original != null && !row.editing)
                    const PopupMenuItem(
                      value: 'edit',
                      child: Text('Edit expense'),
                    ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      'Delete expense',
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
          const Divider(height: 1, color: Color(0xFFE2EBEC)),
          const SizedBox(height: 12),
          label('Expense Type'),
          if (row.manual)
            TextFormField(
              key: ValueKey('expense-type-${row.id}'),
              controller: row.type,
              focusNode: row.typeFocus,
              readOnly: !enabled,
              maxLength: 80,
              style: RecordFormDesign.value.copyWith(fontSize: 13),
              decoration: decoration('Enter expense type').copyWith(
                counterText: '',
                suffixIcon: enabled
                    ? IconButton(
                        tooltip: 'Choose from expense types',
                        onPressed: () => setState(() {
                          row.manual = false;
                          row.type.clear();
                        }),
                        icon: const Icon(Icons.close, size: 18),
                      )
                    : null,
              ),
              validator: (_) =>
                  !row.editing ||
                      row.type.text.trim().isNotEmpty &&
                          row.type.text.trim() != 'Enter Manually'
                  ? null
                  : 'Enter an expense type.',
            )
          else
            AquaDropdownFormField<String>(
              key: ValueKey('expense-select-${row.id}'),
              initialValue: row.type.text.isEmpty ? null : row.type.text,
              style: RecordFormDesign.value.copyWith(fontSize: 13),
              decoration: decoration('Choose type'),
              selectedItemBuilder: (_) => [
                for (final type in [...otherExpenseTypes, 'Enter Manually'])
                  Text(type, overflow: TextOverflow.ellipsis),
              ],
              items: [
                for (final type in otherExpenseTypes)
                  DropdownMenuItem(value: type, child: Text(type)),
                const DropdownMenuItem(
                  value: '__manual__',
                  child: Text('Enter Manually'),
                ),
              ],
              onChanged: enabled
                  ? (value) {
                      setState(() {
                        if (value == '__manual__') {
                          row.manual = true;
                          row.type.clear();
                        } else {
                          row.type.text = value ?? '';
                        }
                      });
                      if (value == '__manual__') {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) row.typeFocus.requestFocus();
                        });
                      }
                    }
                  : null,
              validator: (_) => !row.editing || row.type.text.isNotEmpty
                  ? null
                  : 'Choose an expense type.',
            ),
          const SizedBox(height: 12),
          label('Amount'),
          TextFormField(
            key: ValueKey('expense-amount-${row.id}'),
            controller: row.amount,
            readOnly: !enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: RecordFormDesign.value.copyWith(fontSize: 13),
            decoration: decoration('0.00').copyWith(
              prefixIcon: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Text(
                  '₹',
                  style: TextStyle(fontSize: 13, color: AquaColors.muted),
                ),
              ),
              prefixIconConstraints: const BoxConstraints.tightFor(
                width: 34,
                height: 40,
              ),
            ),
            validator: (_) {
              if (!row.editing) return null;
              final raw = row.amount.text.trim(),
                  amount = double.tryParse(row.amount.text.trim());
              return !RegExp(
                        r'^(?:0|[1-9]\d{0,8})(?:\.\d{1,2})?$',
                      ).hasMatch(raw) ||
                      amount == null ||
                      amount <= 0 ||
                      amount > 999999999.99
                  ? 'Enter an amount above ₹0, with up to 2 decimals.'
                  : null;
            },
          ),
          const SizedBox(height: 12),
          label('Note', optional: true),
          TextFormField(
            key: ValueKey('expense-note-${row.id}'),
            controller: row.note,
            readOnly: !enabled,
            maxLength: 300,
            minLines: 1,
            maxLines: 3,
            style: RecordFormDesign.value.copyWith(fontSize: 13),
            decoration: decoration(
              'Add a short note',
            ).copyWith(counterText: ''),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (loaded == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                (error ?? 'Could not load expenses.').replaceFirst(
                  'FormatException: ',
                  '',
                ),
                textAlign: TextAlign.center,
              ),
              TextButton(
                onPressed: load,
                child: const Text('Retry loading expenses'),
              ),
            ],
          ),
        ),
      );
    }
    return Theme(
      data: RecordFormDesign.theme(Theme.of(context)),
      child: ColoredBox(
        color: const Color(0xFFF7FAFA),
        child: Column(
          children: [
            Expanded(
              child: Form(
                key: form,
                child: ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
                  children: [
                    label('Date'),
                    OutlinedButton(
                      key: const ValueKey('other-expenses-date'),
                      onPressed: busy ? null : chooseDate,
                      style: RecordFormDesign.outlined.copyWith(
                        side: const WidgetStatePropertyAll(
                          BorderSide(color: AquaColors.line),
                        ),
                      ),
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
                    const SizedBox(height: 16),
                    for (final (index, row) in rows.indexed) card(row, index),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        key: const ValueKey('add-other-expense'),
                        onPressed: busy ? null : add,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Add Other Expense'),
                      ),
                    ),
                    if (!pending && rows.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'Expenses saved for this date',
                          style: TextStyle(
                            color: AquaColors.success,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    if (error != null) ...[
                      QuickError(error!),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () async {
                                final yes =
                                    !hasDraft ||
                                    await showDialog<bool>(
                                          context: context,
                                          builder: (context) => AlertDialog(
                                            title: const Text(
                                              'Reload expenses?',
                                            ),
                                            content: const Text(
                                              'This discards unsaved changes for this pond.',
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () => Navigator.pop(
                                                  context,
                                                  false,
                                                ),
                                                child: const Text('Cancel'),
                                              ),
                                              TextButton(
                                                onPressed: () => Navigator.pop(
                                                  context,
                                                  true,
                                                ),
                                                child: const Text('Reload'),
                                              ),
                                            ],
                                          ),
                                        ) ==
                                        true;
                                if (yes && mounted) await load();
                              },
                        child: const Text('Reload saved expenses'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AquaColors.line)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('save-other-expenses'),
                    onPressed: busy || rows.isEmpty ? null : save,
                    style: RecordFormDesign.save,
                    child: Text(
                      busy
                          ? 'Saving…'
                          : pending
                          ? 'Save expenses'
                          : 'Edit expenses',
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
