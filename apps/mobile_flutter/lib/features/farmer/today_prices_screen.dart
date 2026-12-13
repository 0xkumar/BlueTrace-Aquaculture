import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/data/farmer_dashboard_repository.dart';
import '../../core/models/models.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/role_nav.dart';

class TodayPricesScreen extends ConsumerStatefulWidget {
  const TodayPricesScreen({super.key});
  @override
  ConsumerState<TodayPricesScreen> createState() => _TodayPricesScreenState();
}

class _TodayPricesScreenState extends ConsumerState<TodayPricesScreen> {
  static const species = Species.vannamei;
  String get speciesName => 'Vannamei';

  Future<void> refreshPrices() async {
    ref.invalidate(todayReferencePricesProvider);
    try {
      await ref.read(todayReferencePricesProvider.future);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final day = DateTime.parse(referencePriceDay(DateTime.now()));
    return AquaPage(
      title: 'Today Prices',
      eyebrow: '${DateFormat('d MMM yyyy').format(day)} · India',
      actions: [
        IconButton(
          tooltip: 'Refresh prices',
          onPressed: refreshPrices,
          icon: const Icon(Icons.refresh_rounded, color: AquaColors.brand),
        ),
      ],
      bottomNavigationBar: const RoleNav(role: 'farmer', index: 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 520;
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Vannamei',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    if (!compact)
                      Text(
                        '$speciesName prices',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    const Text(
                      'Count/kg · ₹/kg',
                      style: TextStyle(fontSize: 12, color: AquaColors.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ref
                      .watch(todayReferencePricesProvider)
                      .when(
                        loading: () => const Align(
                          alignment: Alignment.topCenter,
                          child: LinearProgressIndicator(),
                        ),
                        error: (_, _) => Center(
                          child: EmptyState(
                            title: 'Could not load prices',
                            detail: 'Check your connection and try again.',
                            action: OutlinedButton(
                              onPressed: refreshPrices,
                              child: const Text('Retry'),
                            ),
                          ),
                        ),
                        data: (rows) {
                          final visible =
                              rows
                                  .where((row) => species == row.species)
                                  .where(
                                    (row) =>
                                        row.market == 'India' &&
                                        row.count.isFinite &&
                                        row.count > 0 &&
                                        row.count <= 200 &&
                                        row.pricePerKg.isFinite &&
                                        row.pricePerKg >= 0,
                                  )
                                  .toList()
                                ..sort((a, b) => a.count.compareTo(b.count));
                          if (visible.isEmpty) {
                            return Center(
                              child: EmptyState(
                                title: 'No $speciesName prices published',
                                detail:
                                    'Admin’s saved prices will appear here and remain until updated.',
                              ),
                            );
                          }
                          return _PriceTable(
                            key: ValueKey('${species.name}/India'),
                            prices: visible,
                          );
                        },
                      ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  key: const ValueKey('today-prices-harvest-support'),
                  onPressed: () => context.push('/farmer/harvest-support'),
                  icon: const Icon(Icons.support_agent_rounded, size: 20),
                  label: const Text('Harvest Support'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                ),
                Text(
                  compact
                      ? 'Reference prices'
                      : 'Reference rates · Final price depends on grading.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AquaColors.muted,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Fits ordinary daily rates into the available screen height. Unusually long
/// lists use page buttons rather than tiny text or a vertically scrolling table.
class _PriceTable extends StatefulWidget {
  const _PriceTable({super.key, required this.prices});
  final List<ReferencePrice> prices;
  @override
  State<_PriceTable> createState() => _PriceTableState();
}

class _PriceTableState extends State<_PriceTable> {
  int page = 0;
  @override
  void didUpdateWidget(covariant _PriceTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.prices.map((row) => row.count).join(',') !=
        widget.prices.map((row) => row.count).join(',')) {
      page = 0;
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(18) / 18;
      final headerHeight = math.min(
        20 * scale + 10,
        constraints.maxHeight * .3,
      );
      final paginationHeight = math.min(56.0, constraints.maxHeight * .4);
      final minimumRowHeight = math.max(34.0, 24 * scale + 8);
      var capacity = math.max(
        1,
        ((constraints.maxHeight - headerHeight) / minimumRowHeight).floor(),
      );
      final paged = widget.prices.length > capacity;
      if (paged) {
        capacity = math.max(
          1,
          ((constraints.maxHeight - headerHeight - paginationHeight) /
                  minimumRowHeight)
              .floor(),
        );
      }
      final pages = (widget.prices.length / capacity).ceil();
      final current = page.clamp(0, pages - 1);
      final start = current * capacity;
      final end = math.min(widget.prices.length, start + capacity);
      final rows = widget.prices.sublist(start, end);
      final available =
          constraints.maxHeight - headerHeight - (paged ? paginationHeight : 0);
      final rowHeight = math.min(60.0, available / rows.length);
      return Column(
        children: [
          Table(
            columnWidths: const {0: FlexColumnWidth(), 1: FlexColumnWidth(1.4)},
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(
                children: [
                  SizedBox(
                    height: headerHeight,
                    child: const Padding(
                      padding: EdgeInsets.only(left: 14),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Count',
                          style: TextStyle(
                            color: AquaColors.muted,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    height: headerHeight,
                    child: const Padding(
                      padding: EdgeInsets.only(right: 14),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          'Price',
                          style: TextStyle(
                            color: AquaColors.muted,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              for (final price in rows)
                TableRow(
                  children: [
                    _PriceCell(
                      value: NumberFormat('0.##').format(price.count),
                      price: false,
                      height: rowHeight,
                    ),
                    _PriceCell(
                      value: NumberFormat.currency(
                        locale: 'en_IN',
                        symbol: '₹',
                        decimalDigits:
                            price.pricePerKg == price.pricePerKg.roundToDouble()
                            ? 0
                            : 2,
                      ).format(price.pricePerKg),
                      price: true,
                      height: rowHeight,
                    ),
                  ],
                ),
            ],
          ),
          const Spacer(),
          if (paged)
            SizedBox(
              height: paginationHeight,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${start + 1}–$end of ${widget.prices.length}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AquaColors.muted,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('price-previous-page'),
                    tooltip: 'Previous prices',
                    onPressed: current == 0
                        ? null
                        : () => setState(() => page = current - 1),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  IconButton(
                    key: const ValueKey('price-next-page'),
                    tooltip: 'More prices',
                    onPressed: current == pages - 1
                        ? null
                        : () => setState(() => page = current + 1),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _PriceCell extends StatelessWidget {
  const _PriceCell({
    required this.value,
    required this.price,
    required this.height,
  });
  final String value;
  final bool price;
  final double height;
  @override
  Widget build(BuildContext context) => Container(
    height: height,
    padding: const EdgeInsets.only(bottom: 5),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      decoration: BoxDecoration(
        color: AquaColors.surface,
        borderRadius: BorderRadius.horizontal(
          left: price ? Radius.zero : const Radius.circular(10),
          right: price ? const Radius.circular(10) : Radius.zero,
        ),
      ),
      child: Align(
        alignment: price ? Alignment.centerRight : Alignment.centerLeft,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: price ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: price ? FontWeight.w700 : FontWeight.w400,
              color: price ? AquaColors.brand : AquaColors.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    ),
  );
}
