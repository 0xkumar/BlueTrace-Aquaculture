import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/domain/store_usage.dart';
import 'inventory_design.dart';

String storeBatchName(StoreUsageBatch batch) => batch.month == null
    ? 'Batch not set'
    : DateFormat('MMMM yyyy').format(batch.month!);
String _money(num value) => NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 2,
).format(value);
String _date(String value) =>
    DateFormat('d MMM yyyy').format(DateTime.parse(value));
String _result(num value) => value == 0
    ? '₹0.00'
    : '${value < 0 ? 'Loss' : 'Profit'} ${_money(value.abs())}';

class StoreBatchListView extends StatelessWidget {
  const StoreBatchListView({
    super.key,
    required this.batches,
    required this.onSelected,
    required this.onRefresh,
  });
  final List<StoreUsageBatch> batches;
  final ValueChanged<StoreUsageBatch> onSelected;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: onRefresh,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Usage and economics grouped by the selected batch month. Shows cycles you have permission to view.',
          style: TextStyle(fontSize: 13, color: InventoryPalette.muted),
        ),
        const SizedBox(height: 14),
        if (batches.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Start a pond cycle and select its batch month to see usage.',
            ),
          ),
        for (final batch in batches)
          Card(
            child: ListTile(
              key: ValueKey('store-batch-${batch.key}'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              title: Text(
                storeBatchName(batch),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${batch.cycles.length} ${batch.cycles.length == 1 ? 'cycle' : 'cycles'} · ${batch.running} running · ${batch.closed} closed',
                style: const TextStyle(height: 1.6),
              ),
              trailing: const Icon(
                Icons.chevron_right,
                color: InventoryPalette.deepBlue,
              ),
              onTap: () => onSelected(batch),
            ),
          ),
      ],
    ),
  );
}

class StoreBatchUsageView extends StatelessWidget {
  const StoreBatchUsageView({
    super.key,
    required this.batch,
    required this.onCycleSelected,
    required this.onRefresh,
  });
  final StoreUsageBatch batch;
  final ValueChanged<Map<String, dynamic>> onCycleSelected;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) => InventoryPage(
    title: storeBatchName(batch),
    subtitle:
        '${batch.cycles.length} cycles · ${batch.running} running · ${batch.closed} closed',
    child: RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [_cycles(), const SizedBox(height: 20), _economics()],
      ),
    ),
  );

  Widget _economics() => ListView(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    padding: EdgeInsets.zero,
    children: [
      _panel([
        const Text(
          'Total Batch Economics',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        _summary('Total expenses', _money(batch.expenses)),
        _summary('Harvest revenue', _money(batch.revenue)),
        const Divider(color: InventoryPalette.line),
        _summary('Recorded profit / loss', _result(batch.profit)),
      ]),
      const SizedBox(height: 12),
      const Text(
        'Recorded revenue minus recorded expenses for the full life of each cycle. Running cycles exclude the estimated value of shrimp still in the pond.',
        style: TextStyle(
          fontSize: 12,
          height: 1.5,
          color: InventoryPalette.muted,
        ),
      ),
      if (batch.hasUnpriced || batch.hasUnpricedHarvest) ...[
        const SizedBox(height: 10),
        const Text(
          'Some activities or harvests have no recorded price. Totals include only known amounts.',
          style: TextStyle(fontSize: 12, color: InventoryPalette.muted),
        ),
      ],
      if (batch.hasOverlappingHarvests) ...[
        const SizedBox(height: 10),
        const Text(
          'Quick Input and buyer harvests overlap on the same date. Totals use Quick Input revenue for those dates; review the harvest records.',
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            color: InventoryPalette.muted,
          ),
        ),
      ],
    ],
  );

  Widget _cycles() => ListView(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    padding: EdgeInsets.zero,
    children: [
      const Text(
        'Select a cycle to view its product usage and weekly details.',
        style: TextStyle(fontSize: 13, color: InventoryPalette.muted),
      ),
      const SizedBox(height: 12),
      for (final cycle in batch.cycles)
        Card(
          child: InkWell(
            key: ValueKey('store-batch-cycle-${cycle['id']}'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => onCycleSelected(cycle),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          cycle['pond_name'],
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: InventoryPalette.deepBlue,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Culture period: ${_date(cycle['stocking_date'])} – ${cycle['closed_at'] == null
                        ? 'Current'
                        : cycle['final_harvest_date'] == null
                        ? 'Harvest date not recorded'
                        : _date(cycle['final_harvest_date'])}',
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: InventoryPalette.muted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      _cycleAmount('Revenue', cycle['revenue']),
                      _cycleAmount('Expenses', cycle['total_cost']),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );

  Widget _panel(List<Widget> children) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      border: Border.all(color: InventoryPalette.line),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
  Widget _summary(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
  Widget _cycleAmount(String label, num value) => Text.rich(
    TextSpan(
      style: const TextStyle(
        fontSize: 13,
        height: 1.5,
        color: InventoryPalette.muted,
      ),
      children: [
        TextSpan(text: '$label: '),
        TextSpan(
          text: _money(value),
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: InventoryPalette.ink,
          ),
        ),
      ],
    ),
  );
}
