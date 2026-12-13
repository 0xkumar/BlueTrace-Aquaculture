import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/domain/store_usage.dart';
import 'inventory_design.dart';

String _money(num value) => NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 2,
).format(value);
String _date(DateTime value) => DateFormat('d MMM yyyy').format(value);

class StorePondUsageView extends StatefulWidget {
  const StorePondUsageView({
    super.key,
    required this.crop,
    required this.report,
    required this.onRetry,
    required this.onRefresh,
    this.errorMessage,
  });
  final Map<String, dynamic> crop;
  final AsyncValue<StoreCropReport> report;
  final VoidCallback onRetry;
  final Future<void> Function() onRefresh;
  final String? errorMessage;
  @override
  State<StorePondUsageView> createState() => _StorePondUsageViewState();
}

class _StorePondUsageViewState extends State<StorePondUsageView> {
  @override
  Widget build(BuildContext context) {
    final report = widget.report.asData?.value;
    return InventoryPage(
      title: report?.pondName ?? widget.crop['pond_name'],
      subtitle:
          'Culture Start Date: ${_date(report?.startDate ?? DateTime.parse(widget.crop['stocking_date']))}',
      child: DefaultTabController(
        length: storeUsageCategories.length,
        child: Column(
          children: [
            TabBar(
              key: const ValueKey('store-pond-usage-tabs'),
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: InventoryPalette.blue,
              unselectedLabelColor: InventoryPalette.muted,
              indicatorColor: InventoryPalette.blue,
              dividerColor: InventoryPalette.line,
              labelStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
              unselectedLabelStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
              tabs: [
                for (final category in storeUsageCategories)
                  Tab(text: category),
              ],
            ),
            Expanded(
              child: widget.report.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.errorMessage ??
                              'Pond Usage could not be loaded. Please try again.',
                        ),
                        TextButton(
                          onPressed: widget.onRetry,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ),
                data: (r) => TabBarView(
                  key: const ValueKey('store-pond-usage-pages'),
                  children: [
                    for (final category in storeUsageCategories)
                      RefreshIndicator(
                        onRefresh: widget.onRefresh,
                        child: ListView(
                          key: PageStorageKey('store-usage-$category'),
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                          children: category == 'All'
                              ? _all(r)
                              : _weekly(r, category),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _all(StoreCropReport report) => [
    _panel([
      const Text(
        'Total Pond Expense',
        style: TextStyle(fontSize: 13, color: InventoryPalette.muted),
      ),
      const SizedBox(height: 8),
      Text(
        _money(report.total),
        key: const ValueKey('store-pond-total'),
        style: const TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w600,
          color: InventoryPalette.deepBlue,
        ),
      ),
      const SizedBox(height: 6),
      const Text(
        'Recorded costs for this culture',
        style: TextStyle(fontSize: 12, color: InventoryPalette.muted),
      ),
    ], color: InventoryPalette.softBlue),
    const SizedBox(height: 16),
    _panel([
      const Text(
        'Pond Economics',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
      ),
      const SizedBox(height: 10),
      for (final e in report.costs.entries) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  _costLabel(e.key),
                  style: const TextStyle(fontSize: 13, height: 1.5),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                _money(e.value),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: InventoryPalette.line),
      ],
      if (report.hasTransfers) ...[
        const SizedBox(height: 10),
        const Text(
          'Economics includes nursery costs carried into or transferred out of this culture. Product tables show the actual usage recorded here.',
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            color: InventoryPalette.muted,
          ),
        ),
      ],
    ]),
    const SizedBox(height: 20),
    for (final c in storeUsageCategories.skip(1))
      if (report.products(c).isNotEmpty) ...[
        Text(
          '$c Usage',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 10),
        _productTable(c, report.products(c)),
        const SizedBox(height: 40),
      ],
    if (report.rows.isEmpty)
      const Text(
        'No product usage recorded in this culture.',
        style: TextStyle(fontSize: 13, color: InventoryPalette.muted),
      ),
    if (report.inCategory('Other').isNotEmpty)
      const Text(
        'Treatments without a recorded product category appear under Other.',
        style: TextStyle(
          fontSize: 12,
          height: 1.5,
          color: InventoryPalette.muted,
        ),
      ),
  ];

  String _costLabel(String value) => switch (value) {
    'Other' => 'Total Other Products Cost:',
    'Other expenses' => 'Total Other Expenses:',
    'Nursery treatment adjustment' => 'Nursery Treatment Adjustment:',
    _ => 'Total $value Cost:',
  };
  Widget _panel(List<Widget> children, {Color color = Colors.white}) =>
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: InventoryPalette.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
  Widget _cell(String text, {bool header = false, bool right = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Text(
          text,
          textAlign: right ? TextAlign.right : TextAlign.left,
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            fontWeight: header ? FontWeight.w500 : FontWeight.w400,
            color: header ? InventoryPalette.deepBlue : InventoryPalette.ink,
          ),
        ),
      );
  Widget _table(List<TableRow> rows, Map<int, TableColumnWidth> widths) =>
      Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: InventoryPalette.line),
        ),
        child: Table(
          columnWidths: widths,
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          border: const TableBorder(
            horizontalInside: BorderSide(
              color: InventoryPalette.line,
              width: .6,
            ),
          ),
          children: rows,
        ),
      );
  String _price(StoreProductTotal row) => row.hasUnpriced
      ? row.cost > 0
            ? '${_money(row.cost)}\n+ unpriced'
            : 'Unpriced'
      : _money(row.cost);
  Widget _productTable(String category, List<StoreProductTotal> products) =>
      _table(
        [
          TableRow(
            decoration: const BoxDecoration(color: InventoryPalette.softBlue),
            children: [
              _cell(
                category == 'Feed' ? 'Feed Name' : 'Product Name',
                header: true,
              ),
              _cell('Total Used', header: true, right: true),
              _cell('Total Cost', header: true, right: true),
            ],
          ),
          for (final p in products)
            TableRow(
              children: [
                _cell(p.name),
                _cell(p.quantity, right: true),
                _cell(_price(p), right: true),
              ],
            ),
        ],
        const {
          0: FlexColumnWidth(1.3),
          1: FlexColumnWidth(),
          2: FlexColumnWidth(1.2),
        },
      );

  List<Widget> _weekly(StoreCropReport report, String category) {
    final weeks = report.weeks(category);
    return [
      Text(
        '$category Usage',
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
      ),
      const SizedBox(height: 6),
      const Text(
        'Price is the recorded product cost for that day.',
        style: TextStyle(fontSize: 12, color: InventoryPalette.muted),
      ),
      const SizedBox(height: 18),
      if (weeks.isEmpty)
        Text(
          'No ${category.toLowerCase()} usage recorded in this culture.',
          style: const TextStyle(fontSize: 13, color: InventoryPalette.muted),
        ),
      for (final week in weeks) ...[
        Text(
          'Week ${week.number}',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 4),
        Text(
          '${_date(week.start)} – ${_date(week.end)}',
          style: const TextStyle(fontSize: 11, color: InventoryPalette.muted),
        ),
        const SizedBox(height: 10),
        _table(
          [
            TableRow(
              decoration: const BoxDecoration(color: InventoryPalette.softBlue),
              children: [
                _cell('DOC', header: true),
                _cell(
                  category == 'Feed' ? 'Feed Name' : 'Product Name',
                  header: true,
                ),
                _cell(
                  category == 'Feed' ? 'Total Weight' : 'Quantity Used',
                  header: true,
                  right: true,
                ),
                _cell('Price', header: true, right: true),
              ],
            ),
            for (final day in week.days)
              TableRow(
                children: [
                  _cell(
                    '${DateFormat('MMM d').format(day.date)}\nDOC ${day.doc}',
                  ),
                  _cell(day.productNames),
                  _cell(day.rows.isEmpty ? '—' : day.quantity, right: true),
                  _cell(day.rows.isEmpty ? '—' : _price(day), right: true),
                ],
              ),
          ],
          const {
            0: FlexColumnWidth(.85),
            1: FlexColumnWidth(1.4),
            2: FlexColumnWidth(1.05),
            3: FlexColumnWidth(1.2),
          },
        ),
        const SizedBox(height: 10),
        Text(
          'Weekly total: ${_money(week.cost)}',
          textAlign: TextAlign.right,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: InventoryPalette.deepBlue,
          ),
        ),
        if (week.hasUnpriced)
          const Text(
            'Unpriced activities are excluded from the weekly total.',
            style: TextStyle(fontSize: 12, color: InventoryPalette.muted),
          ),
        const SizedBox(height: 44),
      ],
    ];
  }
}
