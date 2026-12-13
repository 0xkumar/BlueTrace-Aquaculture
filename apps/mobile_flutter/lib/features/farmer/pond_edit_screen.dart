import '../../core/widgets/session_draft.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/theme.dart';
import '../../core/data/pond_edit_repository.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/data/quick_input_repository.dart';
import '../../core/data/seed_repository.dart';
import '../../core/data/store_pl_repository.dart';
import '../../core/domain/pond_measurements.dart';
import '../../core/domain/pond_location.dart';
import 'pond_boundary_field.dart';
import 'pond_form_controls.dart';
import '../../core/domain/pond_boundary.dart';
import '../../core/widgets/aqua_dropdown.dart';
import 'compact_record_controls.dart';
import 'record_form_focus.dart';

String _editError(Object error, String fallback) => switch (error) {
  FormatException() => error.message,
  PostgrestException() => error.message,
  _ => fallback,
};

void _refreshEditInputs(WidgetRef ref, PondEditContext current) {
  ref.invalidate(quickPondsProvider);
  ref.invalidate(seedStocksProvider(current.pondId));
  ref.invalidate(storePlBalanceProvider(current.farmId));
}

class EditPondScreen extends ConsumerStatefulWidget {
  const EditPondScreen({super.key, required this.pondId});
  final String pondId;

  @override
  ConsumerState<EditPondScreen> createState() => _EditPondScreenState();
}

class _EditPondScreenState extends ConsumerState<EditPondScreen>
    with SessionDraftMixin<EditPondScreen> {
  @override
  String get sessionDraftKey => 'pond/edit/${widget.pondId}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'name': name,
    'area': area,
    'depth': depth,
    'location': location,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<PondBoundary?>(
      'mapBoundary',
      () => mapBoundary,
      (value) => mapBoundary = value,
    ),
    SessionDraftValue<PondLocation?>(
      'locationPin',
      () => locationPin,
      (value) => locationPin = value,
    ),
    SessionDraftValue<String>(
      'areaUnit',
      () => areaUnit,
      (value) => areaUnit = value,
    ),
    SessionDraftValue<String>(
      'depthUnit',
      () => depthUnit,
      (value) => depthUnit = value,
    ),
  ];
  @override
  bool get sessionDraftReady => !loading && current != null;

  final name = TextEditingController();
  final area = TextEditingController();
  final depth = TextEditingController();
  final location = TextEditingController();
  PondEditContext? current;
  String areaUnit = 'acre', depthUnit = 'feet';
  String? error;
  PondLocation? locationPin;
  PondBoundary? mapBoundary;
  bool loading = true, busy = false;
  int loadRevision = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(covariant EditPondScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pondId != widget.pondId) {
      saveSessionDraft();
      loading = true;
      initializeSessionDraft(ref.read(sessionDraftStoreProvider));
      load();
    }
  }

  @override
  void dispose() {
    name.dispose();
    area.dispose();
    depth.dispose();
    location.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final revision = ++loadRevision;
    final repository = ref.read(pondEditRepositoryProvider);
    setState(() {
      loading = true;
      current = null;
      error = null;
    });
    try {
      final value = await repository.context(widget.pondId);
      if (!mounted ||
          revision != loadRevision ||
          !identical(repository, ref.read(pondEditRepositoryProvider))) {
        return;
      }
      final pond = value.pond;
      setState(() {
        current = value;
        name.text = pond['name'] as String;
        areaUnit = pond['area_unit'] as String? ?? 'acre';
        if (!['acre', 'hectare'].contains(areaUnit)) areaUnit = 'acre';
        depthUnit = pond['depth_unit'] as String? ?? 'feet';
        if (!['feet', 'meters'].contains(depthUnit)) depthUnit = 'feet';
        final pondArea =
            (pond['area'] as num?)?.toDouble() ??
            (pond['area_square_meters'] as num? ?? 0).toDouble() /
                (areaUnit == 'acre'
                    ? PondMeasurements.squareMetersPerAcre
                    : 10000);
        area.text = pondArea > 0 ? pondArea.toStringAsFixed(2) : '';
        final pondDepth =
            (pond['depth'] as num?)?.toDouble() ??
            ((pond['depth_meters'] as num?)?.toDouble() == null
                ? null
                : (pond['depth_meters'] as num).toDouble() /
                      (depthUnit == 'feet'
                          ? PondMeasurements.metersPerFoot
                          : 1));
        depth.text = pondDepth?.toString() ?? '';
        location.text = pond['location_text'] as String? ?? '';
        locationPin = PondLocation.fromRow(pond);
        mapBoundary = PondBoundary.locationFromRow(pond);
        loading = false;
        loadedSessionDraft();
      });
    } catch (exception) {
      if (mounted && revision == loadRevision) {
        setState(
          () => error = _editError(
            exception,
            'Could not load pond details. Please retry.',
          ),
        );
      }
    } finally {
      if (mounted && revision == loadRevision) setState(() => loading = false);
    }
  }

  Future<void> save() async {
    if (busy || current == null) return;
    FocusScope.of(context).unfocus();
    final selected = current!;
    late PondDetailsDraft draft;
    try {
      draft = PondDetailsDraft(
        pondId: widget.pondId,
        name: name.text,
        area: PondMeasurements.parseArea(area.text),
        areaUnit: areaUnit,
        depth: double.tryParse(depth.text.trim()) ?? 0,
        depthUnit: depthUnit,
        locationText: location.text,
        mapBoundary:
            mapBoundary?.sameOutline(
                  PondBoundary.locationFromRow(selected.pond),
                ) ==
                true
            ? null
            : mapBoundary,
        location: locationPin == PondLocation.fromRow(selected.pond)
            ? null
            : locationPin,
      );
      draft.rpcParams();
    } on FormatException catch (exception) {
      setState(() => error = exception.message);
      return;
    }
    final consumption = ref.read(storeConsumptionRevisionProvider.notifier);
    final repository = ref.read(pondEditRepositoryProvider);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await submitSessionDraft(() => repository.updatePond(draft));
      consumption.changed();
    } catch (exception) {
      if (mounted) {
        setState(() {
          busy = false;
          error = _editError(
            exception,
            'Could not save pond changes. Check your connection and try again.',
          );
        });
      }
      return;
    }
    if (!mounted ||
        !identical(repository, ref.read(pondEditRepositoryProvider))) {
      return;
    }
    clearSessionDraft();
    _refreshEditInputs(ref, selected);
    setState(() => busy = false);
    Navigator.of(context).pop(true);
  }

  Widget measurement(
    String label,
    String key,
    TextEditingController controller,
    String unit,
    Map<String, String> units,
    ValueChanged<String> onChanged,
  ) => CompactRecordLabel(
    label,
    TextField(
      key: ValueKey(key),
      controller: controller,
      enabled: !busy,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      style: CompactRecordControls.value,
      decoration: PondFormControls.input('Enter ${label.toLowerCase()}')
          .copyWith(
            suffixIconConstraints: BoxConstraints.tightFor(
              width: 108 * (MediaQuery.textScalerOf(context).scale(13) / 13),
              height: 40 * (MediaQuery.textScalerOf(context).scale(13) / 13),
            ),
            suffixIcon: PondFormControls.unit(
              AquaDropdownButton<String>(
                key: ValueKey('$key-unit'),
                value: unit,
                isExpanded: true,
                isDense: true,
                menuMinWidth:
                    160 * MediaQuery.textScalerOf(context).scale(13) / 13,
                style: CompactRecordControls.value,
                items: [
                  for (final item in units.entries)
                    DropdownMenuItem(value: item.key, child: Text(item.value)),
                ],
                onChanged: busy
                    ? null
                    : (value) {
                        if (value != null) onChanged(value);
                      },
              ),
            ),
          ),
    ),
  );

  @override
  Widget build(BuildContext context) => _EditScaffold(
    title: 'Edit Pond',
    busy: busy,
    loading: loading,
    error: error,
    onRetry: load,
    onSave: current == null ? null : save,
    children: current == null
        ? const []
        : [
            const _EditNotice(
              'Pond size updates the stocking density and other calculations.',
            ),
            CompactRecordLabel(
              'Pond Name',
              _editText('edit-pond-name', name, enabled: !busy, pond: true),
            ),
            measurement(
              'Pond Size',
              'edit-pond-area',
              area,
              areaUnit,
              const {'acre': 'Acres', 'hectare': 'Hectares'},
              (value) => setState(() => areaUnit = value),
            ),
            measurement(
              'Pond Depth',
              'edit-pond-depth',
              depth,
              depthUnit,
              const {'feet': 'Feet', 'meters': 'Meters'},
              (value) => setState(() => depthUnit = value),
            ),
            CompactRecordLabel(
              'Location (optional)',
              _editText(
                'edit-pond-location',
                location,
                enabled: !busy,
                pond: true,
              ),
            ),
            PondBoundaryField(
              key: ValueKey('pond-location-${widget.pondId}'),
              value: mapBoundary,
              initialPin: locationPin,
              required: false,
              pondName: name.text,
              enabled: !busy,
              onChanged: (value) => setState(() => mapBoundary = value),
            ),
          ],
  );
}

Widget _editText(
  String key,
  TextEditingController controller, {
  required bool enabled,
  bool pond = false,
  bool numeric = false,
  bool decimal = false,
}) => TextField(
  key: ValueKey(key),
  controller: controller,
  enabled: enabled,
  keyboardType: numeric
      ? TextInputType.numberWithOptions(decimal: decimal)
      : TextInputType.text,
  textInputAction: TextInputAction.next,
  style: CompactRecordControls.value,
  decoration: pond
      ? PondFormControls.input('Enter value')
      : CompactRecordControls.input('Enter value'),
);

class _EditNotice extends StatelessWidget {
  const _EditNotice(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Text(
      text,
      style: CompactRecordControls.value.copyWith(
        fontSize: 12,
        color: AquaColors.muted,
      ),
    ),
  );
}

class _EditScaffold extends StatelessWidget {
  const _EditScaffold({
    required this.title,
    required this.busy,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.onSave,
    required this.children,
  });
  final String title;
  final bool busy, loading;
  final String? error;
  final VoidCallback onRetry;
  final VoidCallback? onSave;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(title),
        leading: Navigator.of(context).canPop()
            ? IconButton(
                tooltip: 'Back',
                onPressed: busy ? null : () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back),
              )
            : null,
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
                          ...children,
                          if (error != null)
                            Text(
                              error!,
                              style: const TextStyle(color: AquaColors.danger),
                            ),
                          if (onSave == null)
                            TextButton(
                              onPressed: onRetry,
                              child: const Text('Retry'),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: FilledButton(
                        key: const ValueKey('save-pond-edit'),
                        style: CompactRecordControls.save,
                        onPressed: busy ? null : onSave,
                        child: Text(busy ? 'Saving…' : 'Save Changes'),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    ),
  );
}
