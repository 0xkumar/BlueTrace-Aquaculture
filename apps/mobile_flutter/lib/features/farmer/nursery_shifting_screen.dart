import '../../core/widgets/session_draft.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme.dart';
import '../../core/data/nursery_shifting_repository.dart';
import '../../core/data/demo_nursery_commit.dart';
import '../../core/data/pond_overview_repository.dart';
import '../../core/data/quick_input_repository.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/domain/nursery_shift_measurements.dart';
import '../../core/widgets/aqua_dropdown.dart';
import '../../core/widgets/page_navigation.dart';
import 'compact_record_controls.dart';
import 'farmer_screens.dart' show pondInsightsProvider;
import 'pond_page_design.dart';
import 'record_form_focus.dart';
import 'quick_input_screen.dart' show refreshQuickRecords;

const _brand = AquaColors.brand;
const _ink = AquaColors.ink;
const _pale = AquaColors.brandSoft;

enum _ShrimpSizeUnit { grams, count }

class NurseryShiftingScreen extends ConsumerStatefulWidget {
  const NurseryShiftingScreen({super.key, required this.pondId});

  final String pondId;

  @override
  ConsumerState<NurseryShiftingScreen> createState() =>
      _NurseryShiftingScreenState();
}

class _NurseryShiftingScreenState extends ConsumerState<NurseryShiftingScreen>
    with SessionDraftMixin<NurseryShiftingScreen> {
  @override
  String get sessionDraftKey => 'nursery/${widget.pondId}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    '_shrimpSize': _shrimpSize,
    '_totalWeight': _totalWeight,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<_ShrimpSizeUnit>(
      '_sizeUnit',
      () => _sizeUnit,
      (value) => _sizeUnit = value,
    ),
    SessionDraftValue<DateTime>('_date', () => _date, (value) => _date = value),
    SessionDraftValue<String?>(
      '_existingPondId',
      () => _existingPondId,
      (value) => _existingPondId = value,
    ),
    SessionDraftValue<String>(
      '_requestId',
      () => _requestId,
      (value) => _requestId = value,
    ),
    SessionDraftValue<bool>(
      '_saveUncertain',
      () => _saveUncertain,
      (value) => _saveUncertain = value,
    ),
  ];

  final _shrimpSize = TextEditingController();
  final _totalWeight = TextEditingController();
  _ShrimpSizeUnit _sizeUnit = _ShrimpSizeUnit.grams;
  DateTime _date = DateUtils.dateOnly(DateTime.now());
  String? _existingPondId;
  String _requestId = const Uuid().v4();
  String? _error;
  bool _saving = false;
  bool _saveUncertain = false;

  @override
  void dispose() {
    _shrimpSize.dispose();
    _totalWeight.dispose();
    super.dispose();
  }

  void _edited() {
    _saveUncertain = false;
    _requestId = const Uuid().v4();
    setState(() => _error = null);
  }

  Future<void> _pickDate(QuickPond pond) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final today = DateUtils.dateOnly(DateTime.now());
    final first = DateUtils.dateOnly(pond.firstRecordDate!);
    if (first.isAfter(today)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'This pond can be shifted starting ${DateFormat('d MMM yyyy').format(first)}.',
          ),
        ),
      );
      return;
    }
    final selected = await showDatePicker(
      context: context,
      initialDate: _date.isBefore(first) ? first : _date,
      firstDate: first,
      lastDate: today,
    );
    if (selected != null && mounted) {
      _edited();
      setState(() => _date = selected);
    }
  }

  int? get _calculatedShrimp {
    final size = double.tryParse(_shrimpSize.text.trim());
    final weight = double.tryParse(_totalWeight.text.trim());
    return NurseryShiftMeasurements.calculateShrimp(
      weightKg: weight,
      shrimpSize: size,
      sizeUnit: _sizeUnit == _ShrimpSizeUnit.grams ? 'g' : 'count',
    );
  }

  NurseryShiftRequest _request() {
    if (_existingPondId == null) {
      throw const FormatException('Choose the destination pond.');
    }
    final size = double.tryParse(_shrimpSize.text.trim());
    if (size == null || !size.isFinite || size <= 0) {
      throw const FormatException(
        'Enter a valid shrimp size in grams or count/kg.',
      );
    }
    final weight = double.tryParse(_totalWeight.text.trim());
    if (weight == null || !weight.isFinite || weight <= 0) {
      throw const FormatException('Enter the total shrimp weight in kg.');
    }
    final amount = _calculatedShrimp;
    if (amount == null) {
      throw const FormatException(
        'Calculated shrimp must be between 1 and 1,00,00,00,000. Check the size and total weight.',
      );
    }
    final request = NurseryShiftRequest(
      requestId: _requestId,
      sourcePondId: widget.pondId,
      shiftDate: _date,
      shiftedPl: amount,
      shiftedWeightKg: weight,
      shrimpSizeValue: size,
      shrimpSizeUnit: _sizeUnit == _ShrimpSizeUnit.grams ? 'g' : 'count',
      destinationPondId: _existingPondId,
    );
    request.validate();
    return request;
  }

  bool _canReceiveShift(
    QuickPond destination,
    QuickPond source,
    List<QuickPond> destinations,
  ) {
    if (destination.active) return false;
    // Older nursery transfers retain the previous destination's closed row.
    // Its running successor has the same normalized name and cannot receive
    // another transfer, even if that older closed row is selected.
    bool isRunningSuccessor(QuickPond pond) =>
        pond.active &&
        pond.farmId == destination.farmId &&
        pond.name.trim().toLowerCase() == destination.name.trim().toLowerCase();
    return !isRunningSuccessor(source) && !destinations.any(isRunningSuccessor);
  }

  Future<void> _showCloseFirstDialog(QuickPond destination) async {
    final close = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Close this pond crop first'),
        titleTextStyle: PondPageDesign.section,
        contentTextStyle: PondPageDesign.value,
        content: Text(
          '${destination.name} still has an active crop. Close that crop manually before shifting shrimp here. Its feed, reports and harvest records will remain in Pond History. Then return and review the transfer again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Open Close Cycle'),
          ),
        ],
      ),
    );
    if (close == true && mounted) {
      await context.push('/farmer/quick-input/close?pond=${destination.id}');
      if (mounted) ref.invalidate(quickPondsProvider);
    }
  }

  Future<void> _review(QuickPond source, List<QuickPond> sameFarmPonds) async {
    if (_saving) return;
    FocusManager.instance.primaryFocus?.unfocus();
    NurseryShiftRequest request;
    try {
      request = _request();
      final destination = sameFarmPonds
          .where((pond) => pond.id == request.destinationPondId)
          .firstOrNull;
      if (!_saveUncertain &&
          (destination == null ||
              !_canReceiveShift(destination, source, sameFarmPonds))) {
        throw const FormatException(
          'Choose a pond with no running cycle. Refresh the pond list if its cycle has just closed.',
        );
      }
      if (!_saveUncertain &&
          request.shiftDate.isBefore(source.firstRecordDate!)) {
        throw FormatException(
          'Choose a shifting date on or after ${DateFormat('d MMM yyyy').format(source.firstRecordDate!)}.',
        );
      }
    } on FormatException catch (error) {
      setState(() => _error = error.message);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final repo = ref.read(nurseryShiftingRepositoryProvider);
      // An already confirmed save may have committed before its response was
      // lost. Replay its unchanged request before any fresh stock validation.
      if (!_saveUncertain) {
        final preview = await repo.preview(request);
        if (!mounted) return;
        final destination = sameFarmPonds
            .where((pond) => pond.id == request.destinationPondId)
            .firstOrNull;
        if (preview.destinationNeedsClose) {
          if (destination == null) {
            throw const FormatException(
              'This pond needs to be closed before transfer. Refresh the pond list.',
            );
          }
          await _showCloseFirstDialog(destination);
          return;
        }
        final confirmed = await _confirmPreview(
          source: source,
          destinationName: destination?.name ?? 'Selected pond',
          shrimpSize: double.parse(_shrimpSize.text.trim()),
          shiftedWeightKg: double.parse(_totalWeight.text.trim()),
          sizeUnit: _sizeUnit,
          shiftedPl: request.shiftedPl,
          shiftDate: request.shiftDate,
          preview: preview,
        );
        if (confirmed != true || !mounted) return;
      }
      final consumption = ref.read(storeConsumptionRevisionProvider.notifier);
      _saveUncertain = true;
      final destinationId = await submitSessionDraft(
        () => repo.saveShift(request),
      );
      _saveUncertain = false;
      consumption.changed();
      if (!mounted) return;
      refreshQuickRecords(ref, widget.pondId);
      ref.invalidate(pondInsightsProvider(destinationId));
      ref.invalidate(pondCropFeedBreakdownProvider(widget.pondId));
      ref.invalidate(pondCropFeedBreakdownProvider(destinationId));
      ref.invalidate(pondShiftedOutPlProvider(widget.pondId));
      ref.invalidate(pondShiftedOutPlProvider(destinationId));
      ref.invalidate(nurseryTransfersProvider(widget.pondId));
      ref.invalidate(nurseryTransferHistoryProvider(widget.pondId));
      ref.invalidate(nurseryTransferHistoryProvider(destinationId));
      refreshQuickRecords(ref, destinationId);
      _shrimpSize.clear();
      _totalWeight.clear();
      setState(() {
        _sizeUnit = _ShrimpSizeUnit.grams;
        _existingPondId = null;
        _date = DateUtils.dateOnly(DateTime.now());
        _requestId = const Uuid().v4();
      });
      clearSessionDraft();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Shrimp shifted to the destination pond'),
          action: SnackBarAction(
            label: 'Open pond',
            onPressed: () => context.push('/farmer/pond/$destinationId'),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        // Only an explicit database error proves the RPC rolled back. A
        // gateway error can arrive after commit and still needs a safe replay.
        if ((error is PostgrestException &&
                RegExp(r'^[0-9A-Z]{5}$').hasMatch(error.code ?? '')) ||
            (ref.read(nurseryShiftingRepositoryProvider).demo &&
                error is FormatException &&
                error is! PendingDemoNurseryCommit)) {
          _saveUncertain = false;
        }
        _error = switch (error) {
          FormatException e => e.message,
          PostgrestException e when e.code == '42501' =>
            'Only the farm owner can shift shrimp between these ponds.',
          PostgrestException e when e.code == '22023' => e.message,
          PostgrestException e when e.code == '23505' =>
            'A pond with this name already exists. Choose another name.',
          _ =>
            _saveUncertain
                ? 'Could not confirm the transfer. Retry to check its result.'
                : 'Could not complete the transfer. Check your connection and try again.',
        };
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool?> _confirmPreview({
    required QuickPond source,
    required String destinationName,
    required int shiftedPl,
    required double shrimpSize,
    required double shiftedWeightKg,
    required _ShrimpSizeUnit sizeUnit,
    required DateTime shiftDate,
    required NurseryShiftPreview preview,
  }) {
    final count = NumberFormat.decimalPattern('en_IN');
    final amount = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 2,
    );
    final percent = NumberFormat('0.##').format(preview.sharePercent);
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (reviewContext) => Scaffold(
          backgroundColor: AquaColors.background,
          appBar: AppBar(
            backgroundColor: AquaColors.background,
            foregroundColor: _ink,
            surfaceTintColor: Colors.transparent,
            leading: BackButton(
              onPressed: () => Navigator.pop(reviewContext, false),
            ),
            title: const Text(
              'Review nursery shift',
              style: PondPageDesign.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          body: SafeArea(
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                PondPageCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${source.name} to $destinationName',
                        style: PondPageDesign.section,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${source.farmName} · ${DateFormat('d MMMM yyyy').format(shiftDate)}',
                        style: PondPageDesign.secondary,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                const PondPageSection('Shrimp transfer'),
                const SizedBox(height: 10),
                PondPageCard(
                  child: Column(
                    children: [
                      PondPageLine(
                        'Shrimp to shift',
                        count.format(shiftedPl),
                        emphasize: true,
                      ),
                      PondPageLine(
                        'Shrimp size',
                        '${NumberFormat('0.###').format(shrimpSize)} ${sizeUnit == _ShrimpSizeUnit.grams ? 'g/shrimp' : 'shrimp/kg'}',
                      ),
                      PondPageLine(
                        'Weight to shift',
                        '${NumberFormat('0.###').format(shiftedWeightKg)} kg',
                      ),
                      PondPageLine(
                        'Original source stocking',
                        count.format(preview.originalStockedPl),
                      ),
                      PondPageLine(
                        'Available before this shift',
                        count.format(preview.sourceRemainingBefore),
                      ),
                      PondPageLine('Share of original stocking', '$percent%'),
                      PondPageLine(
                        'Source remaining after shift',
                        count.format(preview.sourceRemainingAfter),
                        last: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                const PondPageSection('Feed & costs carried'),
                const SizedBox(height: 10),
                PondPageCard(
                  child: Column(
                    children: [
                      PondPageLine(
                        'Feed carried',
                        '${NumberFormat('0.###').format(preview.inheritedFeedKg)} kg',
                      ),
                      PondPageLine(
                        'Feed cost',
                        amount.format(preview.inheritedFeedCostRupees),
                      ),
                      PondPageLine(
                        'PL cost',
                        amount.format(preview.inheritedPlCostRupees),
                      ),
                      PondPageLine(
                        'Transport cost',
                        amount.format(preview.inheritedTransportCostRupees),
                      ),
                      PondPageLine(
                        'Treatment cost',
                        amount.format(preview.inheritedApplicationCostRupees),
                      ),
                      PondPageLine(
                        'Other costs',
                        amount.format(preview.inheritedOtherCostRupees),
                        last: true,
                      ),
                      const Divider(height: 20, color: AquaColors.line),
                      PondPageLine(
                        'Total cost carried',
                        amount.format(preview.inheritedTotalCostRupees),
                        emphasize: true,
                        last: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _notice(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Culture continues at DOC ${preview.docOnShiftDate}',
                        style: PondPageDesign.label,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'Destination feed can be recorded on ${DateFormat('d MMM yyyy').format(shiftDate)} at DOC ${preview.docOnShiftDate}.',
                        style: PondPageDesign.secondary,
                      ),
                      Text(
                        'The next day is DOC ${preview.docNextDay}.',
                        style: PondPageDesign.secondary,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Recommendation: check the shrimp count before shifting. The listed feed and costs move from the source pond’s accounting to the destination. Original feed records stay visible in the source history.',
                  style: PondPageDesign.secondary,
                ),
              ],
            ),
          ),
          bottomNavigationBar: _footer(
            FilledButton.icon(
              key: const ValueKey('confirm-nursery-shift'),
              onPressed: () => Navigator.pop(reviewContext, true),
              style: _primary,
              icon: const Icon(Icons.check, size: 19),
              label: const Text('Confirm shift'),
            ),
            viewportContext: reviewContext,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ponds = ref.watch(quickPondsProvider);
    final source = ponds.asData?.value
        .where((pond) => pond.id == widget.pondId)
        .firstOrNull;
    final destinations = source == null
        ? <QuickPond>[]
        : ponds.asData!.value
              .where(
                (pond) => pond.farmId == source.farmId && pond.id != source.id,
              )
              .toList();
    final selectedDestination = destinations
        .where((pond) => pond.id == _existingPondId)
        .firstOrNull;
    final canReview =
        _saveUncertain ||
        source != null &&
            selectedDestination != null &&
            _canReceiveShift(selectedDestination, source, destinations);
    return RecordFormFocus(
      child: Scaffold(
        backgroundColor: AquaColors.background,
        appBar: AppBar(
          leading: pageBackButton(context),
          backgroundColor: AquaColors.background,
          foregroundColor: _ink,
          surfaceTintColor: Colors.transparent,
          title: const Text(
            'Nursery Shifting',
            style: PondPageDesign.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: SafeArea(
          child: switch (ponds) {
            AsyncError(:final error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      error is PostgrestException &&
                              (error.code == 'PGRST204' ||
                                  error.code == 'PGRST205' ||
                                  error.code == '42703')
                          ? 'Nursery Shifting needs the latest database migration before ponds can load.'
                          : 'Could not load ponds. Check your connection and try again.',
                      textAlign: TextAlign.center,
                    ),
                    TextButton(
                      onPressed: () => ref.invalidate(quickPondsProvider),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
            _ when source == null && ponds.isLoading => const Center(
              child: CircularProgressIndicator(),
            ),
            _ when source == null => const Center(
              child: Text('Pond not found.'),
            ),
            _ when !source.active && !_saveUncertain => const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Start an active crop before shifting shrimp to another pond.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            _ => _content(source, destinations),
          },
        ),
        bottomNavigationBar: source != null && (source.active || _saveUncertain)
            ? _footer(
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          _error!,
                          style: PondPageDesign.secondary.copyWith(
                            color: AquaColors.danger,
                          ),
                        ),
                      ),
                    FilledButton.icon(
                      key: const ValueKey('review-nursery-shift'),
                      onPressed: _saving || !canReview
                          ? null
                          : () => _review(source, destinations),
                      style: _primary,
                      icon: const Icon(Icons.arrow_forward, size: 19),
                      label: Text(
                        _saving
                            ? 'Checking…'
                            : _saveUncertain
                            ? 'Retry transfer'
                            : 'Review transfer',
                      ),
                    ),
                  ],
                ),
              )
            : null,
      ),
    );
  }

  Widget _content(QuickPond source, List<QuickPond> destinations) {
    final menuDestinations = [
      ...destinations.where(
        (pond) => _canReceiveShift(pond, source, destinations),
      ),
      ...destinations.where(
        (pond) => !_canReceiveShift(pond, source, destinations),
      ),
    ];
    final transfers = ref.watch(nurseryTransfersProvider(widget.pondId));
    final sourceInsights = ref.watch(pondInsightsProvider(widget.pondId));
    final availablePl = sourceInsights.asData?.value.availablePl;
    final origin = source.cultureOriginDate;
    final doc = origin == null
        ? null
        : _date.difference(DateUtils.dateOnly(origin)).inDays;
    final selectedDestination = destinations
        .where((pond) => pond.id == _existingPondId)
        .firstOrNull;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: [
        PondPageCard(
          child: Row(
            children: [
              const Icon(Icons.water_outlined, color: _brand, size: 23),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('From ${source.name}', style: PondPageDesign.section),
                    const SizedBox(height: 4),
                    Text(
                      '${source.farmName}${doc == null ? '' : ' · DOC $doc'}',
                      style: PondPageDesign.secondary,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      availablePl != null
                          ? '${NumberFormat.decimalPattern('en_IN').format(availablePl)} PL available'
                          : sourceInsights.isLoading
                          ? 'Checking available PL…'
                          : 'Available PL will be checked during review',
                      key: const ValueKey('shift-source-available'),
                      style: PondPageDesign.secondary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const PondPageSection('Destination pond'),
        const SizedBox(height: 10),
        AquaDropdownFormField<String>(
          key: const ValueKey('shift-existing-pond'),
          initialValue: _existingPondId,
          isExpanded: true,
          itemHeight: null,
          style: PondPageDesign.value,
          decoration: CompactRecordControls.input('Select pond'),
          items: [
            for (final pond in menuDestinations)
              DropdownMenuItem(
                value: pond.id,
                enabled: _canReceiveShift(pond, source, destinations),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pond.name,
                        style: PondPageDesign.value.copyWith(
                          color: _canReceiveShift(pond, source, destinations)
                              ? _ink
                              : const Color(0xFFA3ADB0),
                        ),
                      ),
                      Text(
                        !_canReceiveShift(pond, source, destinations)
                            ? 'Running cycle · unavailable'
                            : pond.closed
                            ? 'Closed · ${pond.stockingDate == null ? 'date unavailable' : DateFormat('d MMM yy').format(pond.stockingDate!)} – ${pond.closedAt == null ? 'date unavailable' : DateFormat('d MMM yy').format(pond.closedAt!)}'
                            : 'No running cycle',
                        style: PondPageDesign.secondary.copyWith(
                          color: _canReceiveShift(pond, source, destinations)
                              ? AquaColors.muted
                              : const Color(0xFFA3ADB0),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          selectedItemBuilder: (context) => [
            for (final pond in menuDestinations)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  pond.name,
                  overflow: TextOverflow.ellipsis,
                  style: PondPageDesign.value,
                ),
              ),
          ],
          onChanged: _saving || _saveUncertain
              ? null
              : (value) {
                  FocusManager.instance.primaryFocus?.unfocus();
                  _edited();
                  setState(() => _existingPondId = value);
                },
        ),
        const SizedBox(height: 6),
        Text(
          destinations.isEmpty
              ? 'Add another pond before shifting shrimp.'
              : !destinations.any(
                  (pond) => _canReceiveShift(pond, source, destinations),
                )
              ? 'All destination ponds have running cycles. Close a destination cycle before shifting.'
              : selectedDestination == null ||
                    !_canReceiveShift(selectedDestination, source, destinations)
              ? 'Running ponds are disabled. Select a pond with no running cycle.'
              : 'A new cycle will start in ${selectedDestination.name}.',
          style: PondPageDesign.secondary,
        ),
        const SizedBox(height: 16),
        const Text('Shifting date', style: PondPageDesign.label),
        const SizedBox(height: 7),
        OutlinedButton.icon(
          key: const ValueKey('shift-date'),
          onPressed: _saving || _saveUncertain ? null : () => _pickDate(source),
          icon: const Icon(Icons.calendar_today_outlined, size: 18),
          label: Text(DateFormat('d MMMM yyyy').format(_date)),
          style: CompactRecordControls.date,
        ),
        const SizedBox(height: 16),
        const Text('Shrimp size', style: PondPageDesign.label),
        const SizedBox(height: 7),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('shift-shrimp-size'),
                controller: _shrimpSize,
                enabled: !_saving && !_saveUncertain,
                style: PondPageDesign.value,
                onChanged: (_) => _edited(),
                textInputAction: TextInputAction.next,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: CompactRecordControls.input(''),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 114,
              child: AquaDropdownFormField<_ShrimpSizeUnit>(
                key: const ValueKey('shift-size-unit'),
                initialValue: _sizeUnit,
                isExpanded: true,
                style: PondPageDesign.value,
                decoration: CompactRecordControls.input(''),
                items: const [
                  DropdownMenuItem(
                    value: _ShrimpSizeUnit.grams,
                    child: Text('gms'),
                  ),
                  DropdownMenuItem(
                    value: _ShrimpSizeUnit.count,
                    child: Text('count'),
                  ),
                ],
                onChanged: _saving || _saveUncertain
                    ? null
                    : (value) {
                        if (value == null) return;
                        FocusManager.instance.primaryFocus?.unfocus();
                        _edited();
                        setState(() => _sizeUnit = value);
                      },
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          _sizeUnit == _ShrimpSizeUnit.grams
              ? 'Average weight of one shrimp in grams'
              : 'Number of shrimp per kilogram',
          style: PondPageDesign.secondary,
        ),
        const SizedBox(height: 16),
        _field(
          key: const ValueKey('shift-total-weight'),
          controller: _totalWeight,
          label: 'Total shrimp weight shifted',
          suffix: 'kg',
        ),
        const SizedBox(height: 16),
        PondPageCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Total shrimp shifted', style: PondPageDesign.label),
              const SizedBox(height: 6),
              Text(
                _calculatedShrimp == null
                    ? '—'
                    : '${NumberFormat.decimalPattern('en_IN').format(_calculatedShrimp)} shrimp',
                key: const ValueKey('shift-calculated-shrimp'),
                style: PondPageDesign.section,
              ),
              const SizedBox(height: 4),
              const Text(
                'Calculated automatically · rounded to the nearest shrimp',
                style: PondPageDesign.secondary,
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        PondPageSection(
          'Current cycle transfers',
          meta: transfers.asData == null
              ? null
              : '${transfers.asData!.value.length} ${transfers.asData!.value.length == 1 ? 'transfer' : 'transfers'}',
        ),
        const SizedBox(height: 10),
        switch (transfers) {
          AsyncLoading() => const Center(child: CircularProgressIndicator()),
          AsyncError(:final error) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                error is FormatException
                    ? error.message
                    : 'Could not load transfers. Check your connection and try again.',
                style: PondPageDesign.secondary.copyWith(
                  color: AquaColors.danger,
                ),
              ),
              TextButton(
                onPressed: () =>
                    ref.invalidate(nurseryTransfersProvider(widget.pondId)),
                child: const Text('Retry'),
              ),
            ],
          ),
          AsyncData(value: final records) when records.isEmpty => const Text(
            'No transfers recorded in this cycle.',
            style: PondPageDesign.secondary,
          ),
          AsyncData(value: final records) => Column(
            children: [
              for (final record in records)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: PondPageCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                '${record.sourcePondName} to ${record.destinationPondName}',
                                style: PondPageDesign.section,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              DateFormat('d MMM yyyy').format(record.shiftDate),
                              style: PondPageDesign.secondary,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${NumberFormat.decimalPattern('en_IN').format(record.plShifted)} shrimp ${record.isIncomingFor(widget.pondId) ? 'received' : 'shifted'} · ${NumberFormat('0.###').format(record.inheritedFeedKg)} kg feed carried',
                          style: PondPageDesign.secondary,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        },
      ],
    );
  }

  static ButtonStyle get _primary => FilledButton.styleFrom(
    backgroundColor: _brand,
    foregroundColor: Colors.white,
    minimumSize: const Size.fromHeight(44),
    textStyle: PondPageDesign.label,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
  );

  Widget _footer(Widget button, {BuildContext? viewportContext}) => Container(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: AquaColors.line)),
    ),
    padding: EdgeInsets.fromLTRB(
      16,
      12,
      16,
      12 + MediaQuery.viewInsetsOf(viewportContext ?? context).bottom,
    ),
    child: SafeArea(top: false, child: button),
  );

  Widget _notice(Widget child) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: _pale,
      borderRadius: BorderRadius.circular(8),
    ),
    child: child,
  );

  Widget _field({
    required Key key,
    required TextEditingController controller,
    required String label,
    String? suffix,
    TextInputAction action = TextInputAction.done,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: PondPageDesign.label),
      const SizedBox(height: 7),
      TextField(
        key: key,
        controller: controller,
        enabled: !_saving && !_saveUncertain,
        style: PondPageDesign.value,
        onChanged: (_) => _edited(),
        textInputAction: action,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: CompactRecordControls.input('').copyWith(
          hintText: null,
          suffixText: suffix,
          suffixStyle: PondPageDesign.secondary,
        ),
      ),
    ],
  );
}
