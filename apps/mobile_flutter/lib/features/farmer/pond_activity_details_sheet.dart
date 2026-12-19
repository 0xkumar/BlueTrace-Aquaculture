import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/domain/pond_activity.dart';
import 'inventory_design.dart';

(Color, IconData) pondActivityAppearance(String type) => switch (type) {
  'Add' => (const Color(0xFF16804A), Icons.add_rounded),
  'Edit' => (const Color(0xFF1976D2), Icons.edit_outlined),
  _ => (const Color(0xFFC73E42), Icons.remove_rounded),
};

Future<void> showPondActivityDetails(
  BuildContext context,
  PondActivity activity,
  String farmName,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.white,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  builder: (context) => SizedBox(
    key: const ValueKey('pond-activity-details'),
    height:
        MediaQuery.sizeOf(context).height *
        (activity.type == 'Edit' ? .72 : .58),
    child: PondActivityDetails(activity: activity, farmName: farmName),
  ),
);

class PondActivityDetails extends StatelessWidget {
  const PondActivityDetails({
    super.key,
    required this.activity,
    required this.farmName,
  });
  final PondActivity activity;
  final String farmName;

  @override
  Widget build(BuildContext context) {
    final a = activity;
    final (color, icon) = pondActivityAppearance(a.type);
    final localTime = DateTime.parse('${a.date}T${a.time}');
    final editing = a.type == 'Edit';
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
              color: InventoryPalette.line,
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
                    a.title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: color,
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
                20 + MediaQuery.paddingOf(context).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${a.pond} · $farmName',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    a.actedBy,
                    style: const TextStyle(color: InventoryPalette.muted),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${DateFormat('d MMM yyyy, h:mm a').format(localTime)} (farm time)',
                    style: const TextStyle(color: InventoryPalette.muted),
                  ),
                  const SizedBox(height: 18),
                  if (editing)
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final before = _Snapshot(
                          title: 'Before edit',
                          value: a.before!,
                          other: a.after,
                          after: false,
                        );
                        final after = _Snapshot(
                          title: 'After edit',
                          value: a.after!,
                          other: a.before,
                          after: true,
                        );
                        if (constraints.maxWidth < 340 ||
                            MediaQuery.textScalerOf(context).scale(12) > 16) {
                          return Column(
                            children: [
                              before,
                              const SizedBox(height: 12),
                              after,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: before),
                            const SizedBox(width: 10),
                            Expanded(child: after),
                          ],
                        );
                      },
                    )
                  else ...[
                    _DetailRow(label: 'Category', value: a.category),
                    for (final field in pondActivityFields(a.value).entries)
                      _DetailRow(
                        label: pondActivityFieldLabel(field.key),
                        value: field.value,
                        emphasized: field.key == 'quantity',
                      ),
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

class _Snapshot extends StatelessWidget {
  const _Snapshot({
    required this.title,
    required this.value,
    this.other,
    required this.after,
  });
  final String title;
  final Map<String, dynamic> value;
  final Map<String, dynamic>? other;
  final bool after;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: after ? const Color(0xFFF4F9FA) : Colors.white,
      border: Border.all(color: InventoryPalette.line),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        for (final key in {
          ...pondActivityFields(value).keys,
          ...pondActivityFields(other ?? {}).keys,
        }) ...[
          const SizedBox(height: 10),
          Text(
            pondActivityFieldLabel(key),
            style: const TextStyle(fontSize: 11, color: InventoryPalette.muted),
          ),
          const SizedBox(height: 3),
          Text(
            pondActivityFields(value)[key] ?? '—',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: after && jsonEncode(value[key]) != jsonEncode(other?[key])
                  ? InventoryPalette.blue
                  : InventoryPalette.ink,
            ),
          ),
        ],
      ],
    ),
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.emphasized = false,
  });
  final String label, value;
  final bool emphasized;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 15),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: Color(0xFFEDF1F2))),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: InventoryPalette.muted),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 13,
              fontWeight: emphasized ? FontWeight.w700 : FontWeight.w600,
              color: emphasized ? InventoryPalette.blue : InventoryPalette.ink,
            ),
          ),
        ),
      ],
    ),
  );
}
