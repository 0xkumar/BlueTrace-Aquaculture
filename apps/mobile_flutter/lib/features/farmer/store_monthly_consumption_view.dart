import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/data/seed_repository.dart' show seedDate;
import '../../core/widgets/aqua_dropdown.dart';
import '../../core/widgets/page_navigation.dart';
import 'store_overview_view.dart' show storeMoney;

class StoreMonthlyConsumptionView extends ConsumerWidget {
  const StoreMonthlyConsumptionView({
    super.key,
    required this.farmId,
    required this.selectedMonth,
    required this.onMonthChanged,
  });
  final String farmId;
  final String? selectedMonth;
  final ValueChanged<String> onMonthChanged;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = storeMonthlyConsumptionProvider((
      farmId: farmId,
      month: selectedMonth,
    ));
    final result = ref.watch(provider);
    final report = result.asData?.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            const title = Text(
              'Pond consumption',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AquaColors.ink,
              ),
            );
            final selector = report == null
                ? null
                : _MonthSelector(report: report, onChanged: onMonthChanged);
            if (constraints.maxWidth <
                MediaQuery.textScalerOf(context).scale(280)) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title,
                  if (selector != null) ...[
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerRight, child: selector),
                  ],
                ],
              );
            }
            return Row(
              children: [
                const Expanded(child: title),
                if (selector != null) ...[const SizedBox(width: 8), selector],
              ],
            );
          },
        ),
        const SizedBox(height: 15),
        result.when(
          skipLoadingOnRefresh: false,
          loading: () => const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Loading monthly expenses…'),
          ),
          error: (error, _) => _ReportError(
            error: error,
            onRetry: () => ref.invalidate(provider),
          ),
          data: (data) => _MonthSummary(
            report: data,
            onPond: (pond) => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => StoreMonthlyPondScreen(
                  farmId: farmId,
                  month: data.month,
                  pond: pond,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MonthSelector extends StatelessWidget {
  const _MonthSelector({required this.report, required this.onChanged});
  final StoreMonthlyConsumption report;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    // Adjacent months keep empty periods reachable from the compact selector.
    final months = {
      ...report.months,
      report.month,
      for (final offset in [-1, 1])
        seedDate(
          DateTime(report.monthDate.year, report.monthDate.month + offset),
        ),
    }.toList()..sort((a, b) => b.compareTo(a));
    return Semantics(
      label: 'Choose month',
      child: SizedBox(
        width: MediaQuery.textScalerOf(context).scale(108).clamp(108, 160),
        child: AquaDropdownButton<String>(
          key: ValueKey('store-month-selector-${report.month}'),
          value: report.month,
          isExpanded: true,
          isDense: true,
          menuMinWidth: 210,
          style: const TextStyle(
            fontFamily: 'Noto Sans',
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AquaColors.onBrandSoft,
          ),
          icon: const Icon(
            Icons.keyboard_arrow_down,
            size: 18,
            color: AquaColors.onBrandSoft,
          ),
          decoration: InputDecoration(
            constraints: const BoxConstraints(minHeight: 44),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 10,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: const BorderSide(color: AquaColors.line),
            ),
          ),
          items: [
            for (final month in months)
              DropdownMenuItem(
                value: month,
                child: Text(
                  DateFormat('MMMM yyyy').format(DateTime.parse(month)),
                ),
              ),
          ],
          selectedItemBuilder: (_) => [
            for (final month in months)
              Text(
                DateFormat('MMM yyyy').format(DateTime.parse(month)),
                semanticsLabel: DateFormat(
                  'MMMM yyyy',
                ).format(DateTime.parse(month)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
          onChanged: (value) {
            if (value != null) onChanged(value);
          },
        ),
      ),
    );
  }
}

class _MonthSummary extends StatelessWidget {
  const _MonthSummary({required this.report, required this.onPond});
  final StoreMonthlyConsumption report;
  final ValueChanged<StoreMonthlyPond> onPond;

  @override
  Widget build(BuildContext context) {
    if (!report.canViewFinancials) {
      return const _Panel(
        child: Text(
          'Financial access is required to view monthly pond expenses. Ask the farm owner to enable it.',
        ),
      );
    }
    final ponds = report.ponds;
    return Material(
      key: const ValueKey('store-month-statement'),
      color: AquaColors.surface,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: AquaColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ColoredBox(
            color: AquaColors.surfaceLow,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 11, horizontal: 14),
              child: _StatementColumns(
                pond: Text('Pond'),
                cost: Text('Recorded cost', textAlign: TextAlign.right),
                style: TextStyle(fontSize: 11, color: AquaColors.muted),
              ),
            ),
          ),
          const Divider(height: 1, thickness: 1),
          if (ponds.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No recorded pond expenses in this month.'),
            ),
          for (final pond in ponds) ...[
            Semantics(
              button: true,
              label: 'View ${pond.name} expenses',
              child: InkWell(
                key: ValueKey('store-month-pond-${pond.id}'),
                onTap: () => onPond(pond),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 14,
                    ),
                    child: _StatementColumns(
                      pond: Text(
                        pond.name,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      cost: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            storeMoney(pond.total),
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontFamily: 'Discussion Sans',
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: AquaColors.ink,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          if (pond.hasUnpriced)
                            const Text(
                              'Some prices unavailable',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 11,
                                color: AquaColors.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const Divider(height: 1, thickness: 1),
          ],
          ColoredBox(
            color: AquaColors.surfaceLow,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final narrow = constraints.maxWidth < 300;
                      final label = Text(
                        'Monthly expenses',
                        style: TextStyle(
                          fontSize: narrow ? 11 : 12,
                          color: AquaColors.ink,
                        ),
                      );
                      final total = Text(
                        storeMoney(report.total),
                        key: const ValueKey('store-month-total'),
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontFamily: 'Discussion Sans',
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -.2,
                          color: AquaColors.ink,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      );
                      if (constraints.maxWidth <
                          MediaQuery.textScalerOf(context).scale(240)) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [label, const SizedBox(height: 4), total],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(flex: 4, child: label),
                          const SizedBox(width: 8),
                          Expanded(flex: 6, child: total),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${ponds.length} ${ponds.length == 1 ? 'pond' : 'ponds'}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AquaColors.muted,
                    ),
                  ),
                  if (report.partialAccess || report.hasUnpriced) ...[
                    const SizedBox(height: 8),
                    if (report.partialAccess)
                      const Text(
                        'Only ponds with financial access are included.',
                        style: TextStyle(fontSize: 12, color: AquaColors.muted),
                      ),
                    if (report.hasUnpriced)
                      const Text(
                        'Known recorded cost · some entries have no INR price',
                        style: TextStyle(fontSize: 12, color: AquaColors.muted),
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

class _StatementColumns extends StatelessWidget {
  const _StatementColumns({
    required this.pond,
    required this.cost,
    this.style = const TextStyle(fontSize: 14, color: AquaColors.ink),
  });
  final Widget pond, cost;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => DefaultTextStyle.merge(
    style: style,
    child: LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth <
            MediaQuery.textScalerOf(context).scale(240)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              pond,
              const SizedBox(height: 4),
              Align(alignment: Alignment.centerRight, child: cost),
            ],
          );
        }
        return Row(
          children: [
            Expanded(flex: 5, child: pond),
            const SizedBox(width: 8),
            Expanded(flex: 5, child: cost),
          ],
        );
      },
    ),
  );
}

const _pondSecondaryInk = Color(0xFF2E4549);

class StoreMonthlyPondScreen extends ConsumerStatefulWidget {
  const StoreMonthlyPondScreen({
    super.key,
    required this.farmId,
    required this.month,
    required this.pond,
  });
  final String farmId, month;
  final StoreMonthlyPond pond;

  @override
  ConsumerState<StoreMonthlyPondScreen> createState() =>
      _StoreMonthlyPondScreenState();
}

class _StoreMonthlyPondScreenState
    extends ConsumerState<StoreMonthlyPondScreen> {
  late String month = widget.month;
  static const allCategories = '__all__';
  String category = allCategories;
  final scroll = ScrollController();

  @override
  void didUpdateWidget(covariant StoreMonthlyPondScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.farmId != widget.farmId ||
        oldWidget.pond.id != widget.pond.id ||
        oldWidget.month != widget.month) {
      month = widget.month;
      category = allCategories;
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void chooseMonth(String value) {
    if (value == month) return;
    setState(() {
      month = value;
      category = allCategories;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void chooseCategory(String value) {
    if (category == value) return;
    setState(() => category = value);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final provider = storeMonthlyPondConsumptionProvider((
      farmId: widget.farmId,
      month: month,
      pondId: widget.pond.id,
    ));
    final result = ref.watch(provider);
    final report = result.asData?.value;
    final selected = DateTime.parse(month);
    final allEntries =
        (report?.canViewFinancials == true
              ? report!.entries
                    .where(
                      (entry) =>
                          entry.pondId == widget.pond.id &&
                          entry.date.year == selected.year &&
                          entry.date.month == selected.month,
                    )
                    .toList()
              : <StoreMonthlyEntry>[])
          ..sort((a, b) {
            final day = b.date.compareTo(a.date);
            return day == 0 ? a.id.compareTo(b.id) : day;
          });
    final categories =
        allEntries.map((entry) => entry.category).toSet().toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (report != null &&
        category != allCategories &&
        !categories.contains(category)) {
      category = allCategories;
    }
    final activeCategory = categories.contains(category)
        ? category
        : allCategories;
    final pond = report?.ponds
        .where((row) => row.id == widget.pond.id)
        .firstOrNull;
    final months = {
      widget.month,
      month,
      ...?report?.months,
      for (final offset in [-1, 1])
        seedDate(
          DateTime(
            DateTime.parse(month).year,
            DateTime.parse(month).month + offset,
          ),
        ),
    }.toList()..sort((a, b) => b.compareTo(a));
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AquaColors.ink,
        elevation: 0,
        toolbarHeight: 52,
        leading: pageBackButton(context),
        title: const Text(
          'Pond consumption',
          style: TextStyle(
            fontFamily: 'Discussion Sans',
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: AquaColors.ink,
          ),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1),
        ),
      ),
      body: SafeArea(
        top: false,
        child: DefaultTextStyle.merge(
          style: const TextStyle(
            fontFamily: 'Discussion Sans',
            fontSize: 14,
            height: 1.35,
            color: AquaColors.ink,
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      pond?.name ?? widget.pond.name,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -.4,
                        color: AquaColors.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final categoryFilter = _PondCompactSelector(
                          id: 'store-pond-category-selector',
                          label: 'Choose category',
                          value: activeCategory,
                          options: {
                            allCategories: 'All categories',
                            for (final item in categories) item: item,
                          },
                          onChanged: report?.canViewFinancials == true
                              ? chooseCategory
                              : null,
                          selected: activeCategory != allCategories,
                        );
                        final dateFilter = SizedBox(
                          width: MediaQuery.textScalerOf(
                            context,
                          ).scale(98).clamp(98.0, 180.0).toDouble(),
                          child: _PondCompactSelector(
                            id: 'store-pond-month-selector',
                            label: 'Choose month',
                            value: month,
                            options: {
                              for (final value in months)
                                value: DateFormat(
                                  'MMM yyyy',
                                ).format(DateTime.parse(value)),
                            },
                            fullLabels: {
                              for (final value in months)
                                value: DateFormat(
                                  'MMMM yyyy',
                                ).format(DateTime.parse(value)),
                            },
                            onChanged: chooseMonth,
                          ),
                        );
                        if (constraints.maxWidth <
                            MediaQuery.textScalerOf(context).scale(260)) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              categoryFilter,
                              Align(
                                alignment: Alignment.centerRight,
                                child: dateFilter,
                              ),
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: categoryFilter),
                            const SizedBox(width: 12),
                            dateFilter,
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              Expanded(
                child: result.when(
                  skipLoadingOnRefresh: false,
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (error, _) => Padding(
                    padding: const EdgeInsets.all(16),
                    child: _ReportError(
                      error: error,
                      onRetry: () => ref.invalidate(provider),
                    ),
                  ),
                  data: (data) {
                    if (!data.canViewFinancials) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'Financial access is required to view monthly pond expenses. Ask the farm owner to enable it.',
                        ),
                      );
                    }
                    final filtered = activeCategory != allCategories;
                    final entries = filtered
                        ? allEntries
                              .where(
                                (entry) => entry.category == activeCategory,
                              )
                              .toList()
                        : allEntries;
                    final current = data.ponds
                        .where((row) => row.id == widget.pond.id)
                        .firstOrNull;
                    final total =
                        (filtered ? null : current?.total) ??
                        entries.fold<double>(
                          0,
                          (sum, row) => sum + (row.amount ?? 0),
                        );
                    final unpriced =
                        (!filtered && current?.hasUnpriced == true) ||
                        entries.any((entry) => entry.hasUnpriced);
                    final hasPrices =
                        entries.any((entry) => entry.amount != null) ||
                        (entries.isEmpty &&
                            !filtered &&
                            current != null &&
                            !current.hasUnpriced);
                    final priceUnavailable = unpriced && !hasPrices;
                    final label = filtered
                        ? (unpriced
                              ? 'Known category expenses'
                              : 'Category expenses')
                        : (unpriced
                              ? 'Known monthly expenses'
                              : 'Monthly expenses');
                    final value = priceUnavailable
                        ? 'Price unavailable'
                        : storeMoney(total);
                    return RefreshIndicator(
                      onRefresh: () async {
                        ref
                            .read(storeConsumptionRevisionProvider.notifier)
                            .changed();
                        await ref.read(provider.future);
                      },
                      child: ListView.builder(
                        controller: scroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        itemCount: entries.length + 2,
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (unpriced || data.partialAccess)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    child: Text(
                                      [
                                        if (unpriced)
                                          'Some prices unavailable.',
                                        if (data.partialAccess)
                                          'Only expenses with financial access are included.',
                                      ].join(' '),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: _pondSecondaryInk,
                                      ),
                                    ),
                                  ),
                                if (entries.isNotEmpty)
                                  const _PondExpenseHeader(),
                                if (entries.isEmpty)
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 24),
                                    child: Text(
                                      'No recorded pond expenses in this month.',
                                      style: TextStyle(
                                        color: _pondSecondaryInk,
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          }
                          if (index == entries.length + 1) {
                            return _PondStatementFooter(
                              label: label,
                              value: value,
                            );
                          }
                          return _PondExpenseRow(entry: entries[index - 1]);
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PondCompactSelector extends StatelessWidget {
  const _PondCompactSelector({
    required this.id,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.fullLabels,
    this.selected = false,
  });
  final String id, label, value;
  final Map<String, String> options;
  final Map<String, String>? fullLabels;
  final ValueChanged<String>? onChanged;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    final visibleHeight = (scale.scale(12) * 1.35 + 8)
        .clamp(32.0, double.infinity)
        .toDouble();
    final tapHeight = (visibleHeight + 8)
        .clamp(44.0, double.infinity)
        .toDouble();
    return SizedBox(
      height: tapHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Container(
              key: ValueKey('$id-face'),
              height: visibleHeight,
              decoration: BoxDecoration(
                color: selected ? AquaColors.brandSoft : Colors.white,
                border: Border.all(
                  color: selected ? AquaColors.brand : AquaColors.inputLine,
                ),
                borderRadius: BorderRadius.circular(7),
              ),
            ),
          ),
          Semantics(
            label: label,
            child: AquaDropdownButton<String>(
              key: ValueKey(id),
              value: value,
              isExpanded: true,
              isDense: true,
              menuMinWidth: 210,
              style: const TextStyle(
                fontFamily: 'Discussion Sans',
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AquaColors.ink,
              ),
              icon: const Padding(
                padding: EdgeInsets.only(right: 8),
                child: Icon(
                  Icons.keyboard_arrow_down,
                  size: 14,
                  color: AquaColors.ink,
                ),
              ),
              items: [
                for (final item in options.entries)
                  DropdownMenuItem(
                    value: item.key,
                    child: Text(fullLabels?[item.key] ?? item.value),
                  ),
              ],
              selectedItemBuilder: (_) => [
                for (final item in options.entries)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text(
                      item.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      semanticsLabel: fullLabels?[item.key] ?? item.value,
                    ),
                  ),
              ],
              onChanged: onChanged == null
                  ? null
                  : (value) {
                      if (value != null) onChanged!(value);
                    },
            ),
          ),
        ],
      ),
    );
  }
}

class _PondStatementFooter extends StatelessWidget {
  const _PondStatementFooter({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 52),
    padding: const EdgeInsets.symmetric(vertical: 12),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: AquaColors.line)),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final text = Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: AquaColors.ink,
          ),
        );
        final amount = Text(
          value,
          key: const ValueKey('store-pond-month-footer-total'),
          textAlign: TextAlign.right,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            letterSpacing: -.3,
            color: AquaColors.ink,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        );
        if (constraints.maxWidth <
            MediaQuery.textScalerOf(context).scale(240)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [text, const SizedBox(height: 4), amount],
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: text),
            const SizedBox(width: 12),
            Flexible(child: amount),
          ],
        );
      },
    ),
  );
}

class _PondExpenseHeader extends StatelessWidget {
  const _PondExpenseHeader();
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 9),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: AquaColors.line)),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        const style = TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: AquaColors.ink,
        );
        if (constraints.maxWidth <
            MediaQuery.textScalerOf(context).scale(240)) {
          return const Row(
            children: [
              Expanded(child: Text('Date · Expense', style: style)),
              Text('Amount', style: style),
            ],
          );
        }
        return const Row(
          children: [
            SizedBox(width: 43, child: Text('Date', style: style)),
            SizedBox(width: 9),
            Expanded(child: Text('Expense', style: style)),
            Text('Amount', style: style),
          ],
        );
      },
    ),
  );
}

class _PondExpenseRow extends StatelessWidget {
  const _PondExpenseRow({required this.entry});
  final StoreMonthlyEntry entry;
  @override
  Widget build(BuildContext context) {
    final amount = entry.amount == null
        ? 'Price unavailable'
        : storeMoney(entry.amount!);
    const amountStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w500,
      color: AquaColors.ink,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Container(
      key: ValueKey('store-pond-month-entry-${entry.id}'),
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE5EBEB))),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final date = Text(
            DateFormat('d MMM').format(entry.date),
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: AquaColors.ink,
            ),
          );
          final description = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                entry.description,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                  color: AquaColors.ink,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                [
                  entry.category,
                  if (entry.quantity != null)
                    '${inventoryNumber(entry.quantity!)}${entry.unit == null || entry.unit!.isEmpty ? '' : ' ${entry.unit}'}',
                ].join(' · '),
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.4,
                  color: _pondSecondaryInk,
                ),
              ),
            ],
          );
          final scale = MediaQuery.textScalerOf(context);
          final painter = TextPainter(
            text: TextSpan(
              text: amount,
              style: amountStyle.copyWith(fontFamily: 'Discussion Sans'),
            ),
            textScaler: scale,
            textDirection: Directionality.of(context),
          )..layout();
          final amountWidth = painter.width;
          painter.dispose();
          final value = Text(
            amount,
            textAlign: TextAlign.right,
            style: amountStyle,
          );
          if (constraints.maxWidth < scale.scale(240) ||
              amountWidth > constraints.maxWidth * .42) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: date),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: Align(alignment: Alignment.topRight, child: value),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                description,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 43, child: date),
              const SizedBox(width: 9),
              Expanded(child: description),
              const SizedBox(width: 9),
              value,
            ],
          );
        },
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AquaColors.line),
      borderRadius: BorderRadius.circular(15),
    ),
    child: child,
  );
}

class _ReportError extends StatelessWidget {
  const _ReportError({required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => _Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          error is FormatException
              ? (error as FormatException).message
              : 'Monthly expenses could not be loaded.',
        ),
        TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}
