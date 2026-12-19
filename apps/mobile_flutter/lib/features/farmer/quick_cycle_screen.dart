import '../../core/data/farm_workspace.dart';
import '../../core/widgets/session_draft.dart';
import 'dart:convert';
import '../../core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../app/theme.dart';
import '../../core/config/app_config.dart';
import '../../core/data/local_feed_products_repository.dart';
import '../../core/data/local_hatcheries_repository.dart';
import '../../core/data/quick_input_repository.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/data/pond_edit_repository.dart';
import '../../core/data/seed_repository.dart';
import '../../core/data/store_pl_repository.dart';
import '../../core/data/store_purchase_history_provider.dart';
import '../../core/domain/pond_insights_protocol.dart';
import '../../core/domain/store_pl_purchase.dart';
import '../../core/models/models.dart';
import '../../core/widgets/page_navigation.dart';
import '../../core/widgets/inline_manual_input.dart';
import 'compact_record_controls.dart';
import 'creation_success_dialog.dart';
import 'farmer_screens.dart' show hatcheriesProvider;
import 'pond_edit_screen.dart';
import 'quick_input_screen.dart';
import 'record_form_focus.dart';
import 'empty_store_product_notice.dart';
import 'inventory_screen.dart';
import 'pond_selection_sheet.dart';

class QuickCycleScreen extends ConsumerStatefulWidget {
  const QuickCycleScreen({
    super.key,
    this.pondId,
    this.now,
    this.editCycle = false,
  });
  final String? pondId;
  final bool editCycle;
  final DateTime Function()? now;
  @override
  ConsumerState<QuickCycleScreen> createState() => _QuickCycleScreenState();
}

class _QuickCycleScreenState extends ConsumerState<QuickCycleScreen>
    with SessionDraftMixin<QuickCycleScreen> {
  @override
  String get sessionDraftKey {
    final cycle = editContext?.cycle;
    final identity = widget.editCycle
        ? (cycle == null ? 'loading' : cycle['id'])
        : 'new';
    return 'cycle/${widget.pondId ?? pond?.id}/${widget.editCycle}/$identity';
  }

  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'seed': seed,
    'hatchery': hatchery,
    'previousFeed': previousFeed,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<DateTime>('date', () => date, (value) => date = value),
    SessionDraftValue<bool>(
      'enteringHatchery',
      () => enteringHatchery,
      (value) => enteringHatchery = value,
    ),
    SessionDraftValue<String?>(
      'editFingerprint',
      () => editFingerprint,
      (value) => editFingerprint = value,
    ),
    SessionDraftValue<DateTime?>(
      'editBatchMonth',
      () => editBatchMonth,
      (value) => editBatchMonth = value,
    ),
    SessionDraftValue<bool>(
      'cycleEditing',
      () => cycleEditing,
      (value) => cycleEditing = value,
    ),
    SessionDraftValue<int?>('trays', () => trays, (value) => trays = value),
    SessionDraftValue<Species>(
      'species',
      () => species,
      (value) => species = value,
    ),
    SessionDraftValue<String>(
      'requestId',
      () => requestId,
      (value) => requestId = value,
    ),
  ];

  @override
  bool get sessionDraftReady =>
      !loading && !pondLoadFailed && (!widget.editCycle || editContext != null);
  @override
  bool get sessionDraftPending => !widget.editCycle || cycleEditing;

  final seed = TextEditingController(), hatchery = TextEditingController();
  final previousFeed = TextEditingController();
  final hatcheryFocus = FocusNode();
  String requestId = const Uuid().v4();
  QuickPond? pond;
  String? error;
  late DateTime date = today;
  bool enteringHatchery = false;
  String? hatcheryError;
  PondEditContext? editContext;
  String? editFingerprint;
  DateTime? editBatchMonth;
  bool cycleEditing = false;
  bool openingStore = false;
  bool choosingPond = false;
  int? trays;
  Species species = Species.vannamei;
  bool loading = false, busy = false, addingHatchery = false;
  bool pondLoadFailed = false;
  int traysRevision = 0,
      hatcheryRevision = 0,
      loadRevision = 0,
      formRevision = 0;

  DateTime get today => storePlToday(now: widget.now?.call());
  bool get canInteract => !busy && !addingHatchery;
  bool get editable => canInteract && (!widget.editCycle || cycleEditing);
  bool get needsPreviousFeed {
    final cycle = editContext?.cycle;
    return widget.editCycle
        ? (cycle?['previous_feed_kg'] != null ||
              cycle?['previous_feed_through'] != null)
        : PondInsightsProtocol.requiresPreviousFeed(date, today);
  }

  String get previousFeedHelper {
    if (!widget.editCycle) {
      return 'Total feed used through yesterday. Enter 0 if none.';
    }
    final cycle = editContext?.cycle;
    final cutoff =
        DateTime.tryParse(cycle?['previous_feed_through'] as String? ?? '') ??
        DateTime.tryParse(
          cycle?['registered_on'] as String? ?? '',
        )?.subtract(const Duration(days: 1));
    final period = cutoff == null
        ? 'before this cycle was added'
        : 'through ${DateFormat('d MMM yyyy').format(cutoff)}, before this cycle was added';
    return 'Feed used $period. '
        'Do not include feed already saved in Daily Inputs. Enter 0 if none.';
  }

  bool get hasCycleChanges {
    final current = editContext;
    if (!widget.editCycle || !cycleEditing || current?.cycle == null) {
      return false;
    }
    final cycle = current!.cycle!;
    return int.tryParse(seed.text.trim()) != current.totalSeed ||
        seedDate(date) != cycle['stocking_date'] ||
        trays != (cycle['check_tray_count'] as num?)?.toInt() ||
        hatchery.text.trim() !=
            (cycle['hatchery_name'] as String? ??
                    current.pond['hatchery_name'] as String? ??
                    '')
                .trim() ||
        (species == Species.tiger ? 'TIGER' : 'VANNAMEI') != cycle['species'] ||
        (previousFeed.text.trim().isEmpty
                ? null
                : double.tryParse(previousFeed.text.trim())) !=
            (cycle['previous_feed_kg'] as num?)?.toDouble() ||
        (previousFeed.text.trim().isNotEmpty &&
            double.tryParse(previousFeed.text.trim()) == null);
  }

  bool get canEditStocking =>
      editable && (!widget.editCycle || editContext?.canEditStocking == true);

  @override
  void initState() {
    super.initState();
    if (widget.pondId != null) load();
    if (widget.pondId == null && !widget.editCycle) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) chooseStartPond();
      });
    }
  }

  Future<void> chooseStartPond() async {
    if (choosingPond) return;
    choosingPond = true;
    try {
      final choice = await showPondSelection(context, readyOnly: true);
      if (!mounted || choice == null || widget.pondId != null) return;
      final current = (await ref.read(
        quickPondsProvider.future,
      )).where((pond) => pond.id == choice.pond.id).firstOrNull;
      if (mounted && current != null && !current.active) selectPond(current);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Could not select this pond. Retry choosing a pond.',
        );
      }
    } finally {
      choosingPond = false;
    }
  }

  @override
  void didUpdateWidget(covariant QuickCycleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pondId != widget.pondId ||
        oldWidget.editCycle != widget.editCycle) {
      saveSessionDraft();
      pond = null;
      loading = false;
      busy = false;
      cycleEditing = false;
      editContext = null;
      pondLoadFailed = false;
      error = null;
      loadRevision++;
      formRevision++;
      loading = widget.pondId != null;
      initializeSessionDraft(ref.read(sessionDraftStoreProvider));
      if (widget.pondId != null) load();
    }
  }

  @override
  void dispose() {
    seed.dispose();
    hatchery.dispose();
    previousFeed.dispose();
    hatcheryFocus.dispose();
    super.dispose();
  }

  Future<void> load({bool preserveDraft = false}) async {
    if (widget.editCycle) {
      await loadCycleForEditing();
      return;
    }
    final pondId = preserveDraft ? pond?.id : widget.pondId;
    if (pondId == null) return;
    final revision = ++loadRevision;
    final repository = ref.read(quickInputRepositoryProvider);
    setState(() {
      loading = true;
      pondLoadFailed = false;
      error = null;
    });
    try {
      final rows = await repository.ponds();
      if (!mounted ||
          revision != loadRevision ||
          !identical(repository, ref.read(quickInputRepositoryProvider))) {
        return;
      }
      final selected = rows.where((p) => p.id == pondId).firstOrNull;
      if (selected == null) throw const FormatException('Pond not found.');
      if (preserveDraft) {
        setState(() => pond = selected);
      } else {
        selectPond(selected);
      }
    } catch (e) {
      if (mounted && revision == loadRevision) {
        setState(() {
          pondLoadFailed = true;
          error = e is FormatException
              ? e.message
              : 'Could not load this pond. Please retry.';
        });
      }
    } finally {
      if (mounted && revision == loadRevision) {
        setState(() {
          loading = false;
          if (!pondLoadFailed && !preserveDraft) loadedSessionDraft();
        });
      }
    }
  }

  Future<void> loadCycleForEditing() async {
    final revision = ++loadRevision;
    final repository = ref.read(pondEditRepositoryProvider);
    setState(() {
      loading = true;
      pondLoadFailed = false;
      editContext = null;
      pond = null;
      error = null;
    });
    try {
      final value = await repository.context(widget.pondId!);
      if (!mounted ||
          revision != loadRevision ||
          !identical(repository, ref.read(pondEditRepositoryProvider))) {
        return;
      }
      final cycle = value.cycle;
      if (cycle == null) {
        throw const FormatException('This pond has no running cycle to edit.');
      }
      setState(() => applyCycleContext(value));
    } catch (exception) {
      if (mounted && revision == loadRevision) {
        setState(() {
          pondLoadFailed = true;
          error = exception is FormatException
              ? exception.message
              : exception is PostgrestException
              ? exception.message
              : 'Could not load cycle details. Please retry.';
        });
      }
    } finally {
      if (mounted && revision == loadRevision) {
        setState(() {
          loading = false;
          if (!pondLoadFailed) loadedSessionDraft();
        });
      }
    }
  }

  void applyCycleContext(PondEditContext value) {
    final cycle = value.cycle!;
    editContext = value;
    cycleEditing = false;
    pond = QuickPond({
      ...value.pond,
      ...{
        'stocking_date': cycle['stocking_date'],
        'current_crop_id': cycle['id'],
        'check_tray_count': cycle['check_tray_count'],
      },
    });
    seed.text = '${value.totalSeed}';
    date = DateTime.parse(cycle['stocking_date'] as String);
    editBatchMonth =
        DateTime.tryParse(cycle['batch_month'] as String? ?? '') ??
        DateTime(date.year, date.month);
    final count =
        (cycle['check_tray_count'] as num?)?.toInt() ?? pond!.trayCount;
    trays = count >= 1 && count <= 4 ? count : null;
    hatchery.text =
        cycle['hatchery_name'] as String? ??
        value.pond['hatchery_name'] as String? ??
        '';
    previousFeed.text = cycle['previous_feed_kg']?.toString() ?? '';
    species = cycle['species'] == 'TIGER' ? Species.tiger : Species.vannamei;
    enteringHatchery = false;
    hatcheryError = null;
    error = null;
    editFingerprint = null;
    requestId = const Uuid().v4();
    formRevision++;
    hatcheryRevision++;
    traysRevision++;
  }

  void beginCycleEditing() {
    if (!canInteract || editContext?.cycle == null) return;
    setState(() {
      cycleEditing = true;
      error = null;
    });
  }

  void cancelCycleEditing() {
    if (!canInteract || editContext?.cycle == null) return;
    FocusScope.of(context).unfocus();
    setState(() => applyCycleContext(editContext!));
  }

  Future<void> saveCycleEdits() async {
    final consumption = ref.read(storeConsumptionRevisionProvider.notifier);
    final current = editContext;
    if (!editable || current?.cycle == null) return;
    FocusScope.of(context).unfocus();
    final total = int.tryParse(seed.text.trim());
    final feedText = previousFeed.text.trim();
    final feed = feedText.isEmpty ? null : double.tryParse(feedText);
    if (total == null || trays == null || trays! < 1 || trays! > 4) {
      setState(
        () => error = 'Enter total stocking PL and select 1–4 check trays.',
      );
      return;
    }
    if (feedText.isNotEmpty &&
        (feed == null || !RegExp(r'^\d+(?:\.\d{1,3})?$').hasMatch(feedText))) {
      setState(
        () => error = 'Enter previous feed in kg with up to 3 decimal places.',
      );
      return;
    }
    if (hatchery.text.trim().isEmpty) {
      setState(() => error = 'Select a hatchery or enter its name.');
      return;
    }
    final batchMonth = editBatchMonth!;
    final speciesValue = species == Species.tiger ? 'TIGER' : 'VANNAMEI';
    final fingerprint = jsonEncode([
      widget.pondId,
      current!.cycle!['id'],
      total,
      seedDate(date),
      seedDate(batchMonth),
      trays,
      hatchery.text.trim(),
      speciesValue,
      feed,
    ]);
    if (fingerprint != editFingerprint) {
      editFingerprint = fingerprint;
      requestId = const Uuid().v4();
    }
    final draft = CycleEditDraft(
      pondId: widget.pondId!,
      cropId: current.cycle!['id'] as String,
      requestId: requestId,
      totalSeed: total,
      stockingDate: date,
      batchMonth: batchMonth,
      trays: trays!,
      hatchery: hatchery.text,
      species: speciesValue,
      previousFeedKg: feed,
    );
    final repository = ref.read(pondEditRepositoryProvider);
    final revision = formRevision;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      draft.validate(today);
      await submitSessionDraft(() => repository.updateCycle(draft));
      consumption.changed();
      if (!mounted ||
          revision != formRevision ||
          !identical(repository, ref.read(pondEditRepositoryProvider))) {
        return;
      }
      clearSessionDraft();
      refreshQuickRecords(ref, current.pondId);
      ref.invalidate(seedStocksProvider(current.pondId));
      ref.invalidate(storePlBalanceProvider(current.farmId));
      setState(() => busy = false);
      Navigator.of(context).pop(true);
    } catch (exception) {
      if (mounted && revision == formRevision) {
        setState(() {
          busy = false;
          error = exception is FormatException
              ? exception.message
              : exception is PostgrestException
              ? exception.message
              : 'Could not save cycle changes. Check your connection and try again.';
        });
      }
    }
  }

  Future<void> editPond() async {
    final selected = pond;
    if (selected == null || selected.active || !editable || loading) return;
    FocusScope.of(context).unfocus();
    final revision = formRevision;
    final repository = ref.read(quickInputRepositoryProvider);
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => EditPondScreen(pondId: selected.id)),
    );
    if (!mounted ||
        saved != true ||
        revision != formRevision ||
        !identical(repository, ref.read(quickInputRepositoryProvider))) {
      return;
    }
    clearSessionDraft();
    refreshQuickRecords(ref, selected.id);
    await load(preserveDraft: true);
  }

  void selectPond(QuickPond selected) {
    if (pond != null) saveSessionDraft();
    final prepared = !selected.stocked && !selected.closed;
    setState(() {
      pond = selected;
      formRevision++;
      previousFeed.clear();
      requestId = const Uuid().v4();
      seed.text = prepared
          ? '${selected.data['planned_total_seed'] ?? ''}'
          : '';
      hatchery.text = prepared ? selected.data['hatchery_name'] ?? '' : '';
      trays = prepared && selected.trayCount >= 1 && selected.trayCount <= 4
          ? selected.trayCount
          : null;
      date = prepared
          ? DateTime.tryParse(selected.data['planned_stocking_date'] ?? '') ??
                today
          : today;
      date = DateUtils.dateOnly(date);
      if (date.isAfter(today)) date = today;
      enteringHatchery = false;
      hatcheryError = null;
      addingHatchery = false;
      species = Species.vannamei;
      traysRevision++;
      hatcheryRevision++;
      pondLoadFailed = false;
      error = null;
    });
    if (widget.pondId == null) loadedSessionDraft();
  }

  Future<void> chooseDate(QuickPond selected) async {
    FocusScope.of(context).unfocus();
    final first = widget.editCycle || selected.closedAt == null
        ? DateTime(2015)
        : storePlToday(now: selected.closedAt!).add(const Duration(days: 1));
    if (first.isAfter(today)) {
      setState(
        () => error =
            'The next cycle can start from ${DateFormat('d MMM yyyy').format(first)}.',
      );
      return;
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: date.isBefore(first) ? first : date,
      firstDate: first,
      lastDate: today,
    );
    if (mounted && picked != null && editable && pond?.id == selected.id) {
      setState(() => date = picked);
    }
  }

  void chooseHatchery() {
    if (!editable) return;
    FocusScope.of(context).unfocus();
    setState(() {
      enteringHatchery = true;
      hatchery.clear();
      hatcheryError = null;
      error = null;
    });
  }

  String validatedHatchery() {
    final name = cleanFeedProductName(hatchery.text);
    if (name.isEmpty ||
        name.length > 120 ||
        [
          '__manual_hatchery__',
          'enter manually',
        ].contains(feedProductNameKey(name))) {
      throw const FormatException(
        'Enter a hatchery name, up to 120 characters.',
      );
    }
    return name;
  }

  Future<String> rememberHatchery(
    String name,
    List<String> adminNames,
    LocalFeedProductsRepository repository,
  ) async {
    return adminNames
            .where(
              (value) => feedProductNameKey(value) == feedProductNameKey(name),
            )
            .firstOrNull ??
        await repository.add(name);
  }

  Future<void> finishHatchery(
    List<String> adminNames, {
    bool showPicker = false,
  }) async {
    if (!editable) return;
    FocusScope.of(context).unfocus();
    if (showPicker && hatchery.text.trim().isEmpty) {
      setState(() {
        enteringHatchery = false;
        hatcheryError = null;
        hatcheryRevision++;
      });
      return;
    }
    final String chosen;
    try {
      chosen = validatedHatchery();
    } on FormatException catch (e) {
      setState(() => hatcheryError = e.message);
      return;
    }
    final repository = ref.read(farmHatcheriesRepositoryProvider(pond!.farmId));
    final revision = formRevision;
    setState(() {
      addingHatchery = true;
      hatcheryError = null;
      error = null;
    });
    try {
      final name = await rememberHatchery(chosen, adminNames, repository);
      if (!mounted ||
          revision != formRevision ||
          !identical(
            repository,
            ref.read(farmHatcheriesRepositoryProvider(pond!.farmId)),
          )) {
        return;
      }
      ref.invalidate(farmHatcheriesProvider(pond!.farmId));
      setState(() {
        hatchery.text = name;
        enteringHatchery = !showPicker;
      });
    } catch (_) {
      if (mounted && revision == formRevision) {
        setState(
          () => hatcheryError = 'Could not remember this hatchery. Try again.',
        );
      }
    } finally {
      if (mounted && revision == formRevision) {
        setState(() {
          addingHatchery = false;
          hatcheryRevision++;
        });
      }
    }
  }

  Future<void> start() async {
    final consumption = ref.read(storeConsumptionRevisionProvider.notifier);
    FocusScope.of(context).unfocus();
    if (!editable) return;
    if (enteringHatchery) {
      try {
        validatedHatchery();
      } on FormatException catch (e) {
        setState(() => hatcheryError = e.message);
        return;
      }
    }
    final total = int.tryParse(seed.text.trim());
    final previousText = needsPreviousFeed ? previousFeed.text.trim() : '';
    final previousKg = previousText.isEmpty
        ? null
        : double.tryParse(previousText);
    if (needsPreviousFeed && previousKg == null && previousText.isEmpty) {
      setState(() => error = 'Enter total feed used in kg. Enter 0 if none.');
      return;
    }
    if (previousText.isNotEmpty &&
        (!RegExp(r'^\d+(?:\.\d{1,3})?$').hasMatch(previousText) ||
            previousKg == null ||
            !previousKg.isFinite ||
            previousKg > 999999999.999)) {
      setState(
        () => error = 'Enter previous feed in kg with up to 3 decimal places.',
      );
      return;
    }
    if (pond == null ||
        total == null ||
        total <= 0 ||
        total > 1000000000 ||
        trays == null ||
        trays! < 1 ||
        trays! > 4 ||
        hatchery.text.trim().isEmpty) {
      setState(
        () => error = 'Enter total stocking PL, check trays, and hatchery.',
      );
      return;
    }
    final selected = pond!;
    final revision = formRevision;
    setState(() {
      busy = true;
      error = null;
    });
    final repo = ref.read(quickInputRepositoryProvider);
    final localHatcheries = ref.read(
      farmHatcheriesRepositoryProvider(pond!.farmId),
    );
    try {
      if (enteringHatchery) {
        final name = await rememberHatchery(
          validatedHatchery(),
          ref
                  .read(hatcheriesProvider)
                  .value
                  ?.map((h) => h.companyName)
                  .toList() ??
              [],
          localHatcheries,
        );
        if (!mounted ||
            revision != formRevision ||
            !identical(repo, ref.read(quickInputRepositoryProvider)) ||
            !identical(
              localHatcheries,
              ref.read(farmHatcheriesRepositoryProvider(pond!.farmId)),
            )) {
          return;
        }
        hatchery.text = name;
        ref.invalidate(farmHatcheriesProvider(pond!.farmId));
      }
      // The atomic cycle RPC owns balance validation, including unchanged
      // retries after a response is lost and Store has already been debited.
      await submitSessionDraft(
        () => repo.createCycle(
          selected,
          requestId: requestId,
          totalSeed: total,
          stockingDate: date,
          batchMonth: DateTime(date.year, date.month),
          trays: trays!,
          hatchery: hatchery.text,
          species: species,
          previousFeedKg: previousKg,
          fromStore: true,
        ),
      );
      consumption.changed();
    } catch (e) {
      if (mounted && revision == formRevision) {
        setState(() {
          busy = false;
          error = e is FormatException
              ? e.message
              : e is PostgrestException
              ? e.message
              : 'Could not start this cycle. Check your connection and try again.';
        });
      }
      return;
    }
    if (!mounted || !identical(repo, ref.read(quickInputRepositoryProvider))) {
      return;
    }
    refreshQuickRecords(ref, selected.id);
    ref.invalidate(seedStocksProvider(selected.id));
    ref.invalidate(storePlBalanceProvider(selected.farmId));
    if (revision != formRevision) return;
    // A follow-up read failure must not turn a committed save into a second save.
    List<QuickPond> available = [];
    try {
      available = (await repo.ponds().timeout(
        const Duration(seconds: 10),
      )).where((p) => p.id != selected.id && !p.active).toList();
    } catch (_) {
      /* Return to the pond list to refresh availability. */
    }
    if (!mounted || revision != formRevision) return;
    final another = await showCreationSuccess(
      context,
      title: 'New cycle created Successfully',
      nextAction: available.isEmpty ? null : 'Create Another Pond Cycle',
    );
    if (!mounted || revision != formRevision) return;
    if (!another) {
      context.go('/farmer/ponds');
    } else if (available.length == 1) {
      context.pushReplacement(
        '/farmer/quick-input/start-cycle?pond=${available.single.id}',
      );
    } else {
      context.pushReplacement('/farmer/quick-input/start-cycle');
    }
  }

  Widget item(String label, Widget control, {String? helper}) =>
      CompactRecordLabel(
        label,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            control,
            if (helper != null) ...[
              const SizedBox(height: 6),
              Text(
                helper,
                style: CompactRecordControls.value.copyWith(
                  fontSize: 11,
                  color: AquaColors.muted,
                ),
              ),
            ],
          ],
        ),
      );

  Future<void> openPlStore(QuickPond selected) async {
    if (!editable || widget.editCycle || openingStore) return;
    openingStore = true;
    FocusScope.of(context).unfocus();
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => InventoryScreen(initialFarmId: selected.farmId),
        ),
      );
    } finally {
      openingStore = false;
      if (mounted) {
        ref.invalidate(storePlBalanceProvider(selected.farmId));
        ref.invalidate(storePlAvailablePurchasesProvider(selected.farmId));
      }
    }
  }

  Widget storeBalance(QuickPond selected) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child:
        (widget.editCycle
                ? AsyncValue<StorePlBalance>.data(editContext!.storeBalance)
                : ref.watch(storePlBalanceProvider(selected.farmId)))
            .when(
              loading: () => Text(
                'Checking PL balance…',
                style: CompactRecordControls.value.copyWith(
                  fontSize: 11,
                  color: AquaColors.muted,
                ),
              ),
              error: (_, _) => TextButton(
                onPressed: editable
                    ? () => ref.invalidate(
                        storePlBalanceProvider(selected.farmId),
                      )
                    : null,
                child: const Text('Could not load PL balance. Retry'),
              ),
              data: (balance) => balance.totalPl <= 0 && !widget.editCycle
                  ? EmptyStoreProductNotice(
                      key: const ValueKey('empty-store-notice-PL'),
                      linkKey: const ValueKey('empty-add-store-PL'),
                      onAdd: editable ? () => openPlStore(selected) : null,
                    )
                  : Text(
                      'Available in Store: ${NumberFormat.decimalPattern().format(balance.totalPl)} PL',
                      style: CompactRecordControls.value.copyWith(
                        fontSize: 11,
                        color: AquaColors.muted,
                      ),
                    ),
            ),
  );

  Widget traysField(QuickPond selected) => item(
    'Total Check Trays',
    AquaDropdownFormField<int>(
      key: ValueKey('cycle-trays-${selected.id}-$trays-$traysRevision'),
      initialValue: trays,
      isExpanded: true,
      hint: Text(
        widget.editCycle && !cycleEditing && trays == null
            ? '${selected.trayCount}'
            : 'Select',
      ),
      style: CompactRecordControls.value,
      decoration: CompactRecordControls.input('Select'),
      icon: const Icon(Icons.keyboard_arrow_down, size: 20),
      items: [
        for (var n = 1; n <= 4; n++)
          DropdownMenuItem(value: n, child: Text('$n')),
      ],
      onChanged: !editable ? null : (value) => setState(() => trays = value),
    ),
    helper: widget.editCycle
        ? '${trays == null ? 'Previous selection: ${selected.trayCount}. Choose 1–4. ' : ''}'
              'Saved observations keep their original trays.'
        : null,
  );

  Widget hatcheryField(
    QuickPond selected,
    List<String> adminNames,
    List<String> localNames,
  ) {
    final names = <String, String>{};
    for (final name in [...adminNames, ...localNames]) {
      final clean = cleanFeedProductName(name);
      if (clean.isNotEmpty) {
        names.putIfAbsent(feedProductNameKey(clean), () => clean);
      }
    }
    final current = cleanFeedProductName(hatchery.text);
    if (current.isNotEmpty) {
      names.putIfAbsent(feedProductNameKey(current), () => current);
    }
    final options = names.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return item(
      'Hatchery',
      enteringHatchery
          ? InlineManualInput(
              inputKey: const ValueKey('cycle-hatchery-manual'),
              controller: hatchery,
              focusNode: hatcheryFocus,
              enabled: editable,
              maxLength: 120,
              textCapitalization: TextCapitalization.words,
              style: CompactRecordControls.value,
              decoration: CompactRecordControls.input(
                'Enter hatchery name',
              ).copyWith(errorText: hatcheryError),
              onChanged: (_) => setState(() {
                hatcheryError = null;
                error = null;
              }),
              onSubmitted: (_) => finishHatchery(adminNames),
              onSelectSaved: () => finishHatchery(adminNames, showPicker: true),
            )
          : AquaDropdownFormField<String>(
              key: ValueKey(
                'hatchery-${selected.id}-$hatcheryRevision-$current',
              ),
              initialValue: current.isEmpty
                  ? null
                  : feedProductNameKey(current),
              isExpanded: true,
              menuMaxHeight: 360,
              style: CompactRecordControls.value,
              hint: const Text('Select hatchery'),
              decoration: CompactRecordControls.input('Select hatchery'),
              icon: const Icon(Icons.keyboard_arrow_down, size: 20),
              items: [
                for (final name in options)
                  DropdownMenuItem(
                    value: name.key,
                    child: Text(name.value, overflow: TextOverflow.ellipsis),
                  ),
                const DropdownMenuItem(
                  value: '__manual_hatchery__',
                  child: Text(
                    'Enter Manually',
                    style: TextStyle(color: AquaColors.brand),
                  ),
                ),
              ],
              onChanged: !editable
                  ? null
                  : (value) {
                      if (value == '__manual_hatchery__') {
                        chooseHatchery();
                      } else {
                        setState(() => hatchery.text = names[value] ?? '');
                      }
                    },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = pond;
    final known = ref.watch(hatcheriesProvider).value ?? <HatcherySummary>[];
    final local = selected == null
        ? <String>[]
        : ref.watch(farmHatcheriesProvider(selected.farmId)).value ??
              <String>[];
    final farms = ref.watch(currentFarmChoicesProvider).value;
    final farmName = farms
        ?.where((farm) => farm.id == selected?.farmId)
        .firstOrNull
        ?.name;
    final owner =
        AppConfig.demoMode ||
        (selected != null &&
            (farms?.any((farm) => farm.id == selected.farmId && farm.isOwner) ??
                false));
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          leading: pageBackButton(context),
          title: Text(widget.editCycle ? 'Edit Cycle' : 'Start Cycle'),
          actions: [
            if (!widget.editCycle &&
                selected != null &&
                !selected.active &&
                owner)
              PopupMenuButton<String>(
                key: const ValueKey('start-cycle-pond-menu'),
                tooltip: 'Pond options',
                icon: const Icon(Icons.more_vert),
                enabled: editable && !loading,
                onSelected: (_) => editPond(),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'pond', child: Text('Edit Pond')),
                ],
              ),
          ],
        ),
        body: RecordFormFocus(
          child: SafeArea(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                          children: [
                            if (selected == null && widget.pondId == null)
                              ref
                                  .watch(quickPondsProvider)
                                  .when(
                                    loading: () =>
                                        const LinearProgressIndicator(),
                                    error: (_, _) => TextButton(
                                      onPressed: () =>
                                          ref.invalidate(quickPondsProvider),
                                      child: const Text(
                                        'Could not load ponds. Retry',
                                      ),
                                    ),
                                    data: (rows) {
                                      final ready = rows
                                          .where((p) => !p.active)
                                          .toList();
                                      if (ready.isEmpty) {
                                        return Column(
                                          children: [
                                            const Text(
                                              'No ponds are available to start a cycle.',
                                            ),
                                            const SizedBox(height: 12),
                                            TextButton(
                                              onPressed: () => context.push(
                                                '/farmer/add-pond',
                                              ),
                                              child: const Text('Create Pond'),
                                            ),
                                          ],
                                        );
                                      }
                                      return _CyclePondChooser(
                                        ponds: ready,
                                        onSelected: selectPond,
                                      );
                                    },
                                  ),
                            if (selected != null) ...[
                              Text(
                                farmName ?? selected.farmName,
                                style: CompactRecordControls.value,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                selected.name,
                                style: CompactRecordControls.value,
                              ),
                              const SizedBox(height: 20),
                              if (selected.active && !widget.editCycle)
                                const Text(
                                  'This pond already has a running cycle. Close it after harvest before starting another cycle.',
                                )
                              else ...[
                                item(
                                  'Stocking Date',
                                  OutlinedButton(
                                    key: const ValueKey('cycle-stocking-date'),
                                    style: CompactRecordControls.date,
                                    onPressed: canEditStocking
                                        ? () => chooseDate(selected)
                                        : null,
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            DateFormat(
                                              'dd MMM yyyy',
                                            ).format(date),
                                          ),
                                        ),
                                        const Icon(
                                          Icons.calendar_today_outlined,
                                          size: 18,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (widget.editCycle) ...[
                                  if (editContext?.stockingLockedReason
                                      case final reason?)
                                    Text(
                                      reason,
                                      style: CompactRecordControls.value,
                                    ),
                                  const SizedBox(height: 12),
                                ],
                                item(
                                  'Total Stocking PL (Include Bonus)',
                                  TextField(
                                    key: const ValueKey('cycle-total-seed'),
                                    controller: seed,
                                    enabled: canEditStocking,
                                    onChanged: (_) => setState(() {}),
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.next,
                                    onSubmitted: (_) =>
                                        FocusScope.of(context).unfocus(),
                                    style: CompactRecordControls.value,
                                    decoration: CompactRecordControls.input(
                                      'Enter total stocking PL',
                                    ).copyWith(suffixText: 'PL'),
                                  ),
                                ),
                                if (!widget.editCycle ||
                                    editContext?.fromStore == true)
                                  storeBalance(selected),
                                if (needsPreviousFeed)
                                  item(
                                    'Total Feed Used',
                                    TextField(
                                      key: const ValueKey(
                                        'cycle-previous-feed',
                                      ),
                                      controller: previousFeed,
                                      onChanged: (_) => setState(() {}),
                                      enabled:
                                          editable &&
                                          (!widget.editCycle ||
                                              editContext
                                                      ?.canEditPreviousFeed ==
                                                  true),
                                      textInputAction: TextInputAction.done,
                                      style: CompactRecordControls.value,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                      decoration: CompactRecordControls.input(
                                        'Enter total feed used',
                                      ).copyWith(suffixText: 'kg'),
                                    ),
                                    helper: previousFeedHelper,
                                  ),
                                traysField(selected),
                                hatcheryField(
                                  selected,
                                  known.map((h) => h.companyName).toList(),
                                  local,
                                ),
                                item(
                                  'Species',
                                  AquaDropdownFormField<Species>(
                                    key: ValueKey(
                                      'cycle-species-${selected.id}',
                                    ),
                                    initialValue: species,
                                    isExpanded: true,
                                    style: CompactRecordControls.value,
                                    decoration: CompactRecordControls.input(
                                      'Select species',
                                    ),
                                    icon: const Icon(
                                      Icons.keyboard_arrow_down,
                                      size: 20,
                                    ),
                                    items: [
                                      const DropdownMenuItem(
                                        value: Species.vannamei,
                                        child: Text('Vannamei'),
                                      ),
                                      if (widget.editCycle &&
                                          editContext?.cycle?['species'] ==
                                              'TIGER')
                                        const DropdownMenuItem(
                                          value: Species.tiger,
                                          child: Text('Tiger'),
                                        ),
                                    ],
                                    onChanged: !canEditStocking
                                        ? null
                                        : (s) => setState(() => species = s!),
                                  ),
                                ),
                              ],
                            ],
                            if (error != null) QuickError(error!),
                            if (pondLoadFailed && error != null)
                              TextButton(
                                onPressed: canInteract
                                    ? () =>
                                          load(preserveDraft: selected != null)
                                    : null,
                                child: const Text('Retry'),
                              ),
                          ],
                        ),
                      ),
                      if (selected != null &&
                          (!selected.active || widget.editCycle))
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (widget.editCycle && cycleEditing)
                                TextButton(
                                  onPressed: canInteract
                                      ? cancelCycleEditing
                                      : null,
                                  child: const Text('Cancel'),
                                ),
                              FilledButton(
                                key: const ValueKey('start-cycle'),
                                style: CompactRecordControls.save,
                                onPressed: canInteract
                                    ? (widget.editCycle
                                          ? (cycleEditing
                                                ? saveCycleEdits
                                                : beginCycleEditing)
                                          : start)
                                    : null,
                                child: Text(
                                  widget.editCycle
                                      ? (busy
                                            ? 'Saving…'
                                            : cycleEditing
                                            ? 'Save changes'
                                            : 'Edit Cycle')
                                      : (busy ? 'Starting…' : 'Start Cycle'),
                                ),
                              ),
                            ],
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

class _CyclePondChooser extends StatelessWidget {
  const _CyclePondChooser({required this.ponds, required this.onSelected});
  final List<QuickPond> ponds;
  final ValueChanged<QuickPond> onSelected;

  @override
  Widget build(BuildContext context) {
    final farms = <String, List<QuickPond>>{};
    for (final pond in ponds) {
      farms.putIfAbsent(pond.farmId, () => []).add(pond);
    }
    final small = CompactRecordControls.value.copyWith(
      fontSize: 12,
      color: AquaColors.muted,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Choose a pond',
          style: TextStyle(
            fontSize: 16,
            height: 1.4,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'Select a pond to enter its stocking details.',
          style: CompactRecordControls.value.copyWith(color: AquaColors.muted),
        ),
        const SizedBox(height: 26),
        for (final farm in farms.values) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                const Icon(
                  Icons.location_on_outlined,
                  size: 16,
                  color: AquaColors.brand,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    farm.first.farmName,
                    style: CompactRecordControls.label.copyWith(
                      color: AquaColors.brandStrong,
                    ),
                  ),
                ),
                Text(
                  '${farm.length} ${farm.length == 1 ? 'pond' : 'ponds'}',
                  style: small,
                ),
              ],
            ),
          ),
          for (final pond in farm) ...[
            Material(
              key: ValueKey('start-cycle-pond-${pond.id}'),
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: AquaColors.line),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onSelected(pond),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 13,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    pond.name,
                                    style: CompactRecordControls.label,
                                  ),
                                ),
                                if (pond.areaAcres != null) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    '${pond.areaAcres!.toStringAsFixed(1)} acres',
                                    style: small,
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              pond.closed
                                  ? 'Previous cycle closed'
                                  : 'Ready for first cycle',
                              style: small,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: AquaColors.brand,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 20),
        ],
        Text('Only ponds without an active cycle appear here.', style: small),
      ],
    );
  }
}
