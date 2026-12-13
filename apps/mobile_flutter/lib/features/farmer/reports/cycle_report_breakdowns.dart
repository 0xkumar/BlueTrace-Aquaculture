import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/domain/cycle_report.dart';
import 'report_format.dart';
import 'report_statement_widgets.dart';
import 'report_studio_style.dart';

export 'cycle_balance_sheet.dart' show ReportCyclesTab;

class ReportFeedTab extends StatefulWidget {
  const ReportFeedTab({super.key, required this.report});
  final CycleReportResult report;
  @override
  State<ReportFeedTab> createState() => _ReportFeedTabState();
}

class _ReportFeedTabState extends State<ReportFeedTab>
    with AutomaticKeepAliveClientMixin {
  final _collapsed = <String>{};
  @override
  bool get wantKeepAlive => true;
  @override
  void didUpdateWidget(covariant ReportFeedTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report.farmId != widget.report.farmId) _collapsed.clear();
    _collapsed.retainAll(widget.report.cycleIds);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final report = widget.report;
    final cycles = reportStudioCycles(report);
    final products = report.feedProducts;
    final colors = {
      for (var i = 0; i < products.length; i++)
        products[i].name: reportCostColors[i % reportCostColors.length],
    };
    return ListView.builder(
      key: const PageStorageKey('report-feed-scroll'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      itemCount: cycles.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            key: const ValueKey('report-feed-overview'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                key: const ValueKey('report-studio-feed-summary'),
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: ReportStudioStyle.soft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total feed used',
                      style: ReportStudioStyle.text(
                        12,
                        color: AquaColors.brand,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text.rich(
                      TextSpan(
                        text: reportNumber(report.feedKg),
                        children: [
                          TextSpan(
                            text: ' kg',
                            style: ReportStudioStyle.text(
                              13,
                              color: AquaColors.brand,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      style: ReportStudioStyle.text(
                        27,
                        color: AquaColors.brand,
                        weight: FontWeight.w800,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      '${products.length} feed ${products.length == 1 ? 'product' : 'products'} across ${cycles.length} included ${cycles.length == 1 ? 'cycle' : 'cycles'}',
                      style: ReportStudioStyle.text(
                        11,
                        color: const Color(0xFF3B666B),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              _FeedSurface(
                children: [
                  Container(
                    color: ReportStudioStyle.wash,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 13,
                    ),
                    child: Text(
                      'Feed products',
                      style: ReportStudioStyle.text(
                        13,
                        weight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: AquaColors.line),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Product',
                            style: ReportStudioStyle.text(
                              11,
                              color: AquaColors.muted,
                            ),
                          ),
                        ),
                        Text(
                          'Quantity · kg',
                          style: ReportStudioStyle.text(
                            11,
                            color: AquaColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: AquaColors.line),
                  _ProductList(
                    products: products,
                    total: report.feedKg,
                    colors: colors,
                  ),
                ],
              ),
            ],
          );
        }
        if (index == 1) {
          return Padding(
            padding: const EdgeInsets.only(top: 24, bottom: 2),
            child: Text(
              'Feed by cycle',
              style: ReportStudioStyle.text(15, weight: FontWeight.w800),
            ),
          );
        }
        final cycle = cycles[index - 2];
        final open = !_collapsed.contains(cycle.entry.id);
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: _FeedSurface(
            widgetKey: ValueKey('report-feed-${cycle.entry.id}'),
            children: [
              ColoredBox(
                color: ReportStudioStyle.wash,
                child: Semantics(
                  expanded: open,
                  child: TextButton(
                    key: ValueKey('report-feed-toggle-${cycle.entry.id}'),
                    onPressed: () => setState(() {
                      if (!_collapsed.add(cycle.entry.id)) {
                        _collapsed.remove(cycle.entry.id);
                      }
                    }),
                    style: TextButton.styleFrom(
                      foregroundColor: AquaColors.ink,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      minimumSize: const Size.fromHeight(60),
                      shape: const RoundedRectangleBorder(),
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final identity = Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${cycle.entry.pond.name} · Cycle ${cycle.entry.number}',
                              style: ReportStudioStyle.text(
                                12,
                                weight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Stocked ${reportDate(cycle.entry.cycle.stockingDate)}',
                              style: ReportStudioStyle.text(
                                11,
                                color: AquaColors.muted,
                              ),
                            ),
                          ],
                        );
                        final quantity = Text(
                          '${reportNumber(cycle.archive.totalFeedUsed)} kg',
                          style: ReportStudioStyle.text(
                            12,
                            color: AquaColors.brand,
                            weight: FontWeight.w800,
                          ),
                        );
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child:
                                  constraints.maxWidth < 280 ||
                                      MediaQuery.textScalerOf(
                                            context,
                                          ).scale(13) >
                                          20
                                  ? Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        identity,
                                        const SizedBox(height: 7),
                                        quantity,
                                      ],
                                    )
                                  : Row(
                                      children: [
                                        Expanded(child: identity),
                                        const SizedBox(width: 10),
                                        quantity,
                                      ],
                                    ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              open ? Icons.expand_less : Icons.expand_more,
                              size: 18,
                              color: AquaColors.muted,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
              if (open) ...[
                const Divider(height: 1, color: AquaColors.line),
                _ProductList(
                  products: report.feedProductsFor(cycle.entry.id),
                  total: cycle.archive.totalFeedUsed,
                  colors: colors,
                  showShares: false,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ProductList extends StatelessWidget {
  const _ProductList({
    required this.products,
    required this.total,
    required this.colors,
    this.showShares = true,
  });
  final List<ReportBreakdown> products;
  final double total;
  final Map<String, Color> colors;
  final bool showShares;
  @override
  Widget build(BuildContext context) {
    final signed = products.any((p) => p.quantity < 0);
    final sum = products.fold<double>(0, (s, p) => s + p.quantity);
    final compare = !signed && total > 0 && (sum - total).abs() < .01;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (products.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'No feed use recorded.',
                style: ReportStudioStyle.text(12),
              ),
            ),
          for (var i = 0; i < products.length; i++) ...[
            _ProductRow(
              product: products[i],
              color: colors[products[i].name] ?? AquaColors.brand,
              share: compare && showShares
                  ? products[i].quantity / total
                  : null,
            ),
            if (i != products.length - 1)
              const Divider(height: 1, color: AquaColors.surfaceHigh),
          ],
          if (signed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Includes signed nursery feed allocations.',
                style: ReportStudioStyle.text(11, color: AquaColors.muted),
              ),
            ),
          if (products.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                '${reportNumber(total)} kg',
                style: ReportStudioStyle.text(12, weight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({required this.product, required this.color, this.share});
  final ReportBreakdown product;
  final Color color;
  final double? share;
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label:
        '${product.name}, ${reportNumber(product.quantity)} kilograms${share == null ? '' : ', ${(share! * 100).toStringAsFixed(1)} percent of total feed'}',
    child: ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final name = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(
                    key: ValueKey('report-feed-dot-${product.name}'),
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    product.name,
                    style: ReportStudioStyle.text(12, weight: FontWeight.w600),
                  ),
                ),
              ],
            );
            final value = Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${reportNumber(product.quantity)} kg',
                  style: ReportStudioStyle.text(13, weight: FontWeight.w800),
                ),
                if (share != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    '${(share! * 100).toStringAsFixed(1)}% of total',
                    key: ValueKey('report-feed-share-${product.name}'),
                    style: ReportStudioStyle.text(11, color: AquaColors.muted),
                  ),
                ],
              ],
            );
            final measure = TextPainter(
              text: TextSpan(
                text: '${reportNumber(product.quantity)} kg',
                style: ReportStudioStyle.text(13, weight: FontWeight.w800),
              ),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout();
            if (constraints.maxWidth < 260 ||
                MediaQuery.textScalerOf(context).scale(13) > 20 ||
                measure.width > constraints.maxWidth * .5) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [name, const SizedBox(height: 7), value],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: name),
                const SizedBox(width: 12),
                value,
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _FeedSurface extends StatelessWidget {
  const _FeedSurface({required this.children, this.widgetKey});
  final Key? widgetKey;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    key: widgetKey,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: AquaColors.surface,
      border: Border.all(color: AquaColors.line),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}
