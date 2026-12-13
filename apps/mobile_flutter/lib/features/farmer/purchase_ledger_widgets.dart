import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/data/seed_repository.dart';
import '../../core/widgets/grouped_records_style.dart';
import '../../core/domain/purchase_history_period.dart';
import '../../core/domain/store_stock_history.dart';
import 'purchase_journal_detail.dart';
import 'purchase_journal_format.dart';
import 'store_typography.dart';

String _date(DateTime date) => DateFormat('d MMM yyyy').format(date);

class _PurchaseValue {
  _PurchaseValue(List<StoreStockAddition> rows) {
    count = rows.length;
    for (final row in rows) {
      final amount = row.totalPrice;
      if (amount != null && amount.isFinite) {
        known++;
        cents += (amount * 100).round();
      }
    }
  }

  late final int count;
  int known = 0;
  int cents = 0;
  bool get partial => known > 0 && known < count;
  bool get unavailable => count > 0 && known == 0;
  String get amount => purchaseJournalMoney(unavailable ? null : cents / 100);
  String get dayAmount => partial ? 'Known $amount' : amount;
}

class PurchaseLedgerFilters extends StatelessWidget {
  const PurchaseLedgerFilters({
    super.key,
    required this.date,
    required this.period,
    required this.category,
    required this.onPeriodChanged,
    required this.onCategoryChanged,
    required this.onClearDate,
  });

  final DateTime? date;
  final PurchaseHistoryPeriod period;
  final String category;
  final VoidCallback onClearDate;
  final ValueChanged<PurchaseHistoryPeriod> onPeriodChanged;
  final ValueChanged<String> onCategoryChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SizedBox(
      width: constraints.maxWidth,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth),
            child: PopupMenuButton<PurchaseHistoryPeriod>(
              key: const ValueKey('purchase-date-picker'),
              tooltip: 'Choose purchase period',
              initialValue: period,
              position: PopupMenuPosition.under,
              color: Colors.white,
              surfaceTintColor: Colors.transparent,
              elevation: 3,
              shadowColor: const Color(0x1A102427),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: AquaColors.line),
              ),
              onSelected: onPeriodChanged,
              itemBuilder: (context) => [
                for (final value in PurchaseHistoryPeriod.values)
                  PopupMenuItem<PurchaseHistoryPeriod>(
                    key: ValueKey('purchase-period-${value.name}'),
                    value: value,
                    child: Row(
                      children: [
                        Expanded(child: Text(value.label)),
                        if (value == period)
                          const Icon(
                            Icons.check,
                            size: 18,
                            color: AquaColors.brand,
                          ),
                      ],
                    ),
                  ),
              ],
              child: _FilterButton(
                tooltip: 'Choose purchase period',
                icon: Icons.calendar_month_outlined,
                selected: period != PurchaseHistoryPeriod.all,
                label: Text(
                  period == PurchaseHistoryPeriod.customDate && date != null
                      ? 'From ${_date(date!)}'
                      : period == PurchaseHistoryPeriod.all
                      ? 'All dates'
                      : period.label,
                  key: const ValueKey('purchase-selected-date'),
                ),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth),
            child: PopupMenuButton<String>(
              key: const ValueKey('purchase-category-picker'),
              tooltip: 'Choose product category',
              initialValue: category,
              position: PopupMenuPosition.under,
              color: Colors.white,
              surfaceTintColor: Colors.transparent,
              elevation: 3,
              shadowColor: const Color(0x1A102427),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: AquaColors.line),
              ),
              onSelected: onCategoryChanged,
              itemBuilder: (context) => [
                for (final value in const [
                  'All',
                  'Feed',
                  'Probiotics',
                  'Minerals',
                  'Chemicals',
                  'Supplements',
                  'Other',
                  'PL Purchase',
                ])
                  PopupMenuItem<String>(
                    key: ValueKey('purchase-category-$value'),
                    value: value,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(value == 'All' ? 'All products' : value),
                        ),
                        if (value == category)
                          const Icon(
                            Icons.check,
                            size: 18,
                            color: AquaColors.brand,
                          ),
                      ],
                    ),
                  ),
              ],
              child: _FilterButton(
                tooltip: 'Choose product category',
                icon: Icons.filter_list,
                selected: category != 'All',
                label: Text(category == 'All' ? 'All products' : category),
              ),
            ),
          ),
          if (period != PurchaseHistoryPeriod.all)
            IconButton(
              tooltip: 'Clear date filter',
              onPressed: onClearDate,
              icon: const Icon(Icons.filter_alt_off_outlined, size: 20),
              color: AquaColors.muted,
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    ),
  );
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({
    required this.tooltip,
    required this.icon,
    required this.selected,
    required this.label,
  });

  final String tooltip;
  final IconData icon;
  final bool selected;
  final Widget label;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: selected ? AquaColors.brandSoft : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AquaColors.inputLine),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            child: DefaultTextStyle(
              style: StoreTypography.filterLabel.copyWith(
                color: selected ? AquaColors.brand : AquaColors.ink,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: AquaColors.brand),
                  const SizedBox(width: 7),
                  Flexible(child: label),
                  const SizedBox(width: 7),
                  const Icon(
                    Icons.keyboard_arrow_down,
                    size: 16,
                    color: AquaColors.brand,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class PurchaseLedgerDayGroup extends StatelessWidget {
  const PurchaseLedgerDayGroup({
    super.key,
    required this.farm,
    required this.date,
    required this.rows,
  });

  final FarmChoice farm;
  final DateTime? date;
  final List<StoreStockAddition> rows;

  String get _dateKey =>
      date == null ? 'unknown' : DateFormat('yyyy-MM-dd').format(date!);

  static const _headerStyle = StoreTypography.columnLabel;
  static const _quantityStyle = StoreTypography.quantity;
  static const _amountStyle = StoreTypography.amount;

  double _textWidth(BuildContext context, String text, TextStyle style) {
    var measuredStyle =
        (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).merge(
          style,
        );
    if (MediaQuery.boldTextOf(context)) {
      measuredStyle = measuredStyle.copyWith(fontWeight: FontWeight.bold);
    }
    final painter = TextPainter(
      text: TextSpan(text: text, style: measuredStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  Widget _cell(
    double width,
    Widget child, {
    bool right = false,
    double vertical = 8,
  }) => SizedBox(
    width: width,
    child: Padding(
      padding: EdgeInsets.fromLTRB(right ? 8 : 12, vertical, 12, vertical),
      child: Align(
        alignment: right ? Alignment.centerRight : Alignment.centerLeft,
        child: child,
      ),
    ),
  );

  Widget _product(StoreStockAddition row) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(purchaseJournalName(row), style: StoreTypography.productName),
      const SizedBox(height: 2),
      Text(row.category, style: StoreTypography.detail),
    ],
  );

  Widget _stackedValue(
    String label,
    String value,
    TextStyle style,
    double width,
  ) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: width),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _headerStyle),
        const SizedBox(height: 3),
        Text(value, style: style),
      ],
    ),
  );

  Widget _receipt(
    BuildContext context,
    StoreStockAddition row, {
    required bool columns,
    required double productWidth,
    required double quantityWidth,
    required double amountWidth,
  }) {
    final quantity = '${purchaseJournalQuantity(row.quantity)} ${row.unit}';
    final amount = purchaseJournalMoney(row.totalPrice);
    return InkWell(
      key: ValueKey('purchase-row-${row.id}'),
      onTap: () => showPurchaseJournalDetail(context, row, farm: farm),
      child: columns
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Row(
                children: [
                  _cell(productWidth, _product(row)),
                  _cell(
                    quantityWidth,
                    Text(
                      quantity,
                      textAlign: TextAlign.right,
                      style: _quantityStyle,
                    ),
                    right: true,
                  ),
                  _cell(
                    amountWidth,
                    Text(
                      amount,
                      textAlign: TextAlign.right,
                      style: _amountStyle,
                    ),
                    right: true,
                  ),
                ],
              ),
            )
          : Padding(
              padding: const EdgeInsets.all(12),
              child: LayoutBuilder(
                builder: (context, constraints) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _product(row),
                    const SizedBox(height: 10),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.start,
                      spacing: 24,
                      runSpacing: 12,
                      children: [
                        _stackedValue(
                          'Quantity',
                          quantity,
                          _quantityStyle,
                          constraints.maxWidth,
                        ),
                        _stackedValue(
                          'Amount',
                          amount,
                          _amountStyle,
                          constraints.maxWidth,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final value = _PurchaseValue(rows);
    return Container(
      key: ValueKey('purchase-ledger-table-$_dateKey'),
      decoration: BoxDecoration(
        color: GroupedRecordsStyle.surface,
        border: Border.all(color: GroupedRecordsStyle.line),
        borderRadius: BorderRadius.circular(GroupedRecordsStyle.radius),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: GroupedRecordsStyle.surface,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: const BoxDecoration(
                color: GroupedRecordsStyle.header,
                border: Border(
                  bottom: BorderSide(color: GroupedRecordsStyle.line),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    date == null ? 'Date not recorded' : _date(date!),
                    key: ValueKey('purchase-heading-$_dateKey'),
                    style: StoreTypography.groupTitle,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${rows.length} ${rows.length == 1 ? 'purchase' : 'purchases'}',
                    style: StoreTypography.detail,
                  ),
                ],
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                var quantityWidth = _textWidth(
                  context,
                  'Quantity',
                  _headerStyle,
                );
                var amountWidth = _textWidth(context, 'Amount', _headerStyle);
                for (final row in rows) {
                  quantityWidth = math.max(
                    quantityWidth,
                    _textWidth(
                      context,
                      '${purchaseJournalQuantity(row.quantity)} ${row.unit}',
                      _quantityStyle,
                    ),
                  );
                  amountWidth = math.max(
                    amountWidth,
                    _textWidth(
                      context,
                      purchaseJournalMoney(row.totalPrice),
                      _amountStyle,
                    ),
                  );
                }
                quantityWidth = quantityWidth.ceilToDouble() + 24;
                amountWidth = amountWidth.ceilToDouble() + 24;
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                final productWidth =
                    constraints.maxWidth - quantityWidth - amountWidth;
                final columns = productWidth >= 104 * scale;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (columns)
                      Container(
                        key: ValueKey('purchase-ledger-header-$_dateKey'),
                        decoration: const BoxDecoration(
                          color: GroupedRecordsStyle.surface,
                          border: Border(
                            bottom: BorderSide(
                              color: GroupedRecordsStyle.rowLine,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            for (final cell in [
                              (productWidth, 'Product', false),
                              (quantityWidth, 'Quantity', true),
                              (amountWidth, 'Amount', true),
                            ])
                              _cell(
                                cell.$1,
                                Semantics(
                                  header: true,
                                  child: Text(cell.$2, style: _headerStyle),
                                ),
                                right: cell.$3,
                                vertical: 5,
                              ),
                          ],
                        ),
                      ),
                    for (var i = 0; i < rows.length; i++) ...[
                      if (i > 0)
                        const Divider(
                          height: 1,
                          color: GroupedRecordsStyle.rowLine,
                        ),
                      _receipt(
                        context,
                        rows[i],
                        columns: columns,
                        productWidth: productWidth,
                        quantityWidth: quantityWidth,
                        amountWidth: amountWidth,
                      ),
                    ],
                  ],
                );
              },
            ),
            Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: const BoxDecoration(
                color: GroupedRecordsStyle.total,
                border: Border(
                  top: BorderSide(color: GroupedRecordsStyle.line),
                ),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 4,
                children: [
                  const Text(
                    'Day total',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.5,
                      color: AquaColors.muted,
                    ),
                  ),
                  Text(
                    value.dayAmount,
                    key: ValueKey('purchase-day-total-$_dateKey'),
                    style: StoreTypography.total,
                  ),
                ],
              ),
            ),
            if (value.partial || value.unavailable)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 11),
                child: Text(
                  value.unavailable
                      ? 'Prices unavailable in this view.'
                      : 'Some prices are unavailable; excluded from the day total.',
                  style: const TextStyle(
                    fontSize: 10.5,
                    height: 1.5,
                    color: AquaColors.muted,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class PurchaseLedgerEmpty extends StatelessWidget {
  const PurchaseLedgerEmpty({
    super.key,
    required this.message,
    required this.canClearFilters,
    required this.onClearFilters,
  });

  final String message;
  final bool canClearFilters;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AquaColors.line),
    ),
    child: Column(
      children: [
        const Icon(
          Icons.receipt_long_outlined,
          color: AquaColors.brand,
          size: 30,
        ),
        const SizedBox(height: 12),
        Text(
          message,
          key: const ValueKey('purchase-history-empty'),
          textAlign: TextAlign.center,
          style: const TextStyle(color: AquaColors.muted, height: 1.5),
        ),
        if (canClearFilters) ...[
          const SizedBox(height: 9),
          TextButton(
            onPressed: onClearFilters,
            child: const Text('Clear filters'),
          ),
        ],
      ],
    ),
  );
}
