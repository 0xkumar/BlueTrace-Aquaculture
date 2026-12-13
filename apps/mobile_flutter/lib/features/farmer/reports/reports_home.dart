import '../../../core/widgets/session_draft.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme.dart';
import '../../../core/domain/cycle_report.dart';
import '../../../core/widgets/form_control_design.dart';

abstract final class ReportsHomeStyle {
  static const background = AquaColors.background;
  static const surface = AquaColors.surface;
  static const primary = AquaColors.brand;
  static const ink = AquaColors.ink;
  static const muted = AquaColors.muted;
  static const line = AquaColors.line;
  static const inputLine = AquaColors.inputLine;
  static const soft = AquaColors.brandSoft;

  static TextStyle text(
    double size, {
    Color color = ink,
    FontWeight weight = FontWeight.w400,
    double height = 1.5,
    double? letterSpacing,
  }) => TextStyle(
    fontFamily: 'Manrope',
    fontSize: size,
    fontWeight: weight,
    fontVariations: [FontVariation('wght', weight.value.toDouble())],
    color: color,
    height: height,
    letterSpacing: letterSpacing,
  );
}

class ReportsHomeContent extends StatefulWidget {
  const ReportsHomeContent({
    super.key,
    required this.saved,
    required this.catalog,
    required this.onCreate,
    required this.onOpen,
    required this.onAction,
    required this.onRefresh,
    required this.onRetry,
    required this.errorMessage,
  });
  final AsyncValue<List<SavedCycleReport>> saved;
  final ReportCatalog catalog;
  final VoidCallback onCreate, onRetry;
  final ValueChanged<SavedCycleReport> onOpen;
  final void Function(SavedCycleReport, String) onAction;
  final Future<void> Function() onRefresh;
  final String Function(Object) errorMessage;

  @override
  State<ReportsHomeContent> createState() => _ReportsHomeContentState();
}

class _ReportsHomeContentState extends State<ReportsHomeContent>
    with SessionDraftMixin<ReportsHomeContent> {
  @override
  String get sessionDraftKey => 'reports/home';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    '_search': _search,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String>(
      '_query',
      () => _query,
      (value) => _query = value,
    ),
  ];

  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _search.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final rows = widget.saved.asData?.value;
    final cyclesById = {for (final c in widget.catalog.cycles) c.id: c};
    return Theme(
      data: base.copyWith(
        colorScheme: base.colorScheme.copyWith(
          primary: ReportsHomeStyle.primary,
          onPrimary: ReportsHomeStyle.surface,
          surface: ReportsHomeStyle.surface,
          onSurface: ReportsHomeStyle.ink,
          onSurfaceVariant: ReportsHomeStyle.muted,
        ),
        textTheme: base.textTheme.apply(fontFamily: 'Manrope'),
        textSelectionTheme: base.textSelectionTheme.copyWith(
          cursorColor: ReportsHomeStyle.primary,
          selectionColor: ReportsHomeStyle.primary.withValues(alpha: .18),
          selectionHandleColor: ReportsHomeStyle.primary,
        ),
        textButtonTheme: TextButtonThemeData(
          style: (base.textButtonTheme.style ?? const ButtonStyle()).copyWith(
            foregroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) {
                return ReportsHomeStyle.muted;
              }
              return ReportsHomeStyle.primary;
            }),
          ),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: RefreshIndicator(
            color: ReportsHomeStyle.primary,
            onRefresh: widget.onRefresh,
            child: CustomScrollView(
              key: const PageStorageKey('reports-home-scroll'),
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(23, 17, 23, 0),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _ReportsHeading(onCreate: widget.onCreate),
                        const SizedBox(height: 10),
                        Text(
                          'Feed, costs and harvests in one view.',
                          style: ReportsHomeStyle.text(
                            13,
                            color: ReportsHomeStyle.muted,
                            height: 1.7,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 17, bottom: 15),
                          child: Wrap(
                            spacing: 18,
                            runSpacing: 8,
                            children: [
                              _Availability(
                                icon: Icons.water_outlined,
                                label:
                                    '${widget.catalog.ponds.length} ${widget.catalog.ponds.length == 1 ? 'pond' : 'ponds'}',
                              ),
                              _Availability(
                                icon: Icons.layers_outlined,
                                label:
                                    '${widget.catalog.cycles.length} ${widget.catalog.cycles.length == 1 ? 'cycle' : 'cycles'}',
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1, color: ReportsHomeStyle.line),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Saved reports',
                                style: ReportsHomeStyle.text(
                                  17,
                                  weight: const FontWeight(750),
                                  letterSpacing: -.3,
                                ),
                              ),
                            ),
                            if (rows != null) ...[
                              const SizedBox(width: 12),
                              Container(
                                key: const ValueKey('saved-report-count'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: ReportsHomeStyle.soft,
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Text(
                                  '${rows.length} saved',
                                  style: ReportsHomeStyle.text(
                                    11,
                                    color: ReportsHomeStyle.primary,
                                    weight: const FontWeight(650),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Find a saved report',
                          style: ReportsHomeStyle.text(
                            11,
                            color: ReportsHomeStyle.muted,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 7),
                        TextField(
                          key: const ValueKey('reports-saved-search'),
                          controller: _search,
                          style: ReportsHomeStyle.text(13),
                          textInputAction: TextInputAction.search,
                          onChanged: (value) => setState(
                            () => _query = value.trim().toLowerCase(),
                          ),
                          onSubmitted: (_) => FocusScope.of(context).unfocus(),
                          onTapOutside: (_) =>
                              FocusManager.instance.primaryFocus?.unfocus(),
                          decoration: FormControlDesign.search(
                            InputDecoration(
                              hintText: 'Search reports',
                              hintStyle: ReportsHomeStyle.text(
                                13,
                                color: ReportsHomeStyle.muted,
                              ),
                              filled: true,
                              fillColor: ReportsHomeStyle.surface,
                              prefixIcon: const Icon(
                                Icons.search,
                                size: 20,
                                color: ReportsHomeStyle.muted,
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              suffixIcon: _search.text.isEmpty
                                  ? null
                                  : IconButton(
                                      key: const ValueKey(
                                        'reports-saved-search-clear',
                                      ),
                                      tooltip: 'Clear search',
                                      onPressed: _clearSearch,
                                      icon: const Icon(Icons.close, size: 18),
                                      color: ReportsHomeStyle.muted,
                                    ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 13,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(11),
                                borderSide: const BorderSide(
                                  color: ReportsHomeStyle.inputLine,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(11),
                                borderSide: const BorderSide(
                                  color: ReportsHomeStyle.primary,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ),
                widget.saved.when(
                  loading: () => const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(30),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ),
                  error: (error, _) => SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(23),
                      child: Column(
                        children: [
                          Text(
                            widget.errorMessage(error),
                            textAlign: TextAlign.center,
                            style: ReportsHomeStyle.text(13),
                          ),
                          TextButton(
                            onPressed: widget.onRetry,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  data: (items) {
                    final matching = items
                        .where(
                          (item) => item.name.toLowerCase().contains(_query),
                        )
                        .toList();
                    if (items.isEmpty || matching.isEmpty) {
                      return SliverToBoxAdapter(
                        child: _EmptyReports(
                          searching: items.isNotEmpty,
                          onClear: _clearSearch,
                        ),
                      );
                    }
                    return SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 23),
                      sliver: SliverList.separated(
                        itemCount: matching.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 11),
                        itemBuilder: (_, index) {
                          final item = matching[index];
                          return _CobaltSavedReport(
                            item: item,
                            cyclesById: cyclesById,
                            onOpen: () => widget.onOpen(item),
                            onAction: (action) => widget.onAction(item, action),
                          );
                        },
                      ),
                    );
                  },
                ),
                if (rows?.isNotEmpty == true)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(23, 20, 23, 28),
                    sliver: SliverToBoxAdapter(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 3),
                            child: Icon(
                              Icons.sync,
                              size: 14,
                              color: ReportsHomeStyle.muted,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              'Saved cycles. The latest recorded figures.',
                              style: ReportsHomeStyle.text(
                                11,
                                color: ReportsHomeStyle.muted,
                                height: 1.7,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 12)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReportsHeading extends StatelessWidget {
  const _ReportsHeading({required this.onCreate});
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    key: const ValueKey('reports-create-panel'),
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final stacked =
          scale > 1.5 || (constraints.maxWidth < 320 && scale > 1.2);
      final title = Text(
        'Reports',
        style: ReportsHomeStyle.text(
          32,
          weight: FontWeight.w800,
          height: 1.2,
          letterSpacing: -1,
        ),
      );
      final create = Tooltip(
        message: 'Create report',
        child: FilledButton.icon(
          key: const ValueKey('create-cycle-report'),
          onPressed: onCreate,
          style: FilledButton.styleFrom(
            backgroundColor: ReportsHomeStyle.primary,
            foregroundColor: ReportsHomeStyle.surface,
            minimumSize: const Size(96, 48),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(11),
            ),
            textStyle: ReportsHomeStyle.text(
              12,
              color: ReportsHomeStyle.surface,
              weight: const FontWeight(750),
            ),
          ),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Create'),
        ),
      );
      return stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                const SizedBox(height: 12),
                SizedBox(width: double.infinity, child: create),
              ],
            )
          : Row(
              children: [
                Expanded(child: title),
                const SizedBox(width: 12),
                create,
              ],
            );
    },
  );
}

class _Availability extends StatelessWidget {
  const _Availability({required this.icon, required this.label});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 17, color: ReportsHomeStyle.muted),
      const SizedBox(width: 6),
      Text(
        label,
        style: ReportsHomeStyle.text(12, color: ReportsHomeStyle.muted),
      ),
    ],
  );
}

class _EmptyReports extends StatelessWidget {
  const _EmptyReports({required this.searching, required this.onClear});
  final bool searching;
  final VoidCallback onClear;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 30),
    child: Column(
      children: [
        Icon(
          searching ? Icons.search_off : Icons.bookmark_border,
          size: 30,
          color: ReportsHomeStyle.primary,
        ),
        const SizedBox(height: 12),
        Text(
          searching ? 'No matching reports' : 'No saved reports yet',
          textAlign: TextAlign.center,
          style: ReportsHomeStyle.text(15, weight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          searching
              ? 'Try a different report name.'
              : 'Create a report, then save the cycles you want to review again.',
          textAlign: TextAlign.center,
          style: ReportsHomeStyle.text(13, color: ReportsHomeStyle.muted),
        ),
        if (searching)
          TextButton(onPressed: onClear, child: const Text('Clear search')),
      ],
    ),
  );
}

class _CobaltSavedReport extends StatelessWidget {
  const _CobaltSavedReport({
    required this.item,
    required this.cyclesById,
    required this.onOpen,
    required this.onAction,
  });
  final SavedCycleReport item;
  final Map<String, ReportCycle> cyclesById;
  final VoidCallback onOpen;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final ids = item.cycleIds.toSet(), ponds = <String, String>{};
    var unavailable = 0;
    for (final id in ids) {
      final cycle = cyclesById[id];
      if (cycle == null) {
        unavailable++;
      } else {
        ponds[cycle.pond.id] = cycle.pond.name;
      }
    }
    final cycleLabel = '${ids.length} ${ids.length == 1 ? 'cycle' : 'cycles'}';
    final scopeLabel = unavailable > 0
        ? '$unavailable unavailable'
        : '${ponds.length} ${ponds.length == 1 ? 'pond' : 'ponds'}';
    final names = ponds.values.toList();
    final pondLabel = names.isEmpty
        ? (unavailable > 0 ? 'Ponds unavailable' : 'No cycles selected')
        : '${names.take(3).join(', ')}${names.length > 3 ? ' +${names.length - 3}' : ''}';
    final updated = item.updatedAt.toLocal();
    final date = DateFormat(
      updated.year == DateTime.now().year ? 'd MMM' : 'd MMM y',
    ).format(updated);
    return Material(
      key: ValueKey('saved-report-card-${item.id}'),
      color: ReportsHomeStyle.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: ReportsHomeStyle.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          InkWell(
            key: ValueKey('saved-report-${item.id}'),
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.all(15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 44),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 37,
                          decoration: BoxDecoration(
                            color: ReportsHomeStyle.soft,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: const Icon(
                            Icons.description_outlined,
                            size: 21,
                            color: ReportsHomeStyle.primary,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                style: ReportsHomeStyle.text(
                                  14,
                                  weight: const FontWeight(750),
                                  letterSpacing: -.2,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '$cycleLabel · $scopeLabel',
                                key: ValueKey('saved-report-scope-${item.id}'),
                                style: ReportsHomeStyle.text(
                                  11,
                                  color: ReportsHomeStyle.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 13),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final names = Text(
                        pondLabel,
                        key: ValueKey('saved-report-ponds-${item.id}'),
                        style: ReportsHomeStyle.text(
                          11,
                          color: ReportsHomeStyle.primary,
                          weight: FontWeight.w600,
                        ),
                      );
                      final stamp = Semantics(
                        label: 'Updated ${DateFormat.yMMMMd().format(updated)}',
                        child: ExcludeSemantics(
                          child: Text(
                            'Updated $date',
                            key: ValueKey('saved-report-updated-${item.id}'),
                            style: ReportsHomeStyle.text(
                              11,
                              color: ReportsHomeStyle.muted,
                            ),
                          ),
                        ),
                      );
                      final scale =
                          MediaQuery.textScalerOf(context).scale(11) / 11;
                      return constraints.maxWidth < 300 || scale > 1.3
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                names,
                                const SizedBox(height: 5),
                                stamp,
                              ],
                            )
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: names),
                                const SizedBox(width: 12),
                                stamp,
                              ],
                            );
                    },
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 5,
            right: 5,
            child: PopupMenuButton<String>(
              key: ValueKey('saved-report-options-${item.id}'),
              tooltip: 'Options for ${item.name}',
              icon: const Icon(
                Icons.more_horiz,
                size: 20,
                color: ReportsHomeStyle.muted,
              ),
              constraints: const BoxConstraints(minWidth: 180),
              onSelected: onAction,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit Report')),
                PopupMenuItem(value: 'rename', child: Text('Rename')),
                PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
