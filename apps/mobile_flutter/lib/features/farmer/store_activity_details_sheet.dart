import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/domain/store_activity.dart';
import 'inventory_design.dart';

(Color, IconData) storeActivityAppearance(String type) => switch (type) {
  'purchase_added' => (const Color(0xFF16804A), Icons.add_rounded),
  'purchase_edited' ||
  'stock_removal_edited' => (const Color(0xFF1976D2), Icons.edit_outlined),
  'purchase_deleted' ||
  'stock_removed' => (const Color(0xFFC73E42), Icons.remove_rounded),
  'stock_blocked' => (const Color(0xFF9A6410), Icons.block_outlined),
  'pack_retired' ||
  'product_archived' => (InventoryPalette.muted, Icons.inventory_2_outlined),
  'farm_reset' => (const Color(0xFFC73E42), Icons.restart_alt_rounded),
  _ => (const Color(0xFF16804A), Icons.restore_rounded),
};

Future<void> showStoreActivityDetails(
  BuildContext context,
  StoreActivity activity,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.white,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  builder: (context) => SizedBox(
    key: const ValueKey('store-activity-details'),
    height: MediaQuery.sizeOf(context).height * .5,
    child: StoreActivityDetails(activity: activity),
  ),
);

class StoreActivityDetails extends StatelessWidget {
  const StoreActivityDetails({super.key, required this.activity});
  final StoreActivity activity;

  @override
  Widget build(BuildContext context) {
    final a = activity;
    final (color, icon) = storeActivityAppearance(a.type);
    final editing =
        a.type == 'purchase_edited' || a.type == 'stock_removal_edited';
    final original = a.original;
    final addedAt = DateTime.tryParse(original?['added_at']?.toString() ?? '');
    final addedDisplay =
        original?['added_display']?.toString() ??
        (addedAt == null
            ? null
            : '${DateFormat('d MMM yyyy, h:mm a').format(addedAt.toUtc())} UTC');
    final beforeFields = a.beforeFields, afterFields = a.afterFields;
    return DefaultTextStyle(
      style: Theme.of(context).textTheme.bodySmall!.copyWith(
        fontSize: 12,
        height: 1.4,
        color: InventoryPalette.ink,
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 34,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFD5DCDD),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 16, right: 8, top: 2),
            child: Row(
              children: [
                Icon(icon, color: color, size: 19),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    a.label,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close details',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                16 + MediaQuery.paddingOf(context).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (original?['added_by'] != null ||
                      addedDisplay != null) ...[
                    Text(
                      'Added by ${original?['added_by'] ?? 'Name not recorded'}${addedDisplay == null ? '' : ' · $addedDisplay'}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: InventoryPalette.muted,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (a.before != null || a.after != null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (editing || a.before != null)
                          Expanded(
                            child: _SnapshotCard(
                              title: editing ? 'Before edit' : 'Before change',
                              value: a.before,
                              fields: beforeFields,
                              changed: const {},
                            ),
                          ),
                        if ((editing || a.before != null) &&
                            (editing || a.after != null))
                          const SizedBox(width: 10),
                        if (editing || a.after != null)
                          Expanded(
                            child: _SnapshotCard(
                              title: editing ? 'After edit' : 'After change',
                              value: a.after,
                              fields: afterFields,
                              changed: {
                                for (final k in afterFields.keys)
                                  if (beforeFields[k] != afterFields[k] &&
                                      a.before != null)
                                    k,
                              },
                            ),
                          ),
                      ],
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'Purchase details were not saved for this older activity.',
                      ),
                    ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .06),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          editing && a.changes.isNotEmpty
                              ? '${a.actor} changed ${a.changes.length == 1 && a.changes.first.startsWith('Quantity:') ? 'the quantity' : 'this record'}'
                              : '${a.actor} · ${a.label}',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: color,
                          ),
                        ),
                        if (a.changes.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          for (final change in a.changes) Text(change),
                          if (a.before?['quantity'] is num &&
                              a.after?['quantity'] is num &&
                              a.before?['unit'] == a.after?['unit'] &&
                              a.before?['quantity'] != a.after?['quantity'])
                            Text(
                              '${activityNumber(((a.after!['quantity'] as num) - (a.before!['quantity'] as num)).abs())} ${a.after!['unit']} ${(a.after!['quantity'] as num) > (a.before!['quantity'] as num) ? 'more' : 'less'}',
                              style: TextStyle(
                                color:
                                    (a.after!['quantity'] as num) <
                                        (a.before!['quantity'] as num)
                                    ? const Color(0xFFC73E42)
                                    : const Color(0xFF16804A),
                              ),
                            ),
                        ] else if (editing)
                          Text(
                            a.before != null && a.after != null
                                ? 'No purchase fields changed.'
                                : 'A complete comparison is unavailable for this older edit.',
                          )
                        else if (a.type == 'purchase_deleted' ||
                            a.type == 'stock_removal_reversed')
                          const Text('This record was removed from Store.')
                        else if (a.type == 'farm_reset')
                          const Text(
                            'Operational data reset. Farm setup and team kept.',
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Time of change · ${DateFormat('d MMM yyyy').format(DateTime.parse(a.date))} · ${a.time} (farm time)',
                    style: const TextStyle(
                      fontSize: 11,
                      color: InventoryPalette.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SnapshotCard extends StatelessWidget {
  const _SnapshotCard({
    required this.title,
    required this.value,
    required this.fields,
    required this.changed,
  });
  final String title;
  final Map<String, dynamic>? value;
  final Map<String, String> fields;
  final Set<String> changed;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      border: Border.all(color: InventoryPalette.line),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 11,
            color: InventoryPalette.muted,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        if (value == null)
          const Text('Details not recorded')
        else ...[
          Text(
            value!['name']?.toString() ?? 'Product not recorded',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (value!['category'] != null)
            Text(
              value!['category'].toString(),
              style: const TextStyle(
                fontSize: 11,
                color: InventoryPalette.muted,
              ),
            ),
          const SizedBox(height: 8),
          for (final entry in fields.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final label = Text(
                    entry.key,
                    style: const TextStyle(
                      fontSize: 10,
                      color: InventoryPalette.muted,
                    ),
                  );
                  final detail = Text(
                    entry.value,
                    textAlign:
                        constraints.maxWidth >= 140 &&
                            MediaQuery.textScalerOf(context).scale(12) <= 13
                        ? TextAlign.end
                        : TextAlign.start,
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      color: changed.contains(entry.key)
                          ? const Color(0xFF1976D2)
                          : InventoryPalette.ink,
                    ),
                  );
                  if (constraints.maxWidth >= 140 &&
                      MediaQuery.textScalerOf(context).scale(12) <= 13) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 4, child: label),
                        const SizedBox(width: 6),
                        Expanded(flex: 6, child: detail),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [label, detail],
                  );
                },
              ),
            ),
        ],
      ],
    ),
  );
}
