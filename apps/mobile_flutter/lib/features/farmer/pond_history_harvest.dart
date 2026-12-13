import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/domain/pond_history_doc.dart';

/// One list gives the harvest page and revenue ledger identical numbering.
/// Older records without a creation time retain their repository tie order.
List<({PondHarvestHistoryEntry harvest, String label, int index})>
numberedPondHarvests(
  List<PondHarvestHistoryEntry> records, {
  bool newestFirst = true,
}) {
  final chronological = [for (var i = 0; i < records.length; i++) i]
    ..sort((a, b) {
      final order = records[a].date.compareTo(records[b].date);
      if (order != 0) return order;
      final created = (records[a].createdAt ?? records[a].date).compareTo(
        records[b].createdAt ?? records[b].date,
      );
      return created != 0 ? created : b.compareTo(a);
    });
  final labels = <int, String>{};
  var partial = 0;
  var full = 0;
  final fullCount = records.where((row) => !row.isPartial).length;
  for (final index in chronological) {
    labels[index] = records[index].isPartial
        ? 'Partial Harvest ${++partial}'
        : fullCount > 1
        ? 'Full Harvest ${++full}'
        : 'Full Harvest';
  }
  final newest = [...chronological]
    ..sort((a, b) {
      final created = (records[b].createdAt ?? records[b].date).compareTo(
        records[a].createdAt ?? records[a].date,
      );
      if (created != 0) return created;
      final day = records[b].date.compareTo(records[a].date);
      return day != 0 ? day : a.compareTo(b);
    });
  return [
    for (final index in newestFirst ? newest : chronological)
      (harvest: records[index], label: labels[index]!, index: index),
  ];
}

class PondHarvestRecords extends StatelessWidget {
  const PondHarvestRecords({
    super.key,
    required this.history,
    this.onEdit,
    this.onDelete,
    this.actionsEnabled = true,
  });
  final PondHistory history;
  final ValueChanged<PondHarvestHistoryEntry>? onEdit;
  final Future<void> Function(PondHarvestHistoryEntry)? onDelete;
  final bool actionsEnabled;

  @override
  Widget build(BuildContext context) {
    final records = numberedPondHarvests(history.harvestRecords);
    if (records.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Text(
          'No harvests have been recorded for this cycle.',
          style: TextStyle(color: AquaColors.muted, fontSize: 13),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in records)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _HarvestCard(
              key: ValueKey('harvest-record-${entry.index}'),
              history: history,
              harvest: entry.harvest,
              label: entry.label,
              onEdit: onEdit,
              onDelete: onDelete,
              actionsEnabled: actionsEnabled,
            ),
          ),
      ],
    );
  }
}

class _HarvestCard extends StatelessWidget {
  const _HarvestCard({
    super.key,
    required this.history,
    required this.harvest,
    required this.label,
    this.onEdit,
    this.onDelete,
    required this.actionsEnabled,
  });
  final PondHistory history;
  final PondHarvestHistoryEntry harvest;
  final String label;
  final ValueChanged<PondHarvestHistoryEntry>? onEdit;
  final Future<void> Function(PondHarvestHistoryEntry)? onDelete;
  final bool actionsEnabled;

  @override
  Widget build(BuildContext context) {
    final doc = pondHarvestDoc(history, harvest.date);
    final canSeeMoney = history.financials != null;
    final metrics = <(String, String)>[
      ('Harvest weight', '${_number(harvest.weightKg)} kg'),
      ('Shrimp count', '${_number(harvest.countPerKg)} shrimp/kg'),
      if (canSeeMoney) ...[
        ('Price per kg', _money(harvest.pricePerKg)),
        ('Harvest revenue', _money(harvest.totalPriceRupees)),
      ],
    ];
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AquaColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${DateFormat('d MMM yyyy').format(harvest.date)}  ·  DOC ${doc ?? '—'}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AquaColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (harvest.source != 'DEAL_FINALIZATION' &&
                  harvest.id != null &&
                  harvest.revision != null &&
                  (onEdit != null || onDelete != null))
                PopupMenuButton<String>(
                  key: ValueKey('harvest-options-${harvest.id}'),
                  tooltip: 'Harvest options',
                  enabled: actionsEnabled,
                  icon: const Icon(
                    Icons.more_vert,
                    size: 20,
                    color: AquaColors.muted,
                  ),
                  onSelected: (action) async {
                    if (action == 'edit') {
                      onEdit?.call(harvest);
                    } else {
                      await onDelete?.call(harvest);
                    }
                  },
                  itemBuilder: (_) => [
                    if (onEdit != null)
                      const PopupMenuItem(value: 'edit', child: Text('Edit')),
                    if (onDelete != null)
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          'Delete',
                          style: TextStyle(color: AquaColors.danger),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          const Divider(height: 22),
          LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
              final columns = constraints.maxWidth >= 260 && scale <= 1.3
                  ? 2
                  : 1;
              final width =
                  (constraints.maxWidth - (columns - 1) * 12) / columns;
              return Wrap(
                spacing: 12,
                runSpacing: 13,
                children: [
                  for (final (title, value) in metrics)
                    SizedBox(
                      width: width,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AquaColors.muted,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            value,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
          if (!harvest.isPartial ||
              harvest.buyerName?.trim().isNotEmpty == true) ...[
            const Divider(height: 22),
            Text.rich(
              TextSpan(
                style: const TextStyle(fontSize: 12, color: AquaColors.ink),
                children: [
                  const TextSpan(
                    text: 'Buyer  ',
                    style: TextStyle(color: AquaColors.muted),
                  ),
                  TextSpan(
                    text: harvest.buyerName?.trim().isNotEmpty == true
                        ? harvest.buyerName!.trim()
                        : '—',
                  ),
                ],
              ),
            ),
          ],
          if (harvest.revenueExcludedFromEstimate && canSeeMoney)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text(
                'Revenue is already included in another harvest record and is counted once in the total.',
                style: TextStyle(fontSize: 11, color: AquaColors.muted),
              ),
            ),
          if (harvest.notes.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                harvest.notes.trim(),
                style: const TextStyle(fontSize: 12, color: AquaColors.muted),
              ),
            ),
        ],
      ),
    );
  }
}

int? pondHarvestDoc(PondHistory history, DateTime date) =>
    pondHistoryCultureDay(history, date);

String _number(double value) =>
    value.isFinite ? NumberFormat('#,##0.##', 'en_IN').format(value) : '—';
String _money(double? value) => value == null || !value.isFinite
    ? '—'
    : NumberFormat.currency(
        locale: 'en_IN',
        symbol: '₹',
        decimalDigits: 2,
      ).format(value);
