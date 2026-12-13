import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/data/inventory_repository.dart';
import '../../core/data/seed_repository.dart';
import '../../core/domain/store_purchase_dependencies.dart';
import 'inventory_screen.dart' show inventoryError;
import 'store_edit_screen.dart' show refreshStoreEdits;

class StorePurchaseManagementScreen extends ConsumerStatefulWidget {
  const StorePurchaseManagementScreen({
    super.key,
    required this.farm,
    required this.receiptId,
    required this.name,
    required this.unit,
  });
  final FarmChoice farm;
  final String receiptId, name, unit;
  @override
  ConsumerState<StorePurchaseManagementScreen> createState() =>
      _StorePurchaseManagementState();
}

class _StorePurchaseManagementState
    extends ConsumerState<StorePurchaseManagementScreen> {
  StorePurchaseDependencies? details;
  String? error;
  bool loading = true, busy = false;
  final requests = <String, String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
      details = null;
    });
    try {
      final value = await ref
          .read(inventoryRepositoryProvider)
          .purchaseDependencies(widget.farm.id, widget.receiptId);
      if (mounted) setState(() => details = value);
    } catch (e) {
      if (mounted) setState(() => error = inventoryError(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _block(StorePurchaseDependencies value) async {
    final blocked = !value.blocked;
    if (!await _confirm(
          blocked ? 'Block remaining stock?' : 'Restore available stock?',
          blocked
              ? 'Remaining stock from this purchase will stay in Store, but cannot supply new pond usage or stock removals. Existing history is kept.'
              : 'Remaining stock from this purchase will be available for pond usage and stock removals again.',
          blocked ? 'Block stock' : 'Restore stock',
        ) ||
        !mounted) {
      return;
    }
    await _run(
      () => ref
          .read(inventoryRepositoryProvider)
          .setPurchaseBlocked(
            farmId: widget.farm.id,
            receiptId: widget.receiptId,
            blocked: blocked,
            expectedRevision: value.revision,
            request: requests.putIfAbsent(
              'block:$blocked:${value.revision}',
              () => const Uuid().v4(),
            ),
          ),
    );
  }

  Future<void> _delete(StorePurchaseDependencies value) async {
    if (!await _confirm(
          'Delete purchase?',
          'This purchase has no linked usage. Its remaining quantity will be removed from Store.',
          'Delete purchase',
        ) ||
        !mounted) {
      return;
    }
    await _run(() async {
      await ref
          .read(inventoryRepositoryProvider)
          .deletePurchase(
            farmId: widget.farm.id,
            receiptId: widget.receiptId,
            expectedRevision: value.revision,
            request: requests.putIfAbsent(
              'delete:${value.revision}',
              () => const Uuid().v4(),
            ),
          );
      if (mounted) Navigator.pop(context, true);
    }, refresh: false);
  }

  Future<void> _reverse(StorePurchaseDependency item) async {
    if (!await _confirm(
          'Reverse stock removal?',
          'Reverse the entire ${inventoryNumber(item.totalQuantity)} ${widget.unit} removal only if it was entered by mistake. Stock will return to its original purchases, including any other purchase that supplied this removal.',
          'Reverse removal',
        ) ||
        !mounted) {
      return;
    }
    await _run(
      () => ref
          .read(inventoryRepositoryProvider)
          .reverseRemoval(
            farmId: widget.farm.id,
            removalId: item.id,
            expectedRevision: item.revision,
            request: requests.putIfAbsent(
              'reverse:${item.id}',
              () => const Uuid().v4(),
            ),
          ),
    );
  }

  Future<void> _run(
    Future<void> Function() action, {
    bool refresh = true,
  }) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
      if (mounted) {
        refreshStoreEdits(ref, widget.farm.id);
        if (refresh) await _load();
      }
    } catch (e) {
      if (mounted) setState(() => error = inventoryError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _review(StorePurchaseDependency item) async {
    final pond = item.pondId;
    if (pond == null) return;
    final crop = item.cropId;
    final tab = item.kind == 'Feed' ? 0 : 1;
    final route = crop == null || ref.read(inventoryRepositoryProvider).demo
        ? '/farmer/pond/$pond/history'
        : '/farmer/pond/$pond/cycles/$crop/records?tab=$tab';
    await context.push(route);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final value = details;
    return Scaffold(
      appBar: AppBar(title: const Text('Purchase options')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(widget.name, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              if (loading) const LinearProgressIndicator(),
              if (error != null) ...[
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                TextButton(
                  onPressed: busy ? null : _load,
                  child: const Text('Check again'),
                ),
              ],
              if (value != null && !loading) ...[
                Text(
                  'Remaining: ${inventoryNumber(value.remaining)} ${widget.unit} · ${value.blocked ? 'Blocked from new use' : 'Available for use'}',
                ),
                const SizedBox(height: 16),
                Text(
                  value.protected
                      ? 'This purchase contributes to a closed or nursery-transferred cycle. Purchase details and linked history are protected. You can block its remaining stock.'
                      : value.items.isEmpty
                      ? 'This purchase has no linked pond usage or stock removals.'
                      : 'Review the linked records below. Correct or remove entries only if they were entered by mistake. Deleting genuine usage would return stock that was physically consumed.',
                ),
                const SizedBox(height: 16),
                for (final item in value.items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${item.pondName} · ${item.kind}',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${item.date == null ? 'Date unavailable' : DateFormat('d MMM yyyy').format(item.date!)}\n'
                          '${inventoryNumber(item.quantity)} ${widget.unit} from this purchase; '
                          '${inventoryNumber(item.totalQuantity)} ${widget.unit} in the full record'
                          '${item.closed
                              ? '\nClosed cycle'
                              : item.protected
                              ? '\nNursery transfer history'
                              : ''}',
                        ),
                        if (item.kind == 'Removal' && value.canManage)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: busy ? null : () => _reverse(item),
                              child: const Text('Review reversal'),
                            ),
                          )
                        else if (item.pondId != null)
                          TextButton.icon(
                            onPressed: busy ? null : () => _review(item),
                            icon: const Icon(Icons.chevron_right),
                            label: const Text('Review record'),
                          ),
                      ],
                    ),
                  ),
                if (value.canManage) ...[
                  const SizedBox(height: 16),
                  if (value.remaining > 0 || value.blocked)
                    OutlinedButton.icon(
                      key: const ValueKey('purchase-block-stock'),
                      onPressed: busy ? null : () => _block(value),
                      icon: Icon(value.blocked ? Icons.lock_open : Icons.block),
                      label: Text(
                        value.blocked
                            ? 'Restore available stock'
                            : 'Block remaining stock',
                      ),
                    ),
                  if (value.canDelete)
                    TextButton(
                      key: const ValueKey('purchase-delete-after-review'),
                      onPressed: busy ? null : () => _delete(value),
                      child: const Text('Delete purchase'),
                    ),
                  if (value.protected)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => context.push('/farmer/farm-settings'),
                      child: const Text('Reset farm data for testing'),
                    ),
                ],
                TextButton(
                  onPressed: busy ? null : _load,
                  child: const Text('Check again'),
                ),
              ],
              if (busy) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
    );
  }
}
