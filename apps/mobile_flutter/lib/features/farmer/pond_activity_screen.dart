import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/data/pond_activity_repository.dart';
import '../../core/domain/pond_activity.dart';
import 'inventory_design.dart';
import 'pond_activity_details_sheet.dart';

class PondActivityScreen extends ConsumerStatefulWidget {
  const PondActivityScreen({
    super.key,
    required this.farmId,
    required this.farmName,
  });
  final String farmId, farmName;

  @override
  ConsumerState<PondActivityScreen> createState() => _PondActivityScreenState();
}

class _PondActivityScreenState extends ConsumerState<PondActivityScreen> {
  PondActivitySort _sort = PondActivitySort.ponds;
  List<PondActivity> _items = [];
  bool _loading = true, _hasMore = false;
  Object? _error;
  bool _failedOlder = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool older = false}) async {
    if (older && (_loading || _items.isEmpty)) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ref
          .read(pondActivityRepositoryProvider)
          .load(widget.farmId, before: older ? _items.lastOrNull : null);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items = older
            ? {
                for (final item in [..._items, ...page.items]) item.key: item,
              }.values.toList()
            : page.items;
        _hasMore = page.hasMore;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = error;
        _failedOlder = older;
      });
    }
  }

  @override
  void didUpdateWidget(covariant PondActivityScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.farmId != widget.farmId) {
      _items = [];
      _hasMore = false;
      _load();
    }
  }

  String get _errorMessage {
    final error = _error;
    if (error is PostgrestException && error.code == 'PGRST202') {
      return 'Activity needs the latest database update. Please contact support.';
    }
    if (error is FormatException) return error.message.toString();
    if (error is PostgrestException && error.code == '42501') {
      return error.message;
    }
    return 'Could not load Pond Activity. Try again.';
  }

  @override
  Widget build(BuildContext context) {
    final entries = <Object>[];
    String? date;
    for (final item in sortedPondActivities(_items, _sort)) {
      if (item.date != date) {
        entries.add(item.date);
        date = item.date;
      }
      entries.add(item);
    }
    return InventoryPage(
      title: 'Pond Activity',
      subtitle: widget.farmName,
      backgroundColor: Colors.white,
      actions: [
        IconButton(
          tooltip: 'Refresh activity',
          onPressed: _loading ? null : () => _load(),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
          final width = math.max(
            constraints.maxWidth,
            320.0 * math.max(1.0, scale),
          );
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: width,
              height: constraints.maxHeight,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SizedBox(
                      height: 48,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          const Text(
                            'Sort by',
                            style: TextStyle(
                              fontSize: 12,
                              color: InventoryPalette.muted,
                            ),
                          ),
                          const SizedBox(width: 12),
                          DropdownButtonHideUnderline(
                            child: DropdownButton<PondActivitySort>(
                              key: const ValueKey('activity-sort-dropdown'),
                              value: _sort,
                              dropdownColor: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              elevation: 3,
                              icon: const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 20,
                                color: InventoryPalette.ink,
                              ),
                              style: Theme.of(context).textTheme.bodySmall!
                                  .copyWith(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: InventoryPalette.ink,
                                  ),
                              items: const [
                                DropdownMenuItem(
                                  value: PondActivitySort.ponds,
                                  child: Text('Ponds'),
                                ),
                                DropdownMenuItem(
                                  value: PondActivitySort.time,
                                  child: Text('Time'),
                                ),
                              ],
                              onChanged: (value) {
                                if (value != null) {
                                  setState(() => _sort = value);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const _ActivityColumns(
                    header: true,
                    activity: 'Activity',
                    product: 'Product',
                    quantity: 'Quantity',
                    pond: 'Name',
                  ),
                  if (_loading && _items.isNotEmpty)
                    const LinearProgressIndicator(minHeight: 2),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: CustomScrollView(
                        key: const PageStorageKey('pond-activity-list'),
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: [
                          if (_items.isEmpty)
                            SliverFillRemaining(
                              hasScrollBody: false,
                              child: Center(
                                child: _loading
                                    ? const CircularProgressIndicator()
                                    : Padding(
                                        padding: const EdgeInsets.all(28),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              _error == null
                                                  ? 'No Pond Activity yet'
                                                  : _errorMessage,
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                color: InventoryPalette.muted,
                                              ),
                                            ),
                                            if (_error == null)
                                              const Padding(
                                                padding: EdgeInsets.only(
                                                  top: 6,
                                                ),
                                                child: Text(
                                                  'Pond changes will appear here.',
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color:
                                                        InventoryPalette.muted,
                                                  ),
                                                ),
                                              ),
                                            if (_error != null)
                                              TextButton(
                                                onPressed: () => _load(),
                                                child: const Text('Retry'),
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
                                    key: ValueKey('activity-date-$entry'),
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
                                        color: InventoryPalette.muted,
                                      ),
                                    ),
                                  );
                                }
                                final activity = entry as PondActivity;
                                return InkWell(
                                  key: ValueKey(
                                    'pond-activity-row-${activity.key}',
                                  ),
                                  onTap: () => showPondActivityDetails(
                                    context,
                                    activity,
                                    widget.farmName,
                                  ),
                                  child: _ActivityColumns(
                                    activity: activity.type,
                                    product: activity.productLabel,
                                    quantity: activity.quantity,
                                    pond: activity.pond,
                                    type: activity.type,
                                    time: activity.time,
                                  ),
                                );
                              },
                            ),
                            if (_error != null)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    children: [
                                      Text(
                                        _errorMessage,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      TextButton(
                                        onPressed: () =>
                                            _load(older: _failedOlder),
                                        child: const Text('Retry'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            if (_hasMore && _error == null)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  child: Center(
                                    child: TextButton(
                                      onPressed: _loading
                                          ? null
                                          : () => _load(older: true),
                                      child: Text(
                                        _loading
                                            ? 'Loading…'
                                            : 'Load older activity',
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            const SliverToBoxAdapter(
                              child: SizedBox(height: 24),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ActivityColumns extends StatelessWidget {
  const _ActivityColumns({
    required this.activity,
    required this.product,
    required this.quantity,
    required this.pond,
    this.type,
    this.time,
    this.header = false,
  });
  final String activity, product, quantity, pond;
  final String? type, time;
  final bool header;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = pondActivityAppearance(type ?? 'Add');
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(
            color: header ? InventoryPalette.line : const Color(0xFFF1F3F3),
          ),
        ),
      ),
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: header ? 12 : 16),
      child: DefaultTextStyle(
        style: Theme.of(context).textTheme.bodySmall!.copyWith(
          fontSize: 12,
          height: 1.4,
          color: InventoryPalette.ink,
          fontWeight: header ? FontWeight.w600 : FontWeight.w400,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 78,
              child: header
                  ? Text(activity)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(icon, size: 15, color: color),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                activity,
                                style: TextStyle(
                                  color: color,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          time ?? '',
                          style: const TextStyle(
                            fontSize: 11,
                            height: 1.4,
                            fontWeight: FontWeight.w400,
                            color: InventoryPalette.muted,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(width: 8),
            Expanded(flex: 86, child: Text(product)),
            const SizedBox(width: 8),
            Expanded(flex: 78, child: Text(quantity)),
            const SizedBox(width: 8),
            Expanded(flex: 92, child: Text(pond)),
          ],
        ),
      ),
    );
  }
}
