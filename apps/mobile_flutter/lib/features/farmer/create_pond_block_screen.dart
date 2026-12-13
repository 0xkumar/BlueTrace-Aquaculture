import '../../core/widgets/session_draft.dart';
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/domain/pond_organization.dart';
import '../../core/models/models.dart';
import 'compact_record_controls.dart';
import '../../core/widgets/form_control_design.dart';

Future<bool?> openCreatePondBlockPage(
  BuildContext context, {
  required List<PondSummary> ponds,
  required List<PondBlock> blocks,
  required Future<void> Function(String name, Set<String> pondIds) onCreate,
}) => Navigator.of(context).push<bool>(
  MaterialPageRoute<bool>(
    settings: const RouteSettings(name: '/farmer/create-block'),
    builder: (_) =>
        CreatePondBlockScreen(ponds: ponds, blocks: blocks, onCreate: onCreate),
  ),
);

Future<bool?> openEditPondBlockPage(
  BuildContext context, {
  required List<PondSummary> ponds,
  required List<PondBlock> blocks,
  required PondBlock block,
  required Future<void> Function(String name, Set<String> pondIds) onSave,
}) => Navigator.of(context).push<bool>(
  MaterialPageRoute<bool>(
    settings: RouteSettings(name: '/farmer/edit-block/${block.id}'),
    builder: (_) => CreatePondBlockScreen(
      ponds: ponds,
      blocks: blocks,
      block: block,
      onCreate: onSave,
    ),
  ),
);

class CreatePondBlockScreen extends StatefulWidget {
  const CreatePondBlockScreen({
    super.key,
    required this.ponds,
    required this.blocks,
    required this.onCreate,
    this.block,
  });

  final List<PondSummary> ponds;
  final List<PondBlock> blocks;
  final PondBlock? block;
  final Future<void> Function(String name, Set<String> pondIds) onCreate;

  @override
  State<CreatePondBlockScreen> createState() => _CreatePondBlockScreenState();
}

class _CreatePondBlockScreenState extends State<CreatePondBlockScreen>
    with SessionDraftMixin<CreatePondBlockScreen> {
  @override
  String get sessionDraftKey => 'pond/block/${widget.block?.id ?? 'new'}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    '_name': _name,
    '_search': _search,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<Set<String>>(
      '_selected',
      () => Set<String>.of(_selected),
      (value) {
        _selected
          ..clear()
          ..addAll(value);
      },
    ),
  ];

  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.block?.name ?? '');
  final _search = TextEditingController();
  final _scroll = ScrollController();
  late final _selected = <String>{
    for (final pond in widget.ponds)
      if (widget.block?.pondIds.contains(pond.id) ?? false) pond.id,
  };
  late final Map<String, String> _assignedBlocks = {
    for (final block in widget.blocks)
      if (block.id != widget.block?.id)
        for (final id in block.pondIds) id: block.name,
  };
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _showTop() {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _create() async {
    if (_saving) return;
    if (!_form.currentState!.validate()) {
      _showTop();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await submitSessionDraft(
        () => widget.onCreate(
          _name.text.trim(),
          Set<String>.unmodifiable(_selected),
        ),
      );
      if (!mounted) return;
      clearSessionDraft();
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is FormatException
            ? error.message
            : widget.block == null
            ? 'Could not create this block. Please try again.'
            : 'Could not save this block. Please try again.';
      });
      _showTop();
    }
  }

  Widget _availablePond(PondSummary pond) {
    final selected = _selected.contains(pond.id);
    return Column(
      children: [
        Material(
          color: selected
              ? AquaColors.brandSoft.withValues(alpha: .45)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          child: CheckboxListTile(
            key: ValueKey('block-pond-${pond.id}'),
            value: selected,
            onChanged: _saving
                ? null
                : (value) => setState(() {
                    if (value == true) {
                      _selected.add(pond.id);
                    } else {
                      _selected.remove(pond.id);
                    }
                  }),
            activeColor: AquaColors.brand,
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
            visualDensity: const VisualDensity(vertical: -2),
            checkboxScaleFactor: .85,
            horizontalTitleGap: 8,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            title: Text(
              pond.name,
              style: CompactRecordControls.label.copyWith(fontSize: 13),
            ),
            subtitle: Text(
              pond.isStocked && !pond.cycleClosed ? 'Running' : 'Ready',
              style: CompactRecordControls.value.copyWith(
                fontSize: 11,
                color: AquaColors.muted,
              ),
            ),
          ),
        ),
        const Divider(height: 1, color: AquaColors.line),
      ],
    );
  }

  Widget _assignedPond(PondSummary pond) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Material(
      color: AquaColors.surfaceLow,
      borderRadius: BorderRadius.circular(6),
      child: ListTile(
        key: ValueKey('block-pond-${pond.id}'),
        enabled: false,
        dense: true,
        visualDensity: const VisualDensity(vertical: -2),
        horizontalTitleGap: 8,
        minLeadingWidth: 40,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        leading: const SizedBox(
          width: 40,
          child: Icon(
            Icons.lock_outline,
            size: 18,
            color: AquaColors.tertiaryText,
          ),
        ),
        title: Text(
          pond.name,
          style: CompactRecordControls.value.copyWith(
            fontSize: 13,
            color: AquaColors.tertiaryText,
          ),
        ),
        subtitle: Text(
          'Already in ${_assignedBlocks[pond.id]}',
          style: CompactRecordControls.value.copyWith(
            fontSize: 11,
            color: AquaColors.tertiaryText,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final ponds = widget.ponds
        .where((pond) => pond.name.toLowerCase().contains(query))
        .toList();
    final available = ponds
        .where((pond) => !_assignedBlocks.containsKey(pond.id))
        .toList();
    final assigned = ponds
        .where((pond) => _assignedBlocks.containsKey(pond.id))
        .toList();
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        key: const ValueKey('create-block-screen'),
        appBar: AppBar(
          leading: IconButton(
            key: const ValueKey('create-block-back'),
            tooltip: 'Back',
            onPressed: _saving ? null : () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back),
          ),
          titleSpacing: 0,
          title: Text(
            widget.block == null ? 'Create Block' : 'Edit Block',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
        ),
        body: SafeArea(
          top: false,
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Scrollbar(
                    controller: _scroll,
                    child: CustomScrollView(
                      controller: _scroll,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_error != null) ...[
                                  Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      _error!,
                                      style: const TextStyle(
                                        color: AquaColors.danger,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                ],
                                Text.rich(
                                  TextSpan(
                                    text: 'Block name',
                                    style: CompactRecordControls.label.copyWith(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    children: const [
                                      TextSpan(
                                        text: ' *',
                                        style: TextStyle(
                                          color: AquaColors.danger,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                                TextFormField(
                                  key: const ValueKey('create-block-name'),
                                  controller: _name,
                                  enabled: !_saving,
                                  maxLength: 60,
                                  textCapitalization: TextCapitalization.words,
                                  textInputAction: TextInputAction.done,
                                  style: CompactRecordControls.value,
                                  decoration:
                                      CompactRecordControls.input(
                                        'e.g. Block A',
                                      ).copyWith(
                                        counterText: '',
                                        hintStyle: CompactRecordControls.value
                                            .copyWith(color: AquaColors.muted),
                                      ),
                                  validator: (value) {
                                    final name = value?.trim() ?? '';
                                    if (name.isEmpty) {
                                      return 'Enter a block name.';
                                    }
                                    if (name.runes.length > 60) {
                                      return 'Use 60 characters or fewer.';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 20),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Choose ponds',
                                        style: CompactRecordControls.label
                                            .copyWith(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Semantics(
                                      liveRegion: true,
                                      child: Text(
                                        '${_selected.length} selected',
                                        key: const ValueKey(
                                          'create-block-selected-count',
                                        ),
                                        style: CompactRecordControls.value
                                            .copyWith(
                                              color: AquaColors.muted,
                                              fontSize: 12,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (widget.ponds.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  TextField(
                                    key: const ValueKey('create-block-search'),
                                    controller: _search,
                                    enabled: !_saving,
                                    onChanged: (_) => setState(() {}),
                                    style: CompactRecordControls.value,
                                    decoration: FormControlDesign.search(
                                      CompactRecordControls.input(
                                        'Search ponds',
                                      ).copyWith(
                                        prefixIcon: const Icon(
                                          Icons.search,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (ponds.isEmpty)
                          SliverPadding(
                            padding: const EdgeInsets.all(16),
                            sliver: SliverToBoxAdapter(
                              child: Text(
                                widget.ponds.isEmpty
                                    ? 'No ponds yet. You can create an empty block.'
                                    : 'No matching ponds.',
                                style: CompactRecordControls.value.copyWith(
                                  color: AquaColors.muted,
                                ),
                              ),
                            ),
                          ),
                        if (available.isNotEmpty)
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            sliver: SliverList(
                              delegate: SliverChildBuilderDelegate((
                                context,
                                index,
                              ) {
                                return _availablePond(available[index]);
                              }, childCount: available.length),
                            ),
                          ),
                        if (assigned.isNotEmpty) ...[
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 24, 16, 10),
                            sliver: SliverToBoxAdapter(
                              child: Column(
                                key: const ValueKey(
                                  'create-block-assigned-heading',
                                ),
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Already in a block',
                                    style: CompactRecordControls.label.copyWith(
                                      color: AquaColors.muted,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'These ponds cannot be added.',
                                    style: CompactRecordControls.value.copyWith(
                                      fontSize: 12,
                                      color: AquaColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            sliver: SliverList(
                              delegate: SliverChildBuilderDelegate(
                                (_, index) => _assignedPond(assigned[index]),
                                childCount: assigned.length,
                              ),
                            ),
                          ),
                        ],
                        const SliverToBoxAdapter(child: SizedBox(height: 16)),
                      ],
                    ),
                  ),
                ),
                Material(
                  color: Colors.white,
                  child: Column(
                    children: [
                      const Divider(height: 1, color: AquaColors.line),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            key: const ValueKey('create-block-save'),
                            style: CompactRecordControls.save,
                            onPressed: _saving ? null : _create,
                            child: Text(
                              _saving
                                  ? 'Saving…'
                                  : widget.block == null
                                  ? 'Create Block'
                                  : 'Save Changes',
                            ),
                          ),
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
