import '../../core/widgets/session_draft.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/data/crop_groups_repository.dart';
import '../../core/widgets/common.dart';
import 'compact_record_controls.dart';
import 'pond_cycles_screen.dart';
import 'pond_history_browser_widgets.dart';
import '../../core/widgets/form_control_design.dart';

class CropGroupsView extends ConsumerWidget {
  const CropGroupsView({super.key, required this.search});
  final String search;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(cropGroupsProvider)
      .when(
        loading: () => const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: CircularProgressIndicator(),
          ),
        ),
        error: (_, _) => EmptyState(
          title: 'Could not load crops',
          detail: 'Check your connection and try again.',
          action: TextButton(
            onPressed: () => ref.invalidate(cropGroupsProvider),
            child: const Text('Retry'),
          ),
        ),
        data: (groups) {
          final visible = groups
              .where((group) => group.matches(search))
              .toList();
          if (visible.isEmpty) {
            return EmptyState(
              title: search.isEmpty ? 'No crops yet' : 'No matching crops',
              detail: search.isEmpty
                  ? 'Select a crop when starting a pond cycle.'
                  : 'Try another crop or pond name.',
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final group in visible)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Material(
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: AquaColors.line),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: ValueKey('crop-group-${group.id}'),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CropCyclesScreen(
                            groupId: group.id,
                            name: group.name,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.grass_outlined,
                              size: 24,
                              color: AquaColors.brand,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    group.name,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: AquaColors.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    '${group.pondCount} ${group.pondCount == 1 ? 'pond' : 'ponds'} · ${group.cycles.length} ${group.cycles.length == 1 ? 'cycle' : 'cycles'}',
                                    style: CompactRecordControls.value.copyWith(
                                      color: AquaColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right,
                              size: 20,
                              color: AquaColors.muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      );
}

class CropCyclesScreen extends ConsumerStatefulWidget {
  const CropCyclesScreen({
    super.key,
    required this.groupId,
    required this.name,
  });
  final String groupId, name;
  @override
  ConsumerState<CropCyclesScreen> createState() => _CropCyclesScreenState();
}

class _CropCyclesScreenState extends ConsumerState<CropCyclesScreen>
    with SessionDraftMixin<CropCyclesScreen> {
  @override
  String get sessionDraftKey => 'crop/search/${widget.groupId}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'draftSearch': draftSearch,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String>(
      'search',
      () => search,
      (value) => search = value,
    ),
  ];

  final draftSearch = TextEditingController();

  String search = '';
  @override
  void dispose() {
    draftSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pondHistoryBrowserAppBar(context, widget.name),
    body: SafeArea(
      child: ref
          .watch(cropGroupsProvider)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => EmptyState(
              title: 'Could not load crop cycles',
              detail: 'Check your connection and try again.',
              action: TextButton(
                onPressed: () => ref.invalidate(cropGroupsProvider),
                child: const Text('Retry'),
              ),
            ),
            data: (groups) {
              final group = groups
                  .where((group) => group.id == widget.groupId)
                  .firstOrNull;
              final visible =
                  group?.cycles
                      .where(
                        (entry) =>
                            entry.pond.name.toLowerCase().contains(search),
                      )
                      .toList() ??
                  <CropCycleEntry>[];
              final ponds = <String, List<CropCycleEntry>>{};
              for (final entry in visible) {
                ponds.putIfAbsent(entry.pond.id, () => []).add(entry);
              }
              return RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(cropGroupsProvider);
                  await ref.read(cropGroupsProvider.future);
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    TextField(
                      controller: draftSearch,
                      key: const ValueKey('crop-pond-search'),
                      style: CompactRecordControls.value,
                      decoration: FormControlDesign.search(
                        CompactRecordControls.input('Pond name').copyWith(
                          prefixIcon: const Icon(Icons.search, size: 20),
                        ),
                      ),
                      onChanged: (value) =>
                          setState(() => search = value.trim().toLowerCase()),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '${ponds.length} ${ponds.length == 1 ? 'pond' : 'ponds'} · ${visible.length} ${visible.length == 1 ? 'cycle' : 'cycles'}',
                      style: CompactRecordControls.value.copyWith(
                        color: AquaColors.muted,
                      ),
                    ),
                    if (visible.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 24),
                        child: Text('No matching cycles.'),
                      ),
                    for (final entries in ponds.values) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 20, bottom: 10),
                        child: Text(
                          entries.first.pond.name,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      for (final entry in entries)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: PondCycleCard(
                            pondId: entry.pond.id,
                            cycle: entry.cycle,
                            number: entry.number,
                            showHarvestDate: false,
                          ),
                        ),
                    ],
                  ],
                ),
              );
            },
          ),
    ),
  );
}
