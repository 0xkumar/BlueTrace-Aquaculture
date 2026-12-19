import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/theme.dart';
import '../../core/data/farm_activity_repository.dart';
import '../../core/data/farm_workspace.dart';
import '../../core/domain/farm_activity.dart';
import '../../core/widgets/role_nav.dart';
import 'inventory_design.dart';
import 'pond_activity_details_sheet.dart';
import 'store_activity_details_sheet.dart';

class FarmActivityScreen extends ConsumerWidget {
  const FarmActivityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(activeFarmProvider)
      .when(
        data: (farm) => farm == null
            ? const _FarmActivityStatus(
                message: 'Create or join a farm to see its activity.',
                onRetry: null,
              )
            : FarmActivityFeed(
                key: ValueKey(farm.id),
                farmId: farm.id,
                farmName: farm.name,
              ),
        loading: () => const _FarmActivityStatus(),
        error: (_, _) => _FarmActivityStatus(
          message: 'Could not load your farm. Try again.',
          onRetry: () => ref.invalidate(activeFarmProvider),
        ),
      );
}

class _FarmActivityStatus extends StatelessWidget {
  const _FarmActivityStatus({this.message, this.onRetry});
  final String? message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => InventoryPage(
    title: 'Activity',
    backgroundColor: Colors.white,
    bottomNavigationBar: const RoleNav(role: 'farmer', index: 1),
    child: Center(
      child: message == null
          ? const CircularProgressIndicator()
          : Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(message!, textAlign: TextAlign.center),
                  if (onRetry != null)
                    TextButton(onPressed: onRetry, child: const Text('Retry')),
                ],
              ),
            ),
    ),
  );
}

class FarmActivityFeed extends ConsumerStatefulWidget {
  const FarmActivityFeed({
    super.key,
    required this.farmId,
    required this.farmName,
  });
  final String farmId, farmName;

  @override
  ConsumerState<FarmActivityFeed> createState() => _FarmActivityFeedState();
}

enum _Sort { time, ponds }

class _FilterChoice {
  const _FilterChoice.source(this.source) : product = null;
  const _FilterChoice.product(this.product) : source = null;
  final FarmActivitySource? source;
  final FarmActivityProduct? product;
}

class _FarmActivityFeedState extends ConsumerState<FarmActivityFeed> {
  FarmActivitySource _source = FarmActivitySource.all;
  FarmActivityProduct _product = FarmActivityProduct.all;
  _Sort _sort = _Sort.time;
  List<FarmActivity> _items = [];
  FarmActivityCursor? _next;
  bool _loading = true, _searchOpen = false, _failedOlder = false;
  String _query = '';
  Object? _error;
  int _generation = 0;
  Timer? _searchTimer;
  final _search = TextEditingController();

  FarmActivityFilter get _filter =>
      FarmActivityFilter(source: _source, product: _product, query: _query);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant FarmActivityFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.farmId != widget.farmId) _load();
  }

  Future<void> _load({bool older = false}) async {
    if (older && (_loading || _next == null)) return;
    final generation = ++_generation;
    final repository = ref.read(farmActivityRepositoryProvider);
    final farm = widget.farmId;
    final filter = _filter;
    var cursor = older ? _next : null;
    setState(() {
      _loading = true;
      _error = null;
      if (!older) {
        _items = [];
        _next = null;
      }
    });
    try {
      FarmActivityPage page;
      // A rare filter may have no matches in the first source window. Keep
      // following the cursor before claiming the farm has no matching history.
      do {
        page = await repository.load(farm, filter: filter, before: cursor);
        if (!mounted || generation != _generation) return;
        cursor = page.next;
      } while (page.items.isEmpty && cursor != null);
      setState(() {
        _items = {
          for (final item in [..._items, ...page.items]) item.key: item,
        }.values.toList();
        _next = page.next;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _failedOlder = older;
        _loading = false;
      });
    }
  }

  String get _errorMessage {
    final error = _error;
    if (error is PostgrestException && error.code == 'PGRST202') {
      return 'Activity needs the latest database update. Please contact support.';
    }
    if (error is PostgrestException && error.code == '42501') {
      return error.message;
    }
    if (error is FormatException) return error.message;
    return 'Could not load Activity. Try again.';
  }

  void _choose(_FilterChoice choice) {
    _searchTimer?.cancel();
    setState(() {
      _source = choice.source ?? _source;
      _product = choice.product ?? _product;
      _query = _search.text.trim();
    });
    _load();
  }

  void _searchChanged(String value) {
    _searchTimer?.cancel();
    ++_generation;
    setState(() {
      _query = value.trim();
      _items = [];
      _next = null;
      _error = null;
      _loading = true;
    });
    _searchTimer = Timer(const Duration(milliseconds: 300), () => _load());
  }

  void _clearFilters() {
    _searchTimer?.cancel();
    _search.clear();
    setState(() {
      _source = FarmActivitySource.all;
      _product = FarmActivityProduct.all;
      _query = '';
    });
    _load();
  }

  List<PopupMenuEntry<_FilterChoice>> _menu(BuildContext context) {
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, color: AquaColors.muted),
      ),
    );
    Widget option(String text, bool selected, {IconData? icon}) => Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: AquaColors.muted),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              color: AquaColors.ink,
              fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
            ),
          ),
        ),
        if (selected)
          const Icon(Icons.check_rounded, size: 18, color: AquaColors.brand),
      ],
    );
    return [
      PopupMenuItem(enabled: false, height: 28, child: heading('Activity')),
      for (final source in FarmActivitySource.values)
        PopupMenuItem(
          key: ValueKey('farm-activity-source-${source.name}'),
          height: 42,
          value: _FilterChoice.source(source),
          child: option(
            source.label,
            _source == source,
            icon: switch (source) {
              FarmActivitySource.all => Icons.home_outlined,
              FarmActivitySource.ponds => Icons.waves_outlined,
              FarmActivitySource.store => Icons.warehouse_outlined,
            },
          ),
        ),
      const PopupMenuDivider(),
      PopupMenuItem(enabled: false, height: 28, child: heading('Product')),
      for (final product in FarmActivityProduct.values)
        PopupMenuItem(
          key: ValueKey('farm-activity-product-${product.name}'),
          height: 42,
          value: _FilterChoice.product(product),
          child: option(product.label, _product == product),
        ),
    ];
  }

  Widget _filterButton() => PopupMenuButton<_FilterChoice>(
    key: const ValueKey('farm-activity-filter'),
    tooltip: 'Choose activity and product',
    position: PopupMenuPosition.under,
    color: Colors.white,
    constraints: const BoxConstraints(minWidth: 240, maxWidth: 290),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    itemBuilder: _menu,
    onSelected: _choose,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _source.label,
                  style: const TextStyle(
                    color: AquaColors.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (_product != FarmActivityProduct.all)
                  Text(
                    _product.label,
                    style: const TextStyle(
                      color: AquaColors.muted,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 20,
            color: AquaColors.ink,
          ),
        ],
      ),
    ),
  );

  Widget _sortControl() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        'Sort by',
        style: TextStyle(fontSize: 12, color: AquaColors.muted),
      ),
      const SizedBox(width: 6),
      DropdownButtonHideUnderline(
        child: DropdownButton<_Sort>(
          key: const ValueKey('farm-activity-sort'),
          value: _sort,
          dropdownColor: Colors.white,
          borderRadius: BorderRadius.circular(8),
          elevation: 3,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 20,
            color: AquaColors.ink,
          ),
          style: Theme.of(context).textTheme.bodySmall!.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: AquaColors.ink,
          ),
          items: const [
            DropdownMenuItem(value: _Sort.time, child: Text('Time')),
            DropdownMenuItem(value: _Sort.ponds, child: Text('Ponds')),
          ],
          onChanged: (sort) {
            if (sort != null) setState(() => _sort = sort);
          },
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final items = [..._items]
      ..sort((a, b) {
        final day = b.date.compareTo(a.date);
        if (day != 0) return day;
        if (_sort == _Sort.ponds) {
          final name = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          if (name != 0) return name;
        }
        return compareFarmActivity(a, b);
      });
    final entries = <Object>[];
    String? date;
    for (final item in items) {
      if (item.date != date) entries.add(date = item.date);
      entries.add(item);
    }
    final filtered =
        _source != FarmActivitySource.all ||
        _product != FarmActivityProduct.all ||
        _query.isNotEmpty;
    return InventoryPage(
      title: 'Activity',
      subtitle: widget.farmName,
      backgroundColor: Colors.white,
      toolbarHeight: math.max(74, (26 + 18) * scale + 14),
      actions: [
        IconButton(
          tooltip: _searchOpen ? 'Close search' : 'Search activity',
          icon: Icon(
            _searchOpen ? Icons.close_rounded : Icons.search_rounded,
            size: 21,
          ),
          onPressed: () {
            setState(() => _searchOpen = !_searchOpen);
            if (!_searchOpen && _search.text.isNotEmpty) {
              _search.clear();
              _query = '';
              _searchTimer?.cancel();
              _load();
            }
          },
        ),
        IconButton(
          tooltip: 'Refresh activity',
          onPressed: _loading ? null : () => _load(),
          icon: const Icon(Icons.refresh_rounded, size: 21),
        ),
      ],
      bottomNavigationBar: const RoleNav(role: 'farmer', index: 1),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            children: [
              if (_searchOpen)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    key: const ValueKey('farm-activity-search'),
                    controller: _search,
                    onChanged: _searchChanged,
                    style: const TextStyle(fontSize: 12),
                    decoration: const InputDecoration(
                      hintText: 'Search activity, product or person',
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                      isDense: true,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final filter = _filterButton();
                    final sort = _sortControl();
                    if (scale > 1.4 && constraints.maxWidth < 500) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(alignment: Alignment.centerLeft, child: filter),
                          Align(alignment: Alignment.centerRight, child: sort),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: filter),
                        const SizedBox(width: 8),
                        sort,
                      ],
                    );
                  },
                ),
              ),
              const _ActivityRow.header(),
              if (_loading && _items.isNotEmpty)
                const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: CustomScrollView(
                    key: ValueKey('farm-activity-list-${_filter.key}'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      if (_items.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: _loading
                                ? const CircularProgressIndicator()
                                : Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          _error != null
                                              ? _errorMessage
                                              : filtered
                                              ? 'No matching Activity'
                                              : 'No Activity yet',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            color: AquaColors.muted,
                                          ),
                                        ),
                                        if (_error != null)
                                          TextButton(
                                            onPressed: () => _load(),
                                            child: const Text('Retry'),
                                          )
                                        else if (filtered)
                                          TextButton(
                                            onPressed: _clearFilters,
                                            child: const Text('Clear filters'),
                                          )
                                        else
                                          const Padding(
                                            padding: EdgeInsets.only(top: 6),
                                            child: Text(
                                              'Pond and Store changes will appear here.',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: AquaColors.muted,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                          ),
                        )
                      else ...[
                        SliverList.builder(
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            if (entry is String) {
                              return Container(
                                color: const Color(0xFFF3F5F5),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                                child: Text(
                                  DateFormat(
                                    'EEEE, d MMMM y',
                                  ).format(DateTime.parse(entry)),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AquaColors.muted,
                                  ),
                                ),
                              );
                            }
                            final activity = entry as FarmActivity;
                            return _ActivityRow(
                              key: ValueKey('farm-activity-${activity.key}'),
                              activity: activity,
                              onTap: () {
                                if (activity.pond case final pond?) {
                                  showPondActivityDetails(
                                    context,
                                    pond,
                                    widget.farmName,
                                  );
                                } else {
                                  showStoreActivityDetails(
                                    context,
                                    activity.store!,
                                  );
                                }
                              },
                            );
                          },
                        ),
                        if (_error != null)
                          SliverToBoxAdapter(
                            child: Column(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Text(
                                    _errorMessage,
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => _load(older: _failedOlder),
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          )
                        else if (_next != null)
                          SliverToBoxAdapter(
                            child: Center(
                              child: TextButton(
                                onPressed: _loading
                                    ? null
                                    : () => _load(older: true),
                                child: Text(
                                  _loading ? 'Loading…' : 'Load older activity',
                                ),
                              ),
                            ),
                          ),
                        const SliverToBoxAdapter(child: SizedBox(height: 24)),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({super.key, required this.activity, required this.onTap})
    : header = false;
  const _ActivityRow.header() : activity = null, onTap = null, header = true;

  final FarmActivity? activity;
  final VoidCallback? onTap;
  final bool header;

  @override
  Widget build(BuildContext context) {
    final a = activity;
    final appearance = a?.pond != null
        ? pondActivityAppearance(a!.pond!.type)
        : storeActivityAppearance(a?.store?.type ?? '');
    Widget cell(
      String text, {
      String? secondary,
      Widget? leading,
      Color? color,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (leading != null) ...[leading, const SizedBox(width: 4)],
            Expanded(
              child: Text(
                text,
                style: color == null
                    ? null
                    : TextStyle(color: color, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
        if (secondary != null) ...[
          const SizedBox(height: 5),
          Text(secondary, style: const TextStyle(color: AquaColors.muted)),
        ],
      ],
    );
    final row = Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(
            color: header ? AquaColors.line : const Color(0xFFF1F3F3),
          ),
        ),
      ),
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: header ? 12 : 16),
      child: DefaultTextStyle(
        style: Theme.of(context).textTheme.bodySmall!.copyWith(
          fontSize: 12,
          height: 1.4,
          fontWeight: header ? FontWeight.w600 : FontWeight.w400,
          color: AquaColors.ink,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 96,
              child: header
                  ? const Text('Activity')
                  : cell(
                      a!.action,
                      secondary: a.time,
                      leading: Icon(
                        appearance.$2,
                        size: 15,
                        color: appearance.$1,
                      ),
                      color: appearance.$1,
                    ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 122,
              child: header ? const Text('Product') : cell(a!.product),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 94,
              child: header ? const Text('Quantity') : cell(a!.quantity),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 100,
              child: header
                  ? const Text('Name')
                  : cell(
                      a!.name,
                      secondary: a.actor,
                      leading: Icon(
                        a.pond == null
                            ? Icons.warehouse_outlined
                            : Icons.waves_outlined,
                        size: 13,
                        color: AquaColors.muted,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 500 &&
            MediaQuery.textScalerOf(context).scale(1) > 1.4) {
          final accessible = Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(
              horizontal: 16,
              vertical: header ? 12 : 16,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(bottom: BorderSide(color: AquaColors.line)),
            ),
            child: DefaultTextStyle(
              style: Theme.of(context).textTheme.bodySmall!.copyWith(
                fontSize: 12,
                height: 1.4,
                color: AquaColors.ink,
              ),
              child: header
                  ? const Text(
                      'Activity details',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 16,
                          runSpacing: 5,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  appearance.$2,
                                  size: 18,
                                  color: appearance.$1,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  a!.action,
                                  style: TextStyle(
                                    color: appearance.$1,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              a.time,
                              style: const TextStyle(color: AquaColors.muted),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          a.product,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        Text('Quantity: ${a.quantity}'),
                        const SizedBox(height: 8),
                        Text(a.name),
                        const SizedBox(height: 5),
                        Text(
                          'Recorded by ${a.actor}',
                          style: const TextStyle(color: AquaColors.muted),
                        ),
                      ],
                    ),
            ),
          );
          return header ? accessible : InkWell(onTap: onTap, child: accessible);
        }
        return header ? row : InkWell(onTap: onTap, child: row);
      },
    );
  }
}
