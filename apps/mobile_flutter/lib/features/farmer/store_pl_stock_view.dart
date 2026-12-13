import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/domain/store_pl_purchase.dart';
import 'inventory_design.dart';
import 'store_typography.dart';
import 'warehouse_stock_table.dart';

class StorePlStockView extends StatelessWidget {
  const StorePlStockView({
    super.key,
    required this.balance,
    required this.canViewValues,
    this.showOutOfStock = true,
    this.onRetry,
    this.onTap,
  });

  final AsyncValue<StorePlBalance> balance;
  final bool canViewValues;
  final bool showOutOfStock;
  final VoidCallback? onRetry, onTap;

  @override
  Widget build(BuildContext context) {
    final stock = balance.value;
    final value =
        stock == null || (!stock.hasRemainingCost && stock.totalPl > 0)
        ? null
        : double.tryParse(stock.totalPl == 0 ? '0' : stock.remainingCost);
    return WarehouseStockGroup(
      key: const ValueKey('warehouse-pl-stock'),
      category: 'PL',
      title: 'PL',
      subtitle: 'Purchased and bonus PL',
      value: Text(
        canViewValues && value != null
            ? NumberFormat.currency(
                locale: 'en_IN',
                symbol: '₹',
                decimalDigits: 0,
              ).format(value)
            : '—',
        key: const ValueKey('warehouse-category-total-PL'),
      ),
      child: balance.when(
        loading: () => const Padding(
          padding: EdgeInsets.all(20),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (_, _) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              const Text('PL stock could not be loaded.'),
              TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
        ),
        data: (stock) => stock.totalPl == 0 && !showOutOfStock
            ? const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'No PL in stock.',
                  style: TextStyle(fontSize: 13, color: InventoryPalette.muted),
                ),
              )
            : WarehouseStockTable(
                category: 'PL',
                rows: [
                  WarehouseStockRow(
                    key: const ValueKey('warehouse-pl-purchases-open'),
                    onTap: onTap,
                    product: const Text(
                      'Vannamei Pl',
                      key: ValueKey('warehouse-product-name-PL'),
                      style: StoreTypography.productName,
                    ),
                    available: NumberFormat.decimalPattern(
                      'en_IN',
                    ).format(stock.totalPl),
                    depleted: stock.totalPl == 0,
                  ),
                ],
              ),
      ),
    );
  }
}
