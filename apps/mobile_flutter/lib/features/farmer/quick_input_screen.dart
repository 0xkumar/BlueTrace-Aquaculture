import '../../core/widgets/session_draft.dart';
import '../../core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../app/theme.dart';
import '../../core/widgets/page_navigation.dart';
import '../../core/data/quick_input_repository.dart';
import '../../core/data/pond_preparation_provider.dart';
import '../../core/data/daily_record_repository.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/data/feeding_tray_repository.dart';
import '../../core/data/pond_overview_repository.dart';
import '../../core/data/pond_cycle_history_repository.dart';
import '../../core/widgets/common.dart';
import 'farmer_screens.dart';
import 'quick_feed_form.dart';
import 'other_expenses_form.dart';
import 'quick_record_forms.dart';
import 'record_form_design.dart';
import 'pond_selection_sheet.dart';
import '../../core/data/pond_selection_repository.dart';

enum QuickInputKind {
  feed('Add Feed Data'),
  treatment('Add Treatment Data'),
  expenses('Other Expenses'),
  tray('Add Feeding Tray Data'),
  sampling('Add Sampling Data'),
  harvest('Harvest & Partial'),
  close('Close Cycle'),
  water('Add Water Report'),
  vibrio('Add Microbiology Report');

  const QuickInputKind(this.title);
  final String title;
}

const _recordKinds = <QuickInputKind>[
  QuickInputKind.feed,
  QuickInputKind.treatment,
  QuickInputKind.expenses,
  QuickInputKind.tray,
  QuickInputKind.sampling,
  QuickInputKind.water,
  QuickInputKind.vibrio,
];

bool _allowsPreparation(QuickInputKind kind) => const {
  QuickInputKind.treatment,
  QuickInputKind.expenses,
  QuickInputKind.water,
  QuickInputKind.vibrio,
}.contains(kind);

String _recordTabLabel(QuickInputKind kind) => switch (kind) {
  QuickInputKind.feed => 'Feed',
  QuickInputKind.treatment => 'Treatment',
  QuickInputKind.expenses => 'Expenses',
  QuickInputKind.tray => 'Feeding Tray',
  QuickInputKind.sampling => 'Sampling',
  QuickInputKind.harvest => 'Harvest',
  QuickInputKind.water => 'Add Water Report',
  QuickInputKind.vibrio => 'Add Microbiology Report',
  QuickInputKind.close => 'Close Cycle',
};

void refreshQuickRecords(
  WidgetRef ref,
  String pondId, {
  bool refreshPondList = true,
}) {
  ref.read(dailyRecordRepositoryProvider).invalidatePond(pondId);
  ref.invalidate(dailyRecordDatesProvider);
  ref.invalidate(latestDailyRecordProvider);
  ref.invalidate(dailyRecordRowsProvider);
  ref.invalidate(pondsProvider);
  ref.invalidate(pondPreparationHistoryProvider(pondId));
  ref.invalidate(pondCurrentRecordHistoryProvider(pondId));
  ref.invalidate(trayFeedChoicesProvider);
  if (refreshPondList) ref.invalidate(quickPondsProvider);
  ref.invalidate(farmOverviewProvider);
  ref.invalidate(pondHistoryProvider(pondId));
  ref.invalidate(pondCyclesProvider(pondId));
  ref.invalidate(pondCycleHistoryProvider);
  ref.invalidate(pondInsightsProvider(pondId));
  ref.read(storeConsumptionRevisionProvider.notifier).changed();
  ref.invalidate(storeBatchUsageProvider);
}

class QuickInputScreen extends ConsumerStatefulWidget {
  const QuickInputScreen({
    super.key,
    required this.kind,
    this.initialPondId,
    this.initialDate,
    this.initialCycleId,
    this.initialRecordId,
    this.returnAfterSave = false,
  });
  final QuickInputKind kind;
  final String? initialPondId;
  final DateTime? initialDate;
  final String? initialCycleId;
  final String? initialRecordId;
  final bool returnAfterSave;
  @override
  ConsumerState<QuickInputScreen> createState() => _QuickInputScreenState();
}

class _QuickInputScreenState extends ConsumerState<QuickInputScreen>
    with SingleTickerProviderStateMixin, SessionDraftMixin<QuickInputScreen> {
  @override
  String get sessionDraftKey =>
      'quick-input/page/${widget.kind}/${widget.initialPondId}/${widget.initialDate}/${widget.initialCycleId}/${widget.initialRecordId}';
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<Set<String>>('visited', () => Set<String>.of(visited), (
      value,
    ) {
      visited
        ..clear()
        ..addAll(value);
    }),
  ];

  String? pondId;
  String? selectedFarmId;
  bool pondPickerOpen = false;
  final visited = <String>{};
  late final TabController sections;
  bool closeFlowOpen = false;
  bool closing = false;
  String? closeError;

  @override
  void initState() {
    super.initState();
    sections = TabController(
      length: _recordKinds.length,
      vsync: this,
      initialIndex: _recordKinds
          .indexOf(widget.kind)
          .clamp(0, _recordKinds.length - 1),
    )..addListener(_sectionChanged);
    pondId = widget.initialPondId;
    if (widget.kind == QuickInputKind.close) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) choosePondToClose();
      });
    } else if (widget.initialPondId == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) choosePond();
      });
    }
  }

  void _sectionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant QuickInputScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.kind != oldWidget.kind && widget.kind != QuickInputKind.close) {
      sections.index = _recordKinds
          .indexOf(widget.kind)
          .clamp(0, _recordKinds.length - 1);
    }
    if (widget.initialPondId != oldWidget.initialPondId ||
        widget.kind != oldWidget.kind) {
      pondId = widget.initialPondId;
      selectedFarmId = null;
      if (pondId == null && widget.kind != QuickInputKind.close) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) choosePond();
        });
      }
    }
  }

  @override
  void dispose() {
    sections.removeListener(_sectionChanged);
    sections.dispose();
    super.dispose();
  }

  Future<void> choosePondToClose() async {
    if (closeFlowOpen || closing) return;
    setState(() {
      closeFlowOpen = true;
      closeError = null;
    });
    try {
      final ponds = (await ref.read(
        quickPondsProvider.future,
      )).where((pond) => pond.active).toList();
      if (!mounted) return;
      if (ponds.isEmpty) {
        setState(
          () => closeError = 'No active pond cycle is available to close.',
        );
        return;
      }
      final selected = widget.initialPondId == null
          ? (await showPondSelection(context, activeOnly: true))?.pond
          : ponds.where((pond) => pond.id == widget.initialPondId).firstOrNull;
      if (widget.initialPondId != null && selected == null) {
        setState(
          () => closeError = 'This pond no longer has an active crop to close.',
        );
        return;
      }
      if (selected == null || !mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Close ${selected.name}?'),
          content: const Text(
            'Do you really want to close this pond? Warning: unsaved pond data may be lost, and you cannot add new records to this cycle. Saved pond data remains available.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Close Pond'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      setState(() => closing = true);
      await ref.read(quickInputRepositoryProvider).closeCycle(selected.id);
      if (!mounted) return;
      refreshQuickRecords(ref, selected.id);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${selected.name} cycle closed')));
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/farmer/home');
      }
    } catch (e) {
      if (mounted) setState(() => closeError = '$e');
    } finally {
      if (mounted) {
        setState(() {
          closeFlowOpen = false;
          closing = false;
        });
      }
    }
  }

  Future<void> choosePond({
    String? farmId,
    String? excludePondId,
    bool activeOnly = false,
  }) async {
    if (pondPickerOpen) return;
    pondPickerOpen = true;
    final kind = widget.kind;
    final initialPond = widget.initialPondId;
    try {
      final choice = await showPondSelection(
        context,
        farmId: farmId,
        excludePondId: excludePondId,
        activeOnly: activeOnly,
      );
      if (!mounted ||
          kind != widget.kind ||
          initialPond != widget.initialPondId ||
          choice == null) {
        return;
      }
      final current = (await ref.read(
        quickPondsProvider.future,
      )).where((pond) => pond.id == choice.pond.id).firstOrNull;
      if (!mounted ||
          kind != widget.kind ||
          initialPond != widget.initialPondId) {
        return;
      }
      if (current == null || !choice.matches(current)) {
        ref.invalidate(quickPondsProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This pond changed. Choose the pond again.'),
          ),
        );
        return;
      }
      setState(() {
        pondId = current.id;
        selectedFarmId = current.farmId;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not select this pond. Retry choosing a pond.'),
          ),
        );
      }
    } finally {
      pondPickerOpen = false;
      if (mounted &&
          (kind != widget.kind || initialPond != widget.initialPondId) &&
          widget.initialPondId == null &&
          widget.kind != QuickInputKind.close) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) choosePond();
        });
      }
    }
  }

  String pondLabel(QuickPond pond) {
    final choice = ref
        .watch(pondSelectionsProvider)
        .asData
        ?.value
        .where((row) => row.matches(pond))
        .firstOrNull;
    return choice?.label ??
        (pond.active ? pond.name : '${pond.name} - Not started');
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: RecordFormDesign.theme(Theme.of(context)),
    child: Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: AquaColors.brand,
        foregroundColor: Colors.white,
        leading: pageBackButton(context),
        title: Text(
          widget.kind == QuickInputKind.close ||
                  widget.kind == QuickInputKind.harvest
              ? widget.kind.title
              : _recordKinds[sections.index].title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
        ),
      ),
      body: SafeArea(
        child: widget.kind == QuickInputKind.close
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.task_alt_rounded,
                        size: 48,
                        color: AquaColors.brand,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Choose the pond you want to close.',
                        textAlign: TextAlign.center,
                      ),
                      if (closeError != null) QuickError(closeError!),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: closeFlowOpen || closing
                            ? null
                            : choosePondToClose,
                        child: Text(closing ? 'Closing…' : 'Choose pond'),
                      ),
                    ],
                  ),
                ),
              )
            : _recordBody(),
      ),
    ),
  );

  Widget _recordBody() {
    final snapshot = ref.watch(quickPondsProvider);
    final ponds = snapshot.asData?.value;
    if (ponds != null) return _pondContent(ponds);
    if (snapshot.hasError) {
      final error = snapshot.error;
      final databaseUpdateNeeded =
          error is PostgrestException &&
          (error.code == 'PGRST204' ||
              error.code == '42703' ||
              error.code == 'PGRST205');
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              databaseUpdateNeeded
                  ? 'Pond records need the latest database update. Ask the app administrator to apply the nursery shifting migration.'
                  : 'Could not load your ponds. Check your connection and try again.',
              textAlign: TextAlign.center,
            ),
            TextButton(
              onPressed: () => ref.invalidate(quickPondsProvider),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    return const Center(child: CircularProgressIndicator());
  }

  Widget _pondContent(List<QuickPond> ponds) {
    final available = ponds
        .where((pond) => !pond.closed || pond.supportsPreparation)
        .toList();
    if (available.isEmpty) {
      return EmptyState(
        title: 'No open ponds',
        detail: 'Create a pond or start a new cycle to add records.',
        action: FilledButton(
          onPressed: () => context.push('/farmer/quick-input/start-cycle'),
          child: const Text('Create Pond'),
        ),
      );
    }
    if (widget.initialPondId != null &&
        pondId == widget.initialPondId &&
        !available.any((pond) => pond.id == pondId)) {
      return EmptyState(
        title: 'Pond unavailable',
        detail: 'This pond is no longer available for feed records.',
        action: FilledButton(
          onPressed: () => choosePond(),
          child: const Text('Choose another pond'),
        ),
      );
    }
    final selected = available.where((pond) => pond.id == pondId).firstOrNull;
    if (selected != null) visited.add(selected.id);
    final farms = {for (final pond in available) pond.farmId: pond.farmName};
    final farmId =
        selected?.farmId ??
        selectedFarmId ??
        (farms.length == 1 ? farms.keys.single : null);
    final farmPonds = available
        .where((pond) => farmId == null || pond.farmId == farmId)
        .toList();
    final opened = available
        .where((pond) => visited.contains(pond.id))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('Farm:  ', style: TextStyle(fontSize: 14)),
                  Expanded(
                    child: farms.length == 1
                        ? Text(
                            farms.values.single,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AquaColors.ink,
                            ),
                          )
                        : DropdownButtonHideUnderline(
                            child: AquaDropdownButton<String>(
                              value: farmId,
                              isExpanded: true,
                              isDense: true,
                              hint: const Text(
                                'Choose Farm',
                                style: TextStyle(fontSize: 14),
                              ),
                              items: [
                                for (final farm in farms.entries)
                                  DropdownMenuItem(
                                    value: farm.key,
                                    child: Text(
                                      farm.value,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 14),
                                    ),
                                  ),
                              ],
                              onChanged: (id) {
                                setState(() {
                                  selectedFarmId = id;
                                  pondId = null;
                                });
                                choosePond(farmId: id);
                              },
                            ),
                          ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Text('Ponds:  ', style: TextStyle(fontSize: 14)),
                  Expanded(
                    child: DropdownButtonHideUnderline(
                      child: AquaDropdownButton<String>(
                        key: const ValueKey('quick-input-pond-selector'),
                        value: selected?.id,
                        isExpanded: true,
                        isDense: true,
                        hint: const Text(
                          'Choose Pond',
                          style: TextStyle(
                            fontSize: 14,
                            color: AquaColors.muted,
                          ),
                        ),
                        items: [
                          for (final pond in farmPonds)
                            DropdownMenuItem(
                              value: pond.id,
                              child: Text(
                                pondLabel(pond),
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: widget.kind == QuickInputKind.feed
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: AquaColors.ink,
                                ),
                              ),
                            ),
                        ],
                        onOpen: () => choosePond(farmId: farmId),
                        onChanged: (id) => setState(() {
                          pondId = id;
                          selectedFarmId = farmId;
                        }),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        if (selected == null)
          const Expanded(
            child: Align(
              alignment: Alignment(0, -.5),
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.touch_app_outlined,
                      size: 56,
                      color: AquaColors.brand,
                    ),
                    SizedBox(height: 14),
                    Text(
                      'Select Pond First',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: AquaColors.ink,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Select a pond to continue filling in data',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: AquaColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (selected != null && widget.kind != QuickInputKind.harvest)
          Material(
            color: Colors.white,
            child: TabBar(
              controller: sections,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicatorColor: AquaColors.brand,
              indicatorWeight: 3,
              labelColor: AquaColors.brand,
              unselectedLabelColor: AquaColors.muted,
              labelStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
              unselectedLabelStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w400,
              ),
              tabs: [
                for (final kind in _recordKinds)
                  Tab(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!selected.active && !_allowsPreparation(kind)) ...[
                          const Icon(Icons.lock_outline_rounded, size: 13),
                          const SizedBox(width: 5),
                        ],
                        Text(_recordTabLabel(kind)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (selected != null)
          Expanded(
            child: widget.kind == QuickInputKind.harvest
                ? _inputSection(
                    selected,
                    opened,
                    available,
                    QuickInputKind.harvest,
                  )
                : TabBarView(
                    controller: sections,
                    children: [
                      for (final kind in _recordKinds)
                        _inputSection(selected, opened, available, kind),
                    ],
                  ),
          ),
      ],
    );
  }

  Widget _inputSection(
    QuickPond selected,
    List<QuickPond> opened,
    List<QuickPond> available,
    QuickInputKind kind,
  ) => _KeepAliveInputSection(
    key: ValueKey(kind),
    child: IndexedStack(
      index: opened.indexWhere((pond) => pond.id == selected.id),
      sizing: StackFit.expand,
      children: [
        for (final pond in opened)
          KeyedSubtree(
            key: ValueKey(
              '${pond.id}:${pond.data['current_crop_id'] ?? pond.data['preparation_id'] ?? 'ready'}',
            ),
            child: Column(
              children: [
                if (!pond.active &&
                    _allowsPreparation(kind) &&
                    pond.supportsPreparation)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE7F0F9),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'Before stocking · Pond preparation\nThese records will be included in the next cycle.',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.6,
                        color: Color(0xFF254966),
                      ),
                    ),
                  ),
                Expanded(child: _pondForm(pond, kind, available)),
              ],
            ),
          ),
      ],
    ),
  );

  Widget _pondForm(
    QuickPond pond,
    QuickInputKind kind,
    List<QuickPond> available,
  ) {
    if (!pond.active && !_allowsPreparation(kind)) {
      return PondInputStockingLock(
        name: _recordTabLabel(kind),
        onStartCycle: () =>
            context.push('/farmer/quick-input/start-cycle?pond=${pond.id}'),
      );
    }
    if (!pond.active && !pond.supportsPreparation) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Apply the Pond Preparation database update to add records before stocking.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final selectedHistoryDay =
        pond.id == widget.initialPondId && kind == widget.kind
        ? widget.initialDate
        : null;
    var inputPond = pond;
    if (selectedHistoryDay != null && widget.initialCycleId != null) {
      final cycles = ref.watch(pondCyclesProvider(pond.id));
      if (cycles.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      if (cycles.hasError) {
        return Center(
          child: TextButton(
            onPressed: () => ref.invalidate(pondCyclesProvider(pond.id)),
            child: const Text('Could not load this cycle. Retry'),
          ),
        );
      }
      final cycle = cycles.value
          ?.where((item) => item.id == widget.initialCycleId)
          .firstOrNull;
      if (cycle == null ||
          !cycle.isRunning ||
          !DateUtils.isSameDay(pond.stockingDate, cycle.stockingDate)) {
        return const EmptyState(
          title: 'Cycle unavailable',
          detail: 'Return to History and refresh this pond.',
        );
      }
      inputPond = QuickPond({...pond.data, 'current_crop_id': cycle.id});
    }
    final VoidCallback? onSaved =
        selectedHistoryDay != null && widget.returnAfterSave
        ? () => Navigator.of(context).pop(true)
        : null;
    if (kind == QuickInputKind.feed) {
      return QuickFeedForm(
        pond: inputPond,
        initialDate: selectedHistoryDay,
        onSaved: onSaved,
      );
    }
    if (kind == QuickInputKind.expenses) {
      return OtherExpensesForm(
        pond: inputPond,
        initialDate: selectedHistoryDay,
        onSaved: onSaved,
      );
    }
    return QuickRecordForm(
      pond: inputPond,
      kind: kind,
      initialDate: selectedHistoryDay,
      initialRecordId: selectedHistoryDay != null
          ? widget.initialRecordId
          : null,
      onSaved: onSaved,
      onAddOtherPond: () =>
          choosePond(activeOnly: true, excludePondId: pond.id),
    );
  }
}

class _KeepAliveInputSection extends StatefulWidget {
  const _KeepAliveInputSection({super.key, required this.child});

  final Widget child;

  @override
  State<_KeepAliveInputSection> createState() => _KeepAliveInputSectionState();
}

class _KeepAliveInputSectionState extends State<_KeepAliveInputSection>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class QuickError extends StatelessWidget {
  const QuickError(this.message, {super.key});
  final String message;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      message.replaceFirst('FormatException: ', ''),
      style: const TextStyle(color: AquaColors.danger),
    ),
  );
}

/// Cycle-only inputs remain discoverable and explain the stocking requirement.
class PondInputStockingLock extends StatelessWidget {
  const PondInputStockingLock({
    super.key,
    required this.name,
    required this.onStartCycle,
  });
  final String name;
  final VoidCallback onStartCycle;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
    child: Column(
      children: [
        Container(
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Color(0xFFEAF0F0),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.lock_outline_rounded,
            color: AquaColors.muted,
            size: 24,
          ),
        ),
        const SizedBox(height: 18),
        Text(
          '$name is available after stocking',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        Text(
          'Start the cycle and add stocking details to record ${name.toLowerCase()}.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 12,
            height: 1.7,
            color: AquaColors.muted,
          ),
        ),
        const SizedBox(height: 22),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onStartCycle,
              child: const Text('Start Cycle'),
            ),
          ),
        ),
      ],
    ),
  );
}
