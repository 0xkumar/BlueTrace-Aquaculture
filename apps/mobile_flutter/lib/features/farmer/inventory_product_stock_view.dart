import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/domain/store_feed_catalog.dart';
import '../../core/domain/store_product_name.dart';
import 'inventory_design.dart';

String stockDisplayNumber(num value) => (NumberFormat.decimalPattern(
  'en_IN',
)..maximumFractionDigits = 3).format(value);

String stockProductName(InventoryItem item) {
  final brand = (item.data['brand'] as String? ?? '').trim();
  return item.category == 'Feed' && brand.isNotEmpty && item.feedCode != null
      ? '${formatStoreProductName(storeBrandLabel(canonicalStoreBrand(brand)))} · No. ${item.feedCode}'
      : item.name;
}

String? stockPackageCount(InventoryItem item, num quantity) {
  final weight = item.packageWeight;
  if (!['kg', 'L'].contains(item.unit) ||
      !quantity.isFinite ||
      weight == null ||
      !weight.isFinite ||
      weight <= 0) {
    return null;
  }
  final count = (NumberFormat.decimalPattern(
    'en_IN',
  )..maximumFractionDigits = 1).format(quantity / weight);
  final label = item.packageUnit;
  return '$count ${label.isEmpty ? 'Units' : label[0].toUpperCase() + label.substring(1)}';
}

String stockPackageDescription(InventoryItem item) {
  if (stockPackageCount(item, item.remaining) == null) return item.category;
  final singular = switch (item.packageUnit) {
    'bags' => 'bag',
    'packets' => 'packet',
    'bottles' => 'bottle',
    'boxes' => 'box',
    'units' => 'unit',
    _ => item.packageUnit.replaceFirst(RegExp(r's$'), ''),
  };
  return '${stockDisplayNumber(item.packageWeight!)} ${item.unit} per $singular';
}

class InventoryStockProductRow extends StatelessWidget {
  const InventoryStockProductRow({
    super.key,
    required this.item,
    required this.onTap,
  });
  final InventoryItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final quantity = '${stockDisplayNumber(item.available)} ${item.unit}';
    final packages = stockPackageCount(item, item.remaining);
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          stockProductName(item),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          stockPackageDescription(item),
          style: const TextStyle(
            fontSize: 11,
            height: 1.5,
            color: InventoryPalette.muted,
          ),
        ),
      ],
    );
    final badge = Container(
      width: 32,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AquaColors.surfaceLow,
        border: Border.all(color: InventoryPalette.line),
        borderRadius: BorderRadius.circular(7),
      ),
      child: item.category == 'Feed' && item.feedCode != null
          ? Text(
              '${item.feedCode}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: InventoryPalette.deepBlue,
              ),
            )
          : const Icon(
              Icons.inventory_2_outlined,
              size: 17,
              color: InventoryPalette.deepBlue,
            ),
    );
    const arrow = Icon(
      Icons.chevron_right,
      size: 16,
      color: InventoryPalette.muted,
    );
    final amount = Text(
      quantity,
      style: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: InventoryPalette.deepBlue,
      ),
    );
    final packageText = packages == null
        ? null
        : Text(
            packages,
            style: const TextStyle(
              fontSize: 11,
              height: 1.5,
              color: InventoryPalette.muted,
            ),
          );
    return Semantics(
      button: true,
      label: 'View ${stockProductName(item)} stock details',
      child: InkWell(
        key: ValueKey('warehouse-product-${item.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stacked =
                  constraints.maxWidth < 280 ||
                  quantity.length > 15 ||
                  (packages != null && packages.length > 24) ||
                  (MediaQuery.textScalerOf(context).scale(14) > 18 &&
                      constraints.maxWidth < 360);
              if (stacked) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        badge,
                        const SizedBox(width: 10),
                        Expanded(child: name),
                        const SizedBox(width: 6),
                        arrow,
                      ],
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.only(left: 42),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [amount, ?packageText],
                      ),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  badge,
                  const SizedBox(width: 10),
                  Expanded(child: name),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      amount,
                      if (packageText != null) ...[
                        const SizedBox(height: 4),
                        packageText,
                      ],
                    ],
                  ),
                  const SizedBox(width: 6),
                  arrow,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class InventoryStockProductDetails extends StatelessWidget {
  const InventoryStockProductDetails({
    super.key,
    required this.item,
    required this.breakdown,
    this.productAction,
  });
  final InventoryItem item;
  final Widget breakdown;
  final Widget? productAction;

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: .72,
    minChildSize: .4,
    maxChildSize: .95,
    builder: (context, controller) => ListView(
      controller: controller,
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                stockProductName(item),
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('warehouse-product-details-close'),
              tooltip: 'Close',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close, size: 21),
            ),
          ],
        ),
        Text(
          stockPackageCount(item, item.remaining) == null
              ? item.category
              : '${item.category} · ${stockPackageDescription(item)}',
          style: const TextStyle(fontSize: 12, color: InventoryPalette.muted),
        ),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AquaColors.surfaceLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Available stock',
                style: TextStyle(fontSize: 12, color: InventoryPalette.muted),
              ),
              const SizedBox(height: 8),
              Text(
                '${stockDisplayNumber(item.available)} ${item.unit}',
                style: const TextStyle(
                  fontSize: 27,
                  fontWeight: FontWeight.w700,
                  color: InventoryPalette.deepBlue,
                ),
              ),
              if (item.blocked > 0) ...[
                const SizedBox(height: 6),
                Text(
                  '${stockDisplayNumber(item.remaining)} ${item.unit} physical stock · ${stockDisplayNumber(item.blocked)} ${item.unit} blocked',
                ),
              ],
              if (item.isArchived || item.remaining == 0) ...[
                const SizedBox(height: 6),
                Text(
                  item.isArchived ? 'Archived' : 'Out of stock',
                  style: const TextStyle(
                    fontSize: 12,
                    color: InventoryPalette.muted,
                  ),
                ),
              ] else if (stockPackageCount(item, item.remaining) != null) ...[
                const SizedBox(height: 4),
                Text(
                  stockPackageCount(item, item.remaining)!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: InventoryPalette.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final stacked =
                MediaQuery.textScalerOf(context).scale(13) > 17 &&
                constraints.maxWidth < 360;
            final width = stacked
                ? constraints.maxWidth
                : (constraints.maxWidth - 16) / 2;
            return Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                SizedBox(
                  width: width,
                  child: _metric('Purchased total', item.purchasedTotal),
                ),
                SizedBox(
                  width: width,
                  child: _metric('Last restock balance', item.total),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        if (productAction != null) ...[
          productAction!,
          const Padding(
            padding: EdgeInsets.only(top: 8, bottom: 12),
            child: Text(
              'Purchase and pond usage history is kept.',
              style: TextStyle(fontSize: 11, color: InventoryPalette.muted),
            ),
          ),
        ],
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text(
            'Full stock breakdown',
            style: TextStyle(fontSize: 14),
          ),
          children: [breakdown],
        ),
      ],
    ),
  );

  Widget _metric(String label, num value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 12, color: InventoryPalette.muted),
      ),
      const SizedBox(height: 6),
      Text(
        '${stockDisplayNumber(value)} ${item.unit}',
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      if (stockPackageCount(item, value) != null) ...[
        const SizedBox(height: 4),
        Text(
          stockPackageCount(item, value)!,
          style: const TextStyle(fontSize: 11, color: InventoryPalette.muted),
        ),
      ],
    ],
  );
}
