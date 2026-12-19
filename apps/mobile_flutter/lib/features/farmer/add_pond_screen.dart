import '../../core/data/farm_workspace.dart';
import '../../core/widgets/session_draft.dart';
import '../../core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../app/theme.dart';
import '../../core/data/quick_input_repository.dart';
import '../../core/data/seed_repository.dart';
import '../../core/domain/pond_measurements.dart';
import 'pond_boundary_field.dart';
import 'pond_form_controls.dart';
import '../../core/domain/pond_boundary.dart';
import '../../core/widgets/page_navigation.dart';
import 'creation_success_dialog.dart';
import 'quick_input_screen.dart';
import 'compact_record_controls.dart';
import 'record_form_focus.dart';

class AddPondScreen extends ConsumerStatefulWidget {
  const AddPondScreen({super.key});
  @override
  ConsumerState<AddPondScreen> createState() => _AddPondScreenState();
}

class _AddPondScreenState extends ConsumerState<AddPondScreen>
    with SessionDraftMixin<AddPondScreen> {
  @override
  String get sessionDraftKey => 'pond/create';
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
    SessionDraftValue<String?>(
      'farmId',
      () => farmId,
      (value) => farmId = value,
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
    SessionDraftValue<String>(
      'pondId',
      () => pondId,
      (value) => pondId = value,
    ),
  ];

  final name = TextEditingController();
  final area = TextEditingController();
  final depth = TextEditingController();
  final location = TextEditingController();
  String areaUnit = 'acre', depthUnit = 'feet';
  String pondId = const Uuid().v4();
  String? farmId, error;
  PondBoundary? mapBoundary;
  String? boundaryError;
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    area.dispose();
    depth.dispose();
    location.dispose();
    super.dispose();
  }

  Future<void> create() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    if (farmId == null || name.text.trim().isEmpty) {
      setState(() => error = 'Choose a farm and enter the pond name.');
      return;
    }
    if (mapBoundary == null) {
      setState(() => boundaryError = 'Draw and confirm the pond boundary.');
      return;
    }
    double pondArea, pondDepth;
    try {
      pondArea = PondMeasurements.parseArea(area.text);
      pondDepth = double.tryParse(depth.text.trim()) ?? 0;
      if (!pondDepth.isFinite ||
          pondDepth <= 0 ||
          PondMeasurements.depthMeters(pondDepth, depthUnit) > 100) {
        throw const FormatException(
          'Enter a pond depth greater than 0 and no more than 100 meters.',
        );
      }
      if (PondMeasurements.squareMeters(pondArea, areaUnit) > 100000000) {
        throw const FormatException(
          'Pond size cannot exceed 100,000,000 square meters.',
        );
      }
      area.text = pondArea.toStringAsFixed(2);
    } on FormatException catch (e) {
      setState(() => error = e.message);
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await submitSessionDraft(
        () => ref
            .read(quickInputRepositoryProvider)
            .createPond(
              id: pondId,
              farmId: farmId!,
              name: name.text,
              area: pondArea,
              areaUnit: areaUnit,
              depth: pondDepth,
              depthUnit: depthUnit,
              locationText: location.text,
              mapBoundary: mapBoundary,
            ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e is FormatException
              ? e.message
              : e is PostgrestException
              ? e.message
              : 'Could not create pond. Check your connection and try again.';
        });
      }
      return;
    }
    if (!mounted) return;
    clearSessionDraft();
    refreshQuickRecords(ref, pondId);
    final next = await showCreationSuccess(
      context,
      title: 'Pond Created Successfully',
      message:
          'The pond you created is saved. Create a cycle for shrimp farming.',
      nextAction: 'Create Cycle',
    );
    if (!mounted) return;
    context.go(
      next ? '/farmer/quick-input/start-cycle?pond=$pondId' : '/farmer/ponds',
    );
  }

  @override
  Widget build(BuildContext context) {
    final farms = ref.watch(currentFarmChoicesProvider);
    final choices = (farms.asData?.value ?? <FarmChoice>[])
        .where((farm) => farm.isOwner)
        .toList();
    if (farmId == null && choices.length == 1) farmId = choices.single.id;
    final selected = choices.where((f) => f.id == farmId).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        leading: pageBackButton(context),
        title: const Text('Create Pond'),
      ),
      body: RecordFormFocus(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  children: [
                    if (farms.isLoading) const LinearProgressIndicator(),
                    if (farms.hasError)
                      TextButton(
                        onPressed: () => ref.invalidate(seedFarmsProvider),
                        child: const Text('Could not load farms. Retry'),
                      ),
                    if (choices.length == 1) ...[
                      Text(
                        choices.single.name,
                        style: CompactRecordControls.value,
                      ),
                      const SizedBox(height: 20),
                    ] else if (choices.isNotEmpty)
                      CompactRecordLabel(
                        'Farm',
                        AquaDropdownFormField<String>(
                          key: ValueKey(farmId),
                          initialValue: selected?.id,
                          isExpanded: true,
                          style: CompactRecordControls.value,
                          decoration: PondFormControls.input('Select farm'),
                          items: [
                            for (final farm in choices)
                              DropdownMenuItem(
                                value: farm.id,
                                child: Text(farm.name),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (id) => setState(() => farmId = id),
                        ),
                      )
                    else if (farms.hasValue)
                      const Text('Create a farm before adding a pond.'),
                    CompactRecordLabel(
                      'Pond Name',
                      required: true,
                      TextField(
                        key: const ValueKey('pond-name'),
                        controller: name,
                        enabled: !busy,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        style: CompactRecordControls.value,
                        decoration: PondFormControls.input('Enter pond name'),
                      ),
                    ),
                    measurement(
                      'Pond Size',
                      'pond-area',
                      area,
                      areaUnit,
                      const {'acre': 'Acres', 'hectare': 'Hectares'},
                      (unit) => setState(() => areaUnit = unit),
                    ),
                    measurement(
                      'Pond Depth',
                      'pond-depth',
                      depth,
                      depthUnit,
                      const {'feet': 'Feet', 'meters': 'Meters'},
                      (unit) => setState(() => depthUnit = unit),
                    ),
                    CompactRecordLabel(
                      'Location (optional)',
                      TextField(
                        key: const ValueKey('pond-location-text'),
                        controller: location,
                        enabled: !busy,
                        maxLength: 160,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.done,
                        style: CompactRecordControls.value,
                        decoration: PondFormControls.input(
                          'Enter village, area or landmark',
                        ).copyWith(counterText: ''),
                      ),
                    ),
                    PondBoundaryField(
                      value: mapBoundary,
                      error: boundaryError,
                      pondName: name.text,
                      enabled: !busy,
                      onChanged: (value) => setState(() {
                        mapBoundary = value;
                        boundaryError = null;
                      }),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          error!,
                          style: const TextStyle(color: AquaColors.danger),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: FilledButton(
                  key: const ValueKey('create-pond'),
                  style: CompactRecordControls.save,
                  onPressed: busy || farmId == null ? null : create,
                  child: Text(busy ? 'Creating…' : 'Create Pond'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget measurement(
    String label,
    String key,
    TextEditingController controller,
    String unit,
    Map<String, String> units,
    ValueChanged<String> onUnit,
  ) => CompactRecordLabel(
    label,
    required: true,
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
                icon: const Icon(Icons.keyboard_arrow_down, size: 18),
                items: [
                  for (final entry in units.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: busy
                    ? null
                    : (value) {
                        if (value != null) onUnit(value);
                      },
              ),
            ),
          ),
    ),
  );
}
