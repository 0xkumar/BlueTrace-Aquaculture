import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/data/store_activity_repository.dart';
import '../../core/domain/store_activity.dart';
import 'inventory_design.dart';
import 'store_activity_details_sheet.dart';

class StoreActivityScreen extends ConsumerStatefulWidget {
  const StoreActivityScreen({
    super.key,
    required this.farmId,
    required this.farmName,
  });
  final String farmId, farmName;

  @override
  ConsumerState<StoreActivityScreen> createState() =>
      _StoreActivityScreenState();
}

class _StoreActivityScreenState extends ConsumerState<StoreActivityScreen> {
  List<StoreActivity> _items = [];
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
    if (older && _loading) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ref
          .read(storeActivityRepositoryProvider)
          .load(widget.farmId, before: older ? _items.lastOrNull : null);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items = older ? [..._items, ...page.items] : page.items;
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

  String get _errorMessage {
    final error = _error;
    if (error is PostgrestException && error.code == 'PGRST202') {
      return 'Activity needs the latest database update. Please contact support.';
    }
    if (error is FormatException) return error.message.toString();
    if (error is PostgrestException && error.code == '42501') {
      return error.message;
    }
    return 'Could not load Store activity. Try again.';
  }

  @override
  Widget build(BuildContext context) {
    final entries = <Object>[];
    String? date;
    for (final item in _items) {
      if (item.date != date) {
        entries.add(item.date);
        date = item.date;
      }
      entries.add(item);
    }
    return InventoryPage(
      title: 'Store Activity',
      subtitle: widget.farmName,
      backgroundColor: Colors.white,
      actions: [
        IconButton(
          tooltip: 'Refresh activity',
          onPressed: _loading ? null : () => _load(),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: Column(
        children: [
          const _ActivityColumns(
            header: true,
            activity: 'Activity',
            product: 'Product',
            actor: 'User name',
          ),
          if (_loading && _items.isNotEmpty)
            const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: CustomScrollView(
                key: const PageStorageKey('store-activity-list'),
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
                                          ? 'No Store activity yet'
                                          : _errorMessage,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: InventoryPalette.muted,
                                      ),
                                    ),
                                    if (_error == null)
                                      const Padding(
                                        padding: EdgeInsets.only(top: 6),
                                        child: Text(
                                          'Store changes will appear here.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: InventoryPalette.muted,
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
                        final activity = entry as StoreActivity;
                        return InkWell(
                          key: ValueKey(activity.key),
                          onTap: () =>
                              showStoreActivityDetails(context, activity),
                          child: _ActivityColumns(
                            activity: activity.shortLabel,
                            product: activity.product,
                            actor: activity.actor,
                            type: activity.type,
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
                                onPressed: () => _load(older: _failedOlder),
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (_hasMore && _error == null)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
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
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityColumns extends StatelessWidget {
  const _ActivityColumns({
    required this.activity,
    required this.product,
    required this.actor,
    this.type,
    this.header = false,
  });
  final String activity, product, actor;
  final String? type;
  final bool header;
  @override
  Widget build(BuildContext context) {
    final (color, icon) = storeActivityAppearance(type ?? '');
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
              flex: 35,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 24,
                    child: header ? null : Icon(icon, size: 17, color: color),
                  ),
                  Expanded(
                    child: Text(
                      activity,
                      key: header
                          ? const ValueKey('activity-column-heading')
                          : null,
                      style: header
                          ? null
                          : TextStyle(
                              color: color,
                              fontWeight: FontWeight.w500,
                            ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(flex: 37, child: Text(product)),
            const SizedBox(width: 10),
            Expanded(flex: 28, child: Text(actor)),
          ],
        ),
      ),
    );
  }
}
