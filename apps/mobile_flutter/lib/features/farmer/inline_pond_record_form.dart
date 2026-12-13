import '../../core/widgets/session_draft.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../app/theme.dart';
import '../../core/widgets/aqua_dropdown.dart';
import '../../core/widgets/daily_record_date_picker.dart';
import '../../core/data/daily_record_repository.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/data/quick_input_repository.dart';
import '../../core/data/seed_repository.dart';
import '../../core/domain/pond_record_entry.dart';
import '../../core/domain/store_purchase_availability.dart';
import '../../core/domain/store_product_name.dart';
import 'quick_input_screen.dart';
import 'record_form_design.dart';
import 'record_form_focus.dart';
import 'compact_record_controls.dart';
import 'inventory_screen.dart';
import 'empty_store_product_notice.dart';

class InlinePondRecordForm extends ConsumerStatefulWidget {
  const InlinePondRecordForm({
    super.key,
    required this.pond,
    required this.feed,
    this.now,
    this.initialDate,
    this.onSaved,
    this.onCancel,
  });
  final QuickPond pond;
  final bool feed;
  final DateTime Function()? now;
  final DateTime? initialDate;
  final VoidCallback? onSaved, onCancel;
  @override
  ConsumerState<InlinePondRecordForm> createState() =>
      _InlinePondRecordFormState();
}

class _EntryDraft {
  _EntryDraft(this.id, this.date, {this.session, this.original})
    : name = TextEditingController(text: original?.name ?? ''),
      quantity = TextEditingController(
        text: original?.quantity == null
            ? ''
            : inventoryNumber(original!.quantity!),
      ),
      inventoryId = original?.inventoryProductId,
      feedProductId = original?.feedProductId,
      unit = original?.unit ?? '';
  final String id;
  final int? session;
  final GlobalKey anchor = GlobalKey();
  final FocusNode quantityFocus = FocusNode();
  final FocusNode productFocus = FocusNode();
  final TextEditingController name, quantity;
  DateTime date;
  PondRecordEntry? original;
  bool touched = false;
  bool emptyStoreAttempted = false;
  String? inventoryId, feedProductId, error;
  String unit;
  PondRecordEntry get value => PondRecordEntry(
    id: id,
    date: date,
    name: name.text.trim(),
    quantity: double.tryParse(quantity.text.trim()),
    session: session,
    inventoryProductId: inventoryId,
    feedProductId: feedProductId,
    unit: unit,
    expectedRevision: original?.revision,
    sessionLabel: original?.sessionLabel,
  );
  bool get dirty {
    final saved = original, entry = value;
    return saved == null ||
        saved.name != entry.name ||
        saved.quantity != entry.quantity ||
        saved.inventoryProductId != entry.inventoryProductId ||
        !DateUtils.isSameDay(saved.date, date) ||
        saved.feedProductId != feedProductId;
  }

  void dispose() {
    name.dispose();
    quantity.dispose();
    quantityFocus.dispose();
    productFocus.dispose();
  }
}

class _InlinePondRecordFormState extends ConsumerState<InlinePondRecordForm>
    with WidgetsBindingObserver, SessionDraftMixin<InlinePondRecordForm> {
  @override
  String get sessionDraftKey =>
      'records/${widget.pond.id}/${widget.pond.data['current_crop_id'] ?? widget.pond.stockingDate}/${widget.feed}/${widget.initialDate}';
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<DateTime>('date', () => date, (value) => date = value),
    SessionDraftValue<bool>(
      'editing',
      () => editing,
      (value) => editing = value,
    ),
    SessionDraftValue<DateTime?>(
      'editDate',
      () => editDate,
      (value) => editDate = value,
    ),
    SessionDraftValue<List<Map<String, Object?>>>(
      'entryRows',
      () => [
        for (final row in rows)
          <String, Object?>{
            'id': row.id,
            'date': row.date,
            'session': row.session,
            'original': row.original,
            'name': row.name.text,
            'quantity': row.quantity.text,
            'inventoryId': row.inventoryId,
            'feedProductId': row.feedProductId,
            'unit': row.unit,
            'touched': row.touched,
            'emptyStoreAttempted': row.emptyStoreAttempted,
          },
      ],
      (value) {
        for (final row in rows) {
          row.dispose();
        }
        rows.clear();
        for (final data in value) {
          final row = _EntryDraft(
            data['id'] as String,
            data['date'] as DateTime,
            session: data['session'] as int?,
            original: data['original'] as PondRecordEntry?,
          );
          row.name.text = data['name'] as String;
          row.quantity.text = data['quantity'] as String;
          row.inventoryId = data['inventoryId'] as String?;
          row.feedProductId = data['feedProductId'] as String?;
          row.unit = data['unit'] as String;
          row.touched = data['touched'] == true;
          row.emptyStoreAttempted = data['emptyStoreAttempted'] == true;
          rows.add(row);
        }
      },
    ),
  ];
  @override
  bool get sessionDraftReady => !loading && !loadFailed;
  @override
  bool get sessionDraftPending => hasChanges;
  @override
  void restoreSessionDraftContext(Map<String, Object?> values) {
    date = values['date'] as DateTime? ?? date;
  }

  final rows = <_EntryDraft>[];
  final scroll = ScrollController();
  late DateTime date, farmDay;
  bool loading = true, busy = false, editing = false, loadFailed = false;
  bool _revealSavedActions = false;
  bool _savedActionRevealScheduled = false;
  bool _scrollingToSavedActions = false;
  bool _openingStore = false;
  String? error;
  PondRecordEntry? lastFeed;
  int request = 0;
  Timer? dayTimer;
  DateTime? editDate;
  String get title => widget.feed ? 'Feed' : 'Treatment';
  bool get fromHistory => widget.initialDate != null;
  bool get hasDrafts => rows.any((row) => row.original == null);
  bool get hasChanges => rows.any(
    (row) => row.original == null
        ? row.touched || row.quantity.text.isNotEmpty
        : row.dirty,
  );
  bool get locked => !editing && !hasDrafts;

  void _scheduleSavedActionReveal() {
    if (!mounted ||
        !_revealSavedActions ||
        !locked ||
        loading ||
        busy ||
        _savedActionRevealScheduled ||
        _scrollingToSavedActions) {
      return;
    }
    _savedActionRevealScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _savedActionRevealScheduled = false;
      if (!mounted ||
          !_revealSavedActions ||
          !locked ||
          loading ||
          busy ||
          !scroll.hasClients ||
          !scroll.position.hasContentDimensions) {
        return;
      }
      final bottom = scroll.position.maxScrollExtent;
      if ((bottom - scroll.offset).abs() <= 1) return;
      _scrollingToSavedActions = true;
      try {
        await scroll.animateTo(
          bottom,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      } finally {
        _scrollingToSavedActions = false;
      }
      // Lazy rows and the closing keyboard can change the final extent while
      // scrolling. Follow the new bottom until the Add action is fully visible.
      _scheduleSavedActionReveal();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  DateTime get today {
    final now = (widget.now?.call() ?? DateTime.now()).toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    farmDay = today;
    date = widget.initialDate ?? farmDay;
    initializeSessionDraft(ref.read(sessionDraftStoreProvider));
    _scheduleDayCheck();
    unawaited(load());
  }

  @override
  void didUpdateWidget(covariant InlinePondRecordForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pond.id != widget.pond.id ||
        oldWidget.feed != widget.feed ||
        oldWidget.initialDate != widget.initialDate ||
        oldWidget.pond.data['current_crop_id'] !=
            widget.pond.data['current_crop_id']) {
      saveSessionDraft();
      farmDay = today;
      date = widget.initialDate ?? today;
      editing = false;
      lastFeed = null;
      loading = true;
      initializeSessionDraft(ref.read(sessionDraftStoreProvider));
      unawaited(load());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkDay();
      _scheduleDayCheck();
    }
  }

  void _scheduleDayCheck() {
    dayTimer?.cancel();
    final now = (widget.now?.call() ?? DateTime.now()).toUtc();
    final india = now.add(const Duration(hours: 5, minutes: 30));
    final midnight = DateTime.utc(
      india.year,
      india.month,
      india.day + 1,
    ).subtract(const Duration(hours: 5, minutes: 30));
    dayTimer = Timer(midnight.difference(now), () {
      if (mounted) {
        _checkDay();
        _scheduleDayCheck();
      }
    });
  }

  void _checkDay() {
    final day = today;
    if (DateUtils.isSameDay(day, farmDay)) return;
    final followedToday = DateUtils.isSameDay(date, farmDay);
    farmDay = day;
    // Keep an unfinished entry on its actual date across midnight.
    if (!fromHistory && followedToday && !hasChanges && !busy) {
      date = day;
      unawaited(load());
    }
  }

  @override
  void dispose() {
    ++request;
    WidgetsBinding.instance.removeObserver(this);
    dayTimer?.cancel();
    for (final row in rows) {
      row.dispose();
    }
    scroll.dispose();
    super.dispose();
  }

  Future<void> load() async {
    _revealSavedActions = false;
    final version = ++request;
    setState(() {
      loading = true;
      loadFailed = false;
      error = null;
    });
    try {
      final repo = ref.read(inventoryRepositoryProvider);
      final List<PondRecordEntry> values;
      if (fromHistory) {
        final savedRows = await ref
            .read(dailyRecordRepositoryProvider)
            .recordsForDate(
              widget.pond,
              widget.feed ? DailyRecordKind.feed : DailyRecordKind.treatment,
              date,
            );
        savedRows.sort(
          (a, b) => PondRecordEntry.compareDailyRows(a, b, feed: widget.feed),
        );
        values = savedRows
            .map(
              (row) => PondRecordEntry.fromDailyRecord(row, feed: widget.feed),
            )
            .toList();
      } else {
        values = await repo.recordEntries(
          widget.pond,
          feed: widget.feed,
          date: date,
        );
      }
      final choice = widget.feed
          ? await repo.lastFeedChoice(widget.pond)
          : null;
      if (!mounted || version != request) return;
      setState(() {
        for (final row in rows) {
          row.dispose();
        }
        rows.clear();
        rows.addAll(
          values
              .where(
                (entry) => widget.feed || DateUtils.isSameDay(entry.date, date),
              )
              .map(
                (entry) => _EntryDraft(
                  entry.id,
                  entry.date,
                  session: entry.session,
                  original: entry,
                ),
              ),
        );
        lastFeed = choice;
        if (rows.isEmpty) {
          rows.add(widget.feed ? _newFeedDraft() : _newTreatmentDraft());
        }
        editing = false;
        editDate = null;
        loading = false;
        loadedSessionDraft();
      });
    } catch (e) {
      if (mounted && version == request) {
        setState(() {
          error = _message(e);
          loading = false;
          loadFailed = true;
        });
      }
    }
  }

  String _message(Object e) => switch (e) {
    FormatException() => e.message,
    PostgrestException() => e.message,
    _ =>
      'Could not load or save these entries. Check your connection and try again.',
  };
  Future<void> _chooseDate() async {
    _revealSavedActions = false;
    final first = widget.pond.recordFirstDate(preparation: !widget.feed)!;
    if (first.isAfter(today)) return;
    FocusScope.of(context).unfocus();
    final current = date;
    final chosen = await showDailyRecordDatePicker(
      context: context,
      pond: widget.pond,
      kind: widget.feed ? DailyRecordKind.feed : DailyRecordKind.treatment,
      initialDate: current.isBefore(first)
          ? first
          : current.isAfter(today)
          ? today
          : current,
      firstDate: first,
      lastDate: today,
      currentDate: today,
    );
    if (chosen == null || !mounted || busy) return;
    if (DateUtils.isSameDay(chosen, date)) return;
    if (!widget.feed && editing) {
      setState(() {
        date = chosen;
        for (final item in rows) {
          item.date = chosen;
          item.error = null;
        }
      });
      return;
    }
    if (hasChanges) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            widget.feed ? 'Change feeding date?' : 'Change treatment date?',
          ),
          content: const Text('Your unsaved changes will be discarded.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Change date'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    final previous = date;
    setState(() {
      date = chosen;
      error = null;
      for (final item in rows.where(
        (item) =>
            item.original == null && DateUtils.isSameDay(item.date, previous),
      )) {
        item.date = chosen;
      }
    });
    await load();
  }

  int get nextFeedNumber =>
      rows.fold<int>(
        0,
        (max, row) => (row.session ?? 0) > max ? row.session! : max,
      ) +
      1;

  _EntryDraft _newFeedDraft() {
    final row = _EntryDraft(const Uuid().v4(), date, session: nextFeedNumber);
    if (lastFeed?.fromStore == true) {
      row.inventoryId = lastFeed!.inventoryProductId;
      row.feedProductId = lastFeed!.feedProductId;
      row.name.text = lastFeed!.name;
    }
    row.unit = 'kg';
    return row;
  }

  _EntryDraft _newTreatmentDraft() => _EntryDraft(const Uuid().v4(), date);

  void add() {
    if (busy || loading || loadFailed) return;
    _revealSavedActions = false;
    final row = widget.feed ? _newFeedDraft() : _newTreatmentDraft();
    setState(() {
      rows.add(row);
      error = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (row.anchor.currentContext != null) {
        Scrollable.ensureVisible(
          row.anchor.currentContext!,
          alignment: 1,
          duration: const Duration(milliseconds: 180),
        );
      }
      if (widget.feed && row.name.text.isNotEmpty) {
        row.quantityFocus.requestFocus();
      } else {
        row.productFocus.requestFocus();
      }
    });
  }

  Future<void> reloadSaved() async {
    if (hasChanges) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Reload saved entries?'),
          content: const Text('Your unsaved changes will be discarded.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Reload'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    await load();
  }

  void beginEdit() {
    _revealSavedActions = false;
    setState(() {
      editing = true;
      editDate = date;
      error = null;
    });
  }

  void cancel() {
    if (widget.onCancel != null) {
      widget.onCancel!();
      return;
    }
    _revealSavedActions = false;
    FocusScope.of(context).unfocus();
    setState(() {
      final saved = rows
          .map((row) => row.original)
          .whereType<PondRecordEntry>()
          .toList();
      for (final row in rows) {
        row.dispose();
      }
      rows.clear();
      rows.addAll(
        saved.map(
          (entry) => _EntryDraft(
            entry.id,
            entry.date,
            session: entry.session,
            original: entry,
          ),
        ),
      );
      if (editing && editDate != null) date = editDate!;
      if (rows.isEmpty) {
        rows.add(widget.feed ? _newFeedDraft() : _newTreatmentDraft());
      }
      editing = false;
      error = null;
    });
  }

  Future<void> delete(_EntryDraft row) async {
    final entry = row.original;
    if (entry == null || busy || !locked) return;
    final label = widget.feed
        ? 'Feed ${row.session}'
        : 'Treatment ${rows.indexOf(row) + 1}';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete $label?'),
        content: Text(
          '${entry.displayName} — ${entry.quantity == null ? 'unspecified quantity' : inventoryNumber(entry.quantity!)}${entry.unit.isEmpty ? '' : ' ${entry.unit}'} will be removed.${entry.fromStore ? ' Its quantity will be returned to Store.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const ValueKey('confirm-delete-record'),
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: AquaColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || busy) return;
    final version = request;
    final consumption = ref.read(storeConsumptionRevisionProvider.notifier);
    final pond = widget.pond;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(inventoryRepositoryProvider)
          .deleteRecordEntry(pond, entry, feed: widget.feed);
      consumption.changed();
      if (!mounted || version != request) return;
      ref.invalidate(inventoryStockProvider(pond.farmId));
      ref.invalidate(inventoryPondUsageProvider(pond.farmId));
      ref.invalidate(inventoryCropUsageProvider);
      ref.invalidate(storeCropReportProvider);
      ref.invalidate(storeBatchUsageProvider);
      refreshQuickRecords(ref, pond.id, refreshPondList: false);
      await load();
    } catch (e) {
      if (mounted && version == request) setState(() => error = _message(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    _revealSavedActions = false;
    final consumption = ref.read(storeConsumptionRevisionProvider.notifier);
    final saveRequest = request;
    final savePond = widget.pond;
    final savedDate = date;
    final pending = rows.where((row) => row.dirty).toList();
    if (pending.isEmpty) return;
    final stockState = ref.read(inventoryStockProvider(widget.pond.farmId));
    final stock = stockState.value ?? <InventoryItem>[];
    _EntryDraft? invalid;
    for (final row in pending) {
      row.error = null;
      try {
        if (stockState.isLoading || stockState.hasError) {
          throw const FormatException(
            'Could not verify Store stock. Wait for it to load or retry.',
          );
        }
        if (!stock.any(
          (item) =>
              item.id == row.inventoryId &&
              (widget.feed ? item.category == 'Feed' : item.category != 'Feed'),
        )) {
          throw const FormatException(
            'Select a product from this farm’s Store.',
          );
        }
        row.value.validate(
          widget.pond.recordFirstDate(preparation: !widget.feed)!,
          today,
          feed: widget.feed,
        );
        final selected = stock.firstWhere((item) => item.id == row.inventoryId);
        if (!_purchaseDatesReady(row)) {
          throw const FormatException(
            'Could not verify Store purchase dates. Wait for them to load or retry.',
          );
        }
        final dateMessage = _purchaseDateMessage(row, selected);
        if (dateMessage != null) throw FormatException(dateMessage);
        if (!selected.available.isFinite ||
            selected.available < 0 ||
            row.value.quantity! > _availableQuantity(row, selected)) {
          throw const FormatException(
            'Not enough stock. Reduce the quantity or add stock first.',
          );
        }
      } on FormatException catch (e) {
        row.error = e.message;
        invalid ??= row;
      }
    }
    if (invalid != null) {
      setState(() {});
      final row = invalid;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (row.anchor.currentContext != null) {
          Scrollable.ensureVisible(
            row.anchor.currentContext!,
            alignment: .5,
            duration: const Duration(milliseconds: 150),
          );
        }
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final saved = await submitSessionDraft(
        () => ref
            .read(inventoryRepositoryProvider)
            .saveRecordEntries(
              savePond,
              pending.map((row) => row.value).toList(),
              feed: widget.feed,
            ),
      );
      consumption.changed();
      if (!mounted || saveRequest != request) return;
      setState(() {
        for (final entry in saved) {
          final row = rows.where((row) => row.id == entry.id).firstOrNull;
          if (row == null) continue;
          row.original = entry;
          row.date = entry.date;
          row.name.text = entry.name;
          row.quantity.text = entry.quantity == null
              ? ''
              : inventoryNumber(entry.quantity!);
          row.feedProductId = entry.feedProductId;
          row.inventoryId = entry.inventoryProductId;
          row.unit = entry.unit;
        }
        if (widget.feed) {
          lastFeed = rows.where((row) => pending.contains(row)).last.original;
        }
        editing = false;
      });
      ref.invalidate(inventoryStockProvider(widget.pond.farmId));
      ref.invalidate(inventoryPondUsageProvider(widget.pond.farmId));
      ref.invalidate(inventoryCropUsageProvider);
      ref.invalidate(storeCropReportProvider);
      ref.invalidate(storeBatchUsageProvider);
      if (fromHistory) {
        ref.read(dailyRecordRepositoryProvider).invalidatePond(widget.pond.id);
        clearSessionDraft();
        widget.onSaved?.call();
        return;
      }
      refreshQuickRecords(ref, widget.pond.id, refreshPondList: false);
      // Reload the selected treatment day after a save, including date corrections.
      clearSessionDraft();
      if (!widget.feed) await load();
      if (mounted &&
          !loading &&
          !loadFailed &&
          widget.pond.id == savePond.id &&
          DateUtils.isSameDay(date, savedDate)) {
        _revealSavedActions = true;
      }
    } catch (e) {
      if (mounted && saveRequest == request) {
        setState(() => error = _message(e));
        ref.invalidate(inventoryStockProvider(savePond.farmId));
        ref.invalidate(storeStockHistoryProvider(savePond.farmId));
      }
    } finally {
      if (mounted) setState(() => busy = false);
      _scheduleSavedActionReveal();
    }
  }

  InputDecoration _compactInput(String hint) =>
      CompactRecordControls.input(hint);

  Widget _compactLabel(String label, Widget field, {bool required = false}) =>
      CompactRecordLabel(label, field, required: required);

  Future<void> _openStore({String? category}) async {
    if (busy || _openingStore) return;
    final pond = widget.pond;
    _openingStore = true;
    FocusScope.of(context).unfocus();
    try {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => category == null
              ? InventoryScreen(initialFarmId: pond.farmId)
              : InventoryManageItemScreen(
                  farm: FarmChoice(pond.farmId, pond.farmName),
                  initialCategory: category,
                ),
        ),
      );
    } finally {
      _openingStore = false;
      if (mounted) {
        ref.invalidate(inventoryStockProvider(pond.farmId));
        ref.invalidate(storeStockHistoryProvider(pond.farmId));
      }
    }
  }

  Widget _storeRecordShortcut(_EntryDraft row, String category) {
    const style = TextStyle(
      fontFamily: 'Noto Sans',
      fontSize: 12,
      height: 1.45,
      color: Color(0xFF56686D),
    );
    return Text.rich(
      key: ValueKey('store-record-shortcut-${row.id}'),
      TextSpan(
        text: 'You Can add the product to the Store by tapping ',
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Semantics(
              link: true,
              child: TextButton(
                key: ValueKey('add-store-record-${row.id}'),
                onPressed: () => _openStore(category: category),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF0A6074),
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  minimumSize: const Size(36, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: style.copyWith(
                    color: const Color(0xFF0A6074),
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.underline,
                    decorationColor: const Color(0xFF0A6074),
                  ),
                ),
                // The surrounding WidgetSpan already applies text scaling.
                child: const Text(
                  'Here',
                  textScaler: TextScaler.noScaling,
                  semanticsLabel: 'Add a Store record',
                ),
              ),
            ),
          ),
        ],
      ),
      style: style,
    );
  }

  Widget _emptyStoreNotice(_EntryDraft row) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: EmptyStoreProductNotice(
      key: ValueKey(
        'empty-store-notice-${row.id}-${widget.feed ? 'Feed' : 'Treatment'}',
      ),
      linkKey: ValueKey(
        'empty-add-store-${row.id}-${widget.feed ? 'Feed' : 'Treatment'}',
      ),
      onAdd: busy ? null : () => _openStore(),
    ),
  );

  int? _quantityUnits(double? quantity) {
    if (quantity == null ||
        !quantity.isFinite ||
        quantity < 0 ||
        (quantity * 1000 - (quantity * 1000).round()).abs() > .000001) {
      return null;
    }
    return (quantity * 1000).round();
  }

  bool _needsPurchaseDates(_EntryDraft row) =>
      DateUtils.dateOnly(row.date).isBefore(today);

  bool _purchaseDatesReady(_EntryDraft row) {
    if (!_needsPurchaseDates(row)) return true;
    final history = ref.read(storeStockHistoryProvider(widget.pond.farmId));
    return !history.isLoading && !history.hasError && history.hasValue;
  }

  String? _purchaseDateMessage(_EntryDraft row, InventoryItem item) {
    if (!_needsPurchaseDates(row) || !_purchaseDatesReady(row)) return null;
    return storePurchaseDateMessage(
      ref.read(storeStockHistoryProvider(widget.pond.farmId)).value!,
      productId: item.id,
      productName: item.name,
      consumptionDate: row.date,
    );
  }

  double _availableQuantity(_EntryDraft row, InventoryItem item) {
    // A correction cannot return stock to a day before the product existed.
    if (_purchaseDateMessage(row, item) != null) return 0;
    var available = _quantityUnits(item.available) ?? 0;
    // Corrections return their previous allocations before the pending entries
    // consume stock. Include all pending rows so a shared product cannot be
    // overdrawn by quantities that individually fit its balance.
    for (final other in rows) {
      final current = identical(other, row);
      if (!current && !other.dirty) continue;
      if (other.original?.inventoryProductId == item.id) {
        available += _quantityUnits(other.original?.quantity) ?? 0;
      }
      if (!current && other.value.inventoryProductId == item.id) {
        available -= _quantityUnits(other.value.quantity) ?? 0;
      }
    }
    return (available < 0 ? 0 : available) / 1000;
  }

  bool _isStockError(String? message) {
    final text = message?.trim().toLowerCase() ?? '';
    return (text.contains(' was added to store on ') &&
            text.contains(", but you're trying to consume on ")) ||
        text.startsWith('not enough stock.') ||
        text == 'not enough store stock' ||
        text == 'not enough store stock.' ||
        text.contains(' has no stock available.') ||
        (text.startsWith('only ') &&
            text.contains('is available. enter a smaller quantity.')) ||
        text == 'could not verify store stock. wait for it to load or retry.' ||
        text ==
            'could not verify store purchase dates. wait for them to load or retry.';
  }

  bool _canFulfilQuantity(_EntryDraft row, List<InventoryItem> stock) {
    final selected = stock
        .where(
          (item) =>
              item.id == row.inventoryId &&
              (widget.feed ? item.category == 'Feed' : item.category != 'Feed'),
        )
        .firstOrNull;
    final quantity = double.tryParse(row.quantity.text.trim());
    return selected != null &&
        _purchaseDatesReady(row) &&
        _purchaseDateMessage(row, selected) == null &&
        selected.available.isFinite &&
        selected.available >= 0 &&
        quantity != null &&
        quantity > 0 &&
        quantity <= 999999999 &&
        _quantityUnits(quantity) != null &&
        quantity <= _availableQuantity(row, selected);
  }

  void _clearResolvedStockErrors(List<InventoryItem> stock) {
    final resolved = rows
        .where(
          (row) => _isStockError(row.error) && _canFulfilQuantity(row, stock),
        )
        .toList();
    final clearPageError =
        !loadFailed &&
        _isStockError(error) &&
        rows
            .where((row) => row.dirty)
            .every((row) => _canFulfilQuantity(row, stock));
    if (resolved.isEmpty && !clearPageError) return;
    setState(() {
      for (final row in resolved) {
        row.error = null;
      }
      if (clearPageError) error = null;
    });
  }

  Widget _entryFields(
    _EntryDraft row,
    AsyncValue<List<InventoryItem>> stock,
    bool started,
  ) {
    final editable = !busy && (editing || row.original == null);
    final stockReady = !stock.isLoading && !stock.hasError && stock.hasValue;
    final items =
        (stock.value ?? <InventoryItem>[])
            .where(
              (item) =>
                  (widget.feed
                      ? item.category == 'Feed'
                      : item.category != 'Feed') &&
                  (item.isSelectable ||
                      item.id == row.original?.inventoryProductId),
            )
            .toList()
          ..sort((a, b) {
            final category = widget.feed
                ? 0
                : inventoryCategories
                      .indexOf(a.category)
                      .compareTo(inventoryCategories.indexOf(b.category));
            return category == 0 ? a.name.compareTo(b.name) : category;
          });
    final selected = items
        .where((item) => item.id == row.inventoryId)
        .firstOrNull;
    final saved = row.original != null && !editing;
    final quantity = double.tryParse(row.quantity.text.trim());
    final datesReady = _purchaseDatesReady(row);
    final dateMessage = selected == null
        ? null
        : _purchaseDateMessage(row, selected);
    final available = selected == null
        ? null
        : dateMessage != null
        ? 0.0
        : editable
        ? _availableQuantity(row, selected)
        : selected.available;
    final showStoreShortcut =
        editable &&
        datesReady &&
        dateMessage == null &&
        !stock.isLoading &&
        !stock.hasError &&
        stock.hasValue &&
        ((items.isEmpty && row.inventoryId != null) ||
            (selected != null &&
                selected.available.isFinite &&
                selected.available >= 0 &&
                (available! <= 0 ||
                    (quantity != null &&
                        quantity > 0 &&
                        quantity <= 999999999 &&
                        _quantityUnits(quantity) != null &&
                        quantity > available))));
    return Container(
      key: row.anchor,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: saved ? const Color(0xFFC9D9DC) : const Color(0xFF6B9CA7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            key: ValueKey('entry-heading-${row.id}'),
            constraints: const BoxConstraints(minHeight: 48),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFE2EBEC))),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.feed
                        ? row.original?.sessionLabel == 'Daily balance'
                              ? 'Earlier daily total'
                              : 'Feed ${row.session}'
                        : 'Treatment ${rows.indexOf(row) + 1}',
                    style: CompactRecordControls.label.copyWith(
                      fontSize: 14,
                      color: AquaColors.brand,
                      fontWeight: FontWeight.w600,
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
                          color: AquaColors.success,
                          size: 13,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        row.original == null
                            ? 'New entry'
                            : editing
                            ? 'Editing'
                            : 'Saved',
                        style: RecordFormDesign.value.copyWith(
                          fontSize: 10,
                          color: saved ? AquaColors.success : AquaColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (row.original != null && locked)
                  PopupMenuButton<String>(
                    key: ValueKey('${title.toLowerCase()}-menu-${row.id}'),
                    enabled: !busy,
                    tooltip: widget.feed
                        ? 'Options for Feed ${row.session}'
                        : 'Options for Treatment ${rows.indexOf(row) + 1}',
                    onSelected: (action) {
                      if (action == 'delete') {
                        unawaited(delete(row));
                      } else {
                        beginEdit();
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        key: ValueKey('edit-${title.toLowerCase()}-${row.id}'),
                        value: 'edit',
                        enabled: !loading && !loadFailed && started,
                        child: Text('Edit ${title.toLowerCase()}'),
                      ),
                      PopupMenuItem(
                        key: ValueKey(
                          'delete-${title.toLowerCase()}-${row.id}',
                        ),
                        value: 'delete',
                        child: Text(
                          widget.feed
                              ? 'Delete Feed ${row.session}'
                              : 'Delete treatment',
                          style: const TextStyle(color: AquaColors.danger),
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
          _compactLabel(
            '$title Product',
            AquaDropdownFormField<String>(
              key: ValueKey('product-${row.id}-${row.inventoryId}'),
              focusNode: row.productFocus,
              onEmptyTap: editable && stockReady && items.isEmpty
                  ? () => setState(() => row.emptyStoreAttempted = true)
                  : null,
              initialValue: selected?.id ?? row.original?.inventoryProductId,
              isExpanded: true,
              style: RecordFormDesign.value.copyWith(fontSize: 13),
              decoration: _compactInput(
                'Choose ${title.toLowerCase()} product',
              ),
              hint: Text(
                saved && row.original?.fromStore == false
                    ? row.original!.name
                    : 'Choose ${title.toLowerCase()} product',
                style: RecordFormDesign.value.copyWith(
                  fontSize: 13,
                  color: AquaColors.muted,
                ),
              ),
              icon: const Icon(Icons.keyboard_arrow_down, size: 20),
              items: [
                for (final category in inventoryCategories.where(
                  (category) =>
                      widget.feed ? category == 'Feed' : category != 'Feed',
                )) ...[
                  if (!widget.feed &&
                      items.any((item) => item.category == category))
                    DropdownMenuItem(
                      value: '__category_$category',
                      enabled: false,
                      child: Text(
                        category,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AquaColors.muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  for (final item in items.where(
                    (item) => item.category == category,
                  ))
                    DropdownMenuItem(
                      value: item.id,
                      child: Text(
                        item.variantLabel,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                if (selected == null &&
                    row.inventoryId != null &&
                    row.inventoryId == row.original?.inventoryProductId)
                  DropdownMenuItem(
                    value: row.inventoryId,
                    child: Text(formatStoreProductName(row.name.text)),
                  ),
              ],
              onChanged: !editable
                  ? null
                  : (id) {
                      if (id == null) return;
                      final item = items
                          .where((item) => item.id == id)
                          .firstOrNull;
                      if (item == null) return;
                      setState(() {
                        row.touched = true;
                        row.emptyStoreAttempted = false;
                        if (!widget.feed &&
                            row.unit.isNotEmpty &&
                            row.unit != item.unit) {
                          row.quantity.clear();
                        }
                        row.inventoryId = item.id;
                        row.feedProductId = widget.feed
                            ? item.feedProductId
                            : null;
                        row.name.text = item.name;
                        row.unit = widget.feed ? 'kg' : item.unit;
                        row.error = null;
                      });
                    },
            ),
          ),
          if (selected != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (datesReady)
                    Text(
                      key: ValueKey('store-available-${row.id}'),
                      '${inventoryNumber(available!)} ${selected.unit} available in Store',
                      style: TextStyle(
                        fontSize: 12,
                        color: dateMessage == null
                            ? AquaColors.muted
                            : AquaColors.danger,
                        fontWeight: dateMessage == null
                            ? FontWeight.w400
                            : FontWeight.w600,
                      ),
                    )
                  else if (ref
                      .read(storeStockHistoryProvider(widget.pond.farmId))
                      .hasError)
                    TextButton.icon(
                      key: ValueKey('retry-store-dates-${row.id}'),
                      onPressed: () => ref.invalidate(
                        storeStockHistoryProvider(widget.pond.farmId),
                      ),
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Retry Store purchase dates'),
                    )
                  else
                    const Text(
                      'Checking Store availability…',
                      style: TextStyle(fontSize: 12, color: AquaColors.muted),
                    ),
                  if (dateMessage != null)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        key: ValueKey('store-date-notice-${row.id}'),
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.event_busy_outlined,
                                size: 16,
                                color: AquaColors.danger,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                dateMessage,
                                style: const TextStyle(
                                  fontSize: 12,
                                  height: 1.45,
                                  color: AquaColors.danger,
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
          if (stock.isLoading) const LinearProgressIndicator(minHeight: 2),
          if (stock.hasError)
            TextButton.icon(
              onPressed: () =>
                  ref.invalidate(inventoryStockProvider(widget.pond.farmId)),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Retry Store products'),
            ),
          if (editable &&
              stockReady &&
              items.isEmpty &&
              row.emptyStoreAttempted)
            _emptyStoreNotice(row),
          _compactLabel(
            widget.feed && row.original?.sessionLabel == 'Daily balance'
                ? 'Earlier daily total'
                : 'Quantity',
            TextField(
              key: ValueKey('quantity-${row.id}'),
              controller: row.quantity,
              focusNode: row.quantityFocus,
              enabled: editable,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.done,
              style: RecordFormDesign.value.copyWith(fontSize: 13),
              decoration:
                  _compactInput(
                    widget.feed ? 'Enter feed quantity' : 'Enter quantity',
                  ).copyWith(
                    suffixText: widget.feed
                        ? 'kg'
                        : (selected?.unit ?? row.unit).isEmpty
                        ? null
                        : selected?.unit ?? row.unit,
                  ),
              onChanged: (_) => setState(() {
                row.touched = true;
                row.error = null;
              }),
              onSubmitted: (_) => FocusScope.of(context).unfocus(),
            ),
            required: true,
          ),
          if (row.error != null && row.error != dateMessage)
            QuickError(row.error!),
          if (showStoreShortcut)
            _storeRecordShortcut(
              row,
              selected?.category ?? (widget.feed ? 'Feed' : 'Probiotics'),
            ),
        ],
      ),
    );
  }

  Widget _recordPage(
    AsyncValue<List<InventoryItem>> stock,
    bool started,
  ) => Theme(
    data: RecordFormDesign.theme(Theme.of(context)),
    child: ColoredBox(
      color: const Color(0xFFF7FAFA),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : NotificationListener<ScrollMetricsNotification>(
                    onNotification: (notification) {
                      if (notification.depth == 0) {
                        _scheduleSavedActionReveal();
                      }
                      return false;
                    },
                    child: NotificationListener<ScrollStartNotification>(
                      onNotification: (notification) {
                        if (notification.depth == 0 &&
                            notification.dragDetails != null) {
                          _revealSavedActions = false;
                        }
                        return false;
                      },
                      child: ListView(
                        controller: scroll,
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                        children: [
                          _compactLabel(
                            widget.feed ? 'Feeding Date' : 'Treatment Date',
                            OutlinedButton(
                              key: ValueKey('${title.toLowerCase()}-date'),
                              onPressed: busy || !started
                                  ? null
                                  : () => _chooseDate(),
                              style: CompactRecordControls.date,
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
                              'New records begin on ${DateFormat('d MMM yyyy').format(widget.pond.recordFirstDate(preparation: !widget.feed)!)}.',
                            ),
                          for (final row in rows)
                            _entryFields(row, stock, started),
                          if (error != null) ...[
                            QuickError(error!),
                            TextButton.icon(
                              onPressed: busy ? null : reloadSaved,
                              icon: const Icon(Icons.refresh),
                              label: Text(
                                loadFailed
                                    ? 'Retry loading records'
                                    : 'Reload saved entries',
                              ),
                            ),
                          ],
                          if (locked && rows.isNotEmpty && !loadFailed)
                            OverflowBar(
                              alignment: MainAxisAlignment.spaceBetween,
                              overflowAlignment: OverflowBarAlignment.end,
                              spacing: 8,
                              overflowSpacing: 4,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.check_circle_outline,
                                      size: 18,
                                      color: AquaColors.success,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        '$title data saved',
                                        style: const TextStyle(
                                          color: AquaColors.success,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                TextButton(
                                  key: ValueKey('add-${title.toLowerCase()}'),
                                  onPressed: busy || !started ? null : add,
                                  child: Text(
                                    widget.feed
                                        ? '+ Add Feed $nextFeedNumber'
                                        : '+ Add Another',
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
          if (!locked)
            Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AquaColors.line)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: SafeArea(
                top: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (editing ||
                        (hasDrafts && rows.any((row) => row.original != null)))
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: busy ? null : cancel,
                          child: const Text('Cancel'),
                        ),
                      ),
                    FilledButton(
                      key: ValueKey('save-${title.toLowerCase()}'),
                      onPressed:
                          busy ||
                              loading ||
                              loadFailed ||
                              !started ||
                              (editing && !hasChanges)
                          ? null
                          : save,
                      style: CompactRecordControls.save,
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
  );

  @override
  Widget build(BuildContext context) {
    final stockProvider = inventoryStockProvider(widget.pond.farmId);
    final currentRequest = request;
    final pondId = widget.pond.id;
    ref.listen(stockProvider, (previous, next) {
      if (mounted &&
          currentRequest == request &&
          widget.pond.id == pondId &&
          !next.isLoading &&
          !next.hasError &&
          next.hasValue) {
        _clearResolvedStockErrors(next.value!);
      }
    });
    final stock = ref.watch(stockProvider);
    if (DateUtils.dateOnly(date).isBefore(today) ||
        rows.any(_needsPurchaseDates)) {
      final historyProvider = storeStockHistoryProvider(widget.pond.farmId);
      ref.watch(historyProvider);
      ref.listen(historyProvider, (previous, next) {
        if (mounted &&
            currentRequest == request &&
            widget.pond.id == pondId &&
            !next.isLoading &&
            !next.hasError &&
            next.hasValue &&
            stock.hasValue &&
            !stock.isLoading &&
            !stock.hasError) {
          _clearResolvedStockErrors(stock.value!);
        }
      });
    }
    final started = !widget.pond
        .recordFirstDate(preparation: !widget.feed)!
        .isAfter(today);
    return RecordFormFocus(
      child: PopScope(canPop: !busy, child: _recordPage(stock, started)),
    );
  }
}
