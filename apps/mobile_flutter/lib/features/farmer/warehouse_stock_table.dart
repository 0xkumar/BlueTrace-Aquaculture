import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/widgets/grouped_records_style.dart';
import 'inventory_design.dart';
import 'store_typography.dart';

class WarehouseStockGroup extends StatelessWidget {
  const WarehouseStockGroup({
    super.key,
    required this.category,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.child,
  });

  final String category, title, subtitle;
  final Widget value, child;

  @override
  Widget build(BuildContext context) => Material(
    key: ValueKey('warehouse-group-$category'),
    color: GroupedRecordsStyle.surface,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(GroupedRecordsStyle.radius),
      side: const BorderSide(color: GroupedRecordsStyle.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: ValueKey('warehouse-table-header-$category'),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: const BoxDecoration(
            color: GroupedRecordsStyle.header,
            border: Border(bottom: BorderSide(color: GroupedRecordsStyle.line)),
          ),
          child: Semantics(
            header: true,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 8,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: StoreTypography.groupTitle),
                    const SizedBox(height: 3),
                    Text(subtitle, style: WarehouseStockTable.detailStyle),
                  ],
                ),
                DefaultTextStyle.merge(
                  style: StoreTypography.total,
                  child: value,
                ),
              ],
            ),
          ),
        ),
        child,
      ],
    ),
  );
}

class WarehouseStockRow {
  const WarehouseStockRow({
    required this.key,
    required this.product,
    required this.available,
    this.description,
    this.availableNote,
    this.depleted = false,
    this.onTap,
  });

  final Key key;
  final Widget product;
  final String available;
  final String? description, availableNote;
  final bool depleted;
  final VoidCallback? onTap;
}

/// Shared warehouse columns, sizing and interaction for every stock category.
class WarehouseStockTable extends StatelessWidget {
  const WarehouseStockTable({
    super.key,
    required this.category,
    required this.rows,
  });

  final String category;
  final List<WarehouseStockRow> rows;

  static const quantityStyle = TextStyle(
    fontSize: 14,
    height: 1.3,
    fontWeight: FontWeight.w700,
    color: InventoryPalette.ink,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const detailStyle = StoreTypography.detail;
  static const headingStyle = StoreTypography.columnLabel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context);
      double measure(String text, TextStyle style) {
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: DefaultTextStyle.of(context).style
                .merge(style)
                .copyWith(
                  fontWeight: MediaQuery.boldTextOf(context)
                      ? FontWeight.w700
                      : style.fontWeight,
                ),
          ),
          textDirection: Directionality.of(context),
          textScaler: scale,
        )..layout();
        return painter.width.ceilToDouble();
      }

      var amountWidth = 0.0;
      for (final row in rows) {
        amountWidth = math.max(
          amountWidth,
          measure(row.available, quantityStyle),
        );
        amountWidth = math.max(
          amountWidth,
          measure(row.availableNote ?? '', detailStyle),
        );
      }
      final availableWidth = amountWidth + 28;
      final width = math.max(
        constraints.maxWidth,
        scale.scale(110) + 28 + availableWidth,
      );
      final productWidth = width - availableWidth;
      Widget columns(Widget product, Widget available) => Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: productWidth,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
              child: product,
            ),
          ),
          SizedBox(
            width: availableWidth,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 14, 8),
              child: available,
            ),
          ),
        ],
      );
      return Column(
        key: ValueKey('warehouse-table-$category'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: Colors.white,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                child: Column(
                  children: [
                    for (final (index, row) in rows.indexed) ...[
                      if (index > 0)
                        const Divider(
                          height: 1,
                          thickness: 1,
                          color: GroupedRecordsStyle.rowLine,
                        ),
                      InkWell(
                        key: row.key,
                        onTap: row.onTap,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: columns(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                row.product,
                                if (row.description
                                    case final description?) ...[
                                  const SizedBox(height: 3),
                                  Text(description, style: detailStyle),
                                ],
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  row.available,
                                  textAlign: TextAlign.right,
                                  style: quantityStyle,
                                ),
                                if (row.availableNote case final note?) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    note,
                                    textAlign: TextAlign.right,
                                    style: detailStyle,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (width > constraints.maxWidth + 1)
            const Padding(
              padding: EdgeInsets.only(top: 5),
              child: Text(
                'Swipe across to see quantities',
                style: TextStyle(fontSize: 12, color: InventoryPalette.muted),
              ),
            ),
        ],
      );
    },
  );
}
