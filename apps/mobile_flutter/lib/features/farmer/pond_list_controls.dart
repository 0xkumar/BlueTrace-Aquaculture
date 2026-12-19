import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/domain/pond_list_sort.dart';
import 'compact_record_controls.dart';

class PondListTabData {
  const PondListTabData(this.name, this.count, {this.unit = 'ponds'});
  final String name, unit;
  final int? count;
}

class CompactPondListTabs extends StatelessWidget {
  const CompactPondListTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
  });
  final List<PondListTabData> tabs;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    // Keep the approved compact size at normal text sizes, while allowing
    // enlarged system text to use a taller box rather than clipping labels.
    final height =
        32.0 * math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
    return Row(
      key: const ValueKey('pond-primary-tabs'),
      children: [
        for (var i = 0; i < tabs.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              selected: i == selected,
              button: true,
              onTap: () => onSelected(i),
              label:
                  '${tabs[i].name}, ${tabs[i].count ?? 'loading'} ${tabs[i].unit}',
              excludeSemantics: true,
              child: Tooltip(
                message:
                    '${tabs[i].name}, ${tabs[i].count ?? '—'} ${tabs[i].unit}',
                child: Material(
                  key: ValueKey('pond-primary-tab-$i'),
                  color: i == selected ? AquaColors.brand : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(7),
                    side: BorderSide(
                      color: i == selected ? AquaColors.brand : AquaColors.line,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onSelected(i),
                    child: SizedBox(
                      height: height,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: Text(
                            '${tabs[i].name}\u00a0${tabs[i].count ?? '—'}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: CompactRecordControls.value.copyWith(
                              fontSize: 11,
                              height: 1.15,
                              color: i == selected
                                  ? Colors.white
                                  : AquaColors.muted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class PondFilterChoice<T> {
  const PondFilterChoice(
    this.value,
    this.keyName,
    this.label,
    this.icon,
    this.count,
  );
  final T value;
  final String keyName, label;
  final IconData icon;
  final String? count;
}

class PondFilterSelection<T> {
  const PondFilterSelection(this.view, this.sort, this.blockId);
  final T view;
  final PondListSort sort;
  final String? blockId;
}

Future<PondFilterSelection<T>?> showPondListFilterSheet<T>({
  required BuildContext context,
  required String currentName,
  required PondFilterSelection<T> initial,
  required T primaryView,
  T? fixedDocView,
  required T blocksView,
  required List<PondFilterChoice<T>> choices,
  required Map<String, String> blocks,
}) {
  var draftView = initial.view;
  var draftSort = initial.sort;
  PondListSort displayedSort() =>
      draftView == fixedDocView ? PondListSort.doc : draftSort;
  var draftBlock = blocks.containsKey(initial.blockId) ? initial.blockId : null;
  return showModalBottomSheet<PondFilterSelection<T>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    showDragHandle: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, update) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .85,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Filter & sort',
                        style: CompactRecordControls.label.copyWith(
                          fontSize: 20,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('pond-filter-close'),
                      tooltip: 'Close filter',
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Text(
                  'Current view: $currentName',
                  style: CompactRecordControls.value.copyWith(
                    color: AquaColors.muted,
                  ),
                ),
                const SizedBox(height: 18),
                Text('More views', style: CompactRecordControls.label),
                RadioGroup<T>(
                  groupValue: draftView,
                  onChanged: (value) {
                    if (value != null) {
                      update(() {
                        draftView = value;
                        draftBlock = null;
                      });
                    }
                  },
                  child: Column(
                    children: [
                      for (final choice in choices)
                        RadioListTile<T>(
                          key: ValueKey('pond-filter-${choice.keyName}'),
                          value: choice.value,
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Row(
                            children: [
                              Icon(
                                choice.icon,
                                size: 18,
                                color: AquaColors.muted,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  choice.label,
                                  style: CompactRecordControls.value,
                                ),
                              ),
                            ],
                          ),
                          secondary: choice.count == null
                              ? null
                              : Text(
                                  choice.count!,
                                  style: CompactRecordControls.value.copyWith(
                                    fontSize: 11,
                                    color: AquaColors.muted,
                                  ),
                                ),
                        ),
                    ],
                  ),
                ),
                if (draftView == blocksView && blocks.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('Choose block', style: CompactRecordControls.label),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    key: ValueKey('pond-filter-block-${draftBlock ?? 'all'}'),
                    initialValue: draftBlock ?? '',
                    isExpanded: true,
                    decoration: CompactRecordControls.input('All blocks'),
                    style: CompactRecordControls.value,
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('All blocks'),
                      ),
                      for (final block in blocks.entries)
                        DropdownMenuItem(
                          value: block.key,
                          child: Text(
                            block.value,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        update(() => draftBlock = value == '' ? null : value),
                  ),
                ],
                const SizedBox(height: 18),
                Text('Sort By', style: CompactRecordControls.label),
                const SizedBox(height: 6),
                KeyedSubtree(
                  key: const ValueKey('pond-list-sort'),
                  child: DropdownButtonFormField<PondListSort>(
                    key: ValueKey('pond-list-sort-${displayedSort().name}'),
                    initialValue: displayedSort(),
                    isExpanded: true,
                    decoration: CompactRecordControls.input('Sort By'),
                    style: CompactRecordControls.value,
                    items: [
                      for (final value in PondListSort.values)
                        DropdownMenuItem(
                          value: value,
                          child: Text(
                            pondListSortLabel(value),
                            key: ValueKey('pond-sort-${value.name}'),
                          ),
                        ),
                    ],
                    onChanged: draftView == fixedDocView
                        ? null
                        : (value) {
                            if (value != null) {
                              update(() => draftSort = value);
                            }
                          },
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('pond-filter-reset'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(40),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          textStyle: CompactRecordControls.value,
                        ),
                        onPressed: () => update(() {
                          draftView = primaryView;
                          draftSort = PondListSort.doc;
                          draftBlock = null;
                        }),
                        child: const Text('Reset'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('pond-filter-apply'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(40),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          textStyle: CompactRecordControls.value,
                        ),
                        onPressed: () => Navigator.pop(
                          sheetContext,
                          PondFilterSelection(
                            draftView,
                            draftSort,
                            draftView == blocksView ? draftBlock : null,
                          ),
                        ),
                        child: const Text('Apply'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
