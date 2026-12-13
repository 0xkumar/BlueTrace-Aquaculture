import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/data/pond_overview_repository.dart';
import '../../core/domain/count_protocol.dart';
import '../../core/domain/pond_weight.dart';
import '../../core/models/models.dart';

/// The approved grouped-action treatment, scoped to Pond Overview.
abstract final class PondOverviewStyle {
  static const surface = AquaColors.surface;
  static const primary = AquaColors.brand;
  static const ink = AquaColors.ink;
  static const muted = AquaColors.muted;
  static const line = AquaColors.line;
  static const radius = 14.0;

  static TextStyle text(
    double size, {
    Color color = ink,
    FontWeight weight = FontWeight.w400,
    double height = 1.5,
  }) => TextStyle(
    fontFamily: 'Manrope',
    fontSize: size,
    height: height,
    color: color,
    fontWeight: weight,
    fontVariations: [FontVariation('wght', weight.value.toDouble())],
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

class PondOverviewContent extends StatelessWidget {
  const PondOverviewContent({
    super.key,
    required this.pond,
    required this.farmName,
    required this.farmLoading,
    required this.cropFeed,
    required this.cropFeedLoading,
    required this.cropFeedError,
    required this.growth,
    required this.growthLoading,
    required this.growthError,
    required this.onDailyRecords,
    required this.onHarvest,
    required this.onInsights,
    required this.onNurseryShifting,
    required this.onStartCycle,
    this.summaryRefreshing = false,
    this.shareCode,
  });
  final PondSummary pond;
  final String? shareCode, farmName;
  final PondCropFeedBreakdown? cropFeed;
  final PondWeightReading? growth;
  final bool farmLoading, cropFeedLoading, cropFeedError;
  final bool growthLoading, growthError;
  final bool summaryRefreshing;
  final VoidCallback onDailyRecords,
      onHarvest,
      onInsights,
      onNurseryShifting,
      onStartCycle;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 620),
      child: CustomScrollView(
        key: const ValueKey('pond-overview-scroll'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Identity(
                    pond: pond,
                    farmName: farmName,
                    farmLoading: farmLoading,
                    shareCode: shareCode,
                  ),
                  if (pond.cycleClosed || !pond.isStocked)
                    _InactivePond(pond: pond, onDailyRecords: onDailyRecords)
                  else ...[
                    const SizedBox(height: 20),
                    _Metrics(
                      pond: pond,
                      cropFeed: cropFeed,
                      cropFeedLoading: cropFeedLoading,
                      cropFeedError: cropFeedError,
                      growth: growth,
                      growthLoading: growthLoading,
                      growthError: growthError,
                      summaryRefreshing: summaryRefreshing,
                      onAddCount: onInsights,
                    ),
                    const SizedBox(height: 20),
                    _Panel(
                      widgetKey: const ValueKey('pond-overview-manage'),
                      child: Column(
                        children: [
                          SizedBox(
                            key: const ValueKey('pond-overview-daily-primary'),
                            width: double.infinity,
                            child: _PrimaryAction(
                              widgetKey: const ValueKey(
                                'pond-action-Daily Records',
                              ),
                              title: 'Daily Records',
                              icon: Icons.edit_calendar_outlined,
                              onTap: onDailyRecords,
                              tonal: true,
                            ),
                          ),
                          const _Rule(),
                          _ActionRow(
                            'Pond Insights',
                            Icons.insights_outlined,
                            onInsights,
                          ),
                          const _Rule(),
                          _ActionRow(
                            'Pond History',
                            Icons.history_outlined,
                            () =>
                                context.push('/farmer/pond/${pond.id}/history'),
                          ),
                          const _Rule(),
                          _ActionRow(
                            'Nursery Shifting',
                            Icons.move_up_outlined,
                            onNurseryShifting,
                          ),
                          const _Rule(),
                          _ActionRow(
                            'Harvest',
                            Icons.inventory_2_outlined,
                            onHarvest,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!pond.cycleClosed && pond.isStocked)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: _HarvestSupport(
                    onTap: () => context.push('/farmer/harvest-support'),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _Identity extends StatelessWidget {
  const _Identity({
    required this.pond,
    required this.farmName,
    required this.farmLoading,
    this.shareCode,
  });
  final PondSummary pond;
  final String? farmName, shareCode;
  final bool farmLoading;

  @override
  Widget build(BuildContext context) {
    final active = !pond.cycleClosed && pond.isStocked;
    final area = pond.areaSquareMeters == null
        ? null
        : (pond.areaSquareMeters! / 4046.8564224).toStringAsFixed(2);
    final status = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 5,
          height: 5,
          decoration: BoxDecoration(
            color: active ? AquaColors.success : PondOverviewStyle.muted,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          active
              ? 'Running'
              : pond.isPreparing
              ? 'Pond Preparation'
              : 'Ready',
          style: PondOverviewStyle.text(
            11,
            color: active ? AquaColors.success : PondOverviewStyle.muted,
            weight: FontWeight.w700,
          ),
        ),
      ],
    );
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          pond.name,
          style: PondOverviewStyle.text(
            26,
            weight: FontWeight.w800,
            height: 1.18,
          ).copyWith(letterSpacing: -.7),
        ),
        const SizedBox(height: 6),
        Text(
          farmName ?? (farmLoading ? 'Loading farm…' : 'Farm unavailable'),
          style: PondOverviewStyle.text(12, color: PondOverviewStyle.muted),
        ),
      ],
    );
    return _Panel(
      widgetKey: const ValueKey('pond-overview-header'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 280 ||
                    MediaQuery.textScalerOf(context).scale(12) > 16) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [name, const SizedBox(height: 10), status],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: name),
                    const SizedBox(width: 10),
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: status,
                    ),
                  ],
                );
              },
            ),
            if (active) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'DOC ${pond.doc}',
                    style: PondOverviewStyle.text(
                      11,
                      color: PondOverviewStyle.muted,
                      weight: FontWeight.w600,
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 16,
                    color: PondOverviewStyle.line,
                  ),
                  Text(
                    '${pond.doc} ${pond.doc == 1 ? 'day' : 'days'} of culture',
                    style: PondOverviewStyle.text(
                      11,
                      color: PondOverviewStyle.muted,
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final paired =
                    constraints.maxWidth >= 240 &&
                    MediaQuery.textScalerOf(context).scale(12) <= 18;
                final width = paired
                    ? (constraints.maxWidth - 16) / 2
                    : constraints.maxWidth;
                return Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    for (final fact in [
                      (
                        'Area',
                        area == null
                            ? 'Not recorded'
                            : '$area ${area == '1.00' ? 'acre' : 'acres'}',
                      ),
                      (
                        'Species',
                        !active
                            ? '—'
                            : pond.species == Species.tiger
                            ? 'Tiger'
                            : 'Vannamei',
                      ),
                      (
                        'Stocked date',
                        !active || pond.cultureStartDate == null
                            ? '—'
                            : DateFormat(
                                'd MMM yyyy',
                              ).format(pond.cultureStartDate!),
                      ),
                      (
                        'Stocked PL',
                        !active
                            ? '—'
                            : NumberFormat.decimalPattern(
                                'en_IN',
                              ).format(pond.purchasedPl + pond.bonusPl),
                      ),
                    ])
                      SizedBox(
                        width: width,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              fact.$1,
                              style: PondOverviewStyle.text(
                                11,
                                color: PondOverviewStyle.muted,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              fact.$2,
                              style: PondOverviewStyle.text(
                                12,
                                weight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
            if (shareCode != null) ...[
              const SizedBox(height: 12),
              const _Rule(),
              const SizedBox(height: 9),
              SelectableText(
                'ID $shareCode',
                key: const ValueKey('pond-share-code'),
                style: PondOverviewStyle.text(
                  11,
                  color: PondOverviewStyle.muted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Metrics extends StatelessWidget {
  const _Metrics({
    required this.pond,
    required this.cropFeed,
    required this.cropFeedLoading,
    required this.cropFeedError,
    required this.growth,
    required this.growthLoading,
    required this.growthError,
    required this.onAddCount,
    required this.summaryRefreshing,
  });
  final PondSummary pond;
  final PondCropFeedBreakdown? cropFeed;
  final PondWeightReading? growth;
  final bool cropFeedLoading, cropFeedError, growthLoading, growthError;
  final bool summaryRefreshing;
  final VoidCallback onAddCount;

  @override
  Widget build(BuildContext context) {
    final totalFeed = cropFeed?.totalKg;
    final feedDetail = cropFeedError
        ? 'Feed total unavailable'
        : cropFeed != null &&
              cropFeed!.carriedInKg > 0 &&
              cropFeed!.transferredOutKg > 0
        ? 'After nursery transfers'
        : cropFeed != null && cropFeed!.carriedInKg > 0
        ? 'Includes nursery feed'
        : cropFeed != null && cropFeed!.transferredOutKg > 0
        ? 'After nursery transfer'
        : null;
    final useEstimate =
        growth?.isEstimate ?? pond.doc < PondCountProtocol.requiredFromDoc;
    final missing = growth?.grams == null;
    final canAddCount =
        !growthLoading && !growthError && missing && !useEstimate;
    final weightDetail = summaryRefreshing || cropFeedLoading || growthLoading
        ? 'Updating cycle summary…'
        : growthError
        ? 'Weight unavailable'
        : missing
        ? (useEstimate ? 'Weight unavailable' : null)
        : growth?.calculatedOn != null
        ? 'Weight calculated on ${DateFormat('d MMM yyyy').format(growth!.calculatedOn!)}'
        : 'Calculation date unavailable';
    final values = [
      totalFeed == null
          ? '—'
          : NumberFormat('#,##,##0.#', 'en_IN').format(totalFeed),
      NumberFormat('#,##,##0.#', 'en_IN').format(pond.todayFeedKg),
      growth?.grams?.toStringAsFixed(2) ?? '—',
    ];
    return Column(
      key: const ValueKey('pond-overview-metrics'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Current cycle',
          style: PondOverviewStyle.text(14, weight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final cellWidth = (constraints.maxWidth - 42) / 3;
            final large = MediaQuery.textScalerOf(context).scale(12) > 16;
            final stack =
                large ||
                values.any((value) {
                  final painter = TextPainter(
                    text: TextSpan(
                      text: '$value kg',
                      style: PondOverviewStyle.text(
                        18,
                        weight: FontWeight.w800,
                      ),
                    ),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                  )..layout();
                  final tooWide = painter.width > cellWidth;
                  painter.dispose();
                  return tooWide;
                });
            final labels = [
              stack ? 'Total feed used' : 'Total feed\nused',
              stack ? 'Today recorded feed' : 'Today recorded\nfeed',
              useEstimate
                  ? (stack ? 'Estimated Growth' : 'Estimated\nGrowth')
                  : (stack ? 'Shrimp weight' : 'Shrimp\nweight'),
            ];
            final labelStyle = DefaultTextStyle.of(context).style.merge(
              PondOverviewStyle.text(11, color: PondOverviewStyle.muted),
            );
            double? labelHeight;
            if (!stack) {
              var tallest = 0.0;
              for (final label in labels) {
                final painter = TextPainter(
                  text: TextSpan(text: label, style: labelStyle),
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                )..layout(maxWidth: cellWidth);
                if (painter.height > tallest) tallest = painter.height;
                painter.dispose();
              }
              labelHeight = tallest;
            }
            final items = [
              _Metric(
                widgetKey: const ValueKey('pond-overview-total-feed'),
                label: labels[0],
                labelStyle: labelStyle,
                labelHeight: labelHeight,
                value: values[0],
                unit: totalFeed == null ? null : 'kg',
              ),
              _Metric(
                widgetKey: const ValueKey('pond-overview-today-feed'),
                label: labels[1],
                labelStyle: labelStyle,
                labelHeight: labelHeight,
                value: values[1],
                unit: 'kg',
              ),
              _Metric(
                widgetKey: const ValueKey('pond-overview-weight'),
                label: labels[2],
                labelStyle: labelStyle,
                labelHeight: labelHeight,
                value: values[2],
                unit: growth?.grams == null ? null : 'g',
              ),
            ];
            if (stack) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: _Rule(),
                      ),
                    items[i],
                  ],
                ],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10),
                        child: VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: PondOverviewStyle.line,
                        ),
                      ),
                    Expanded(child: items[i]),
                  ],
                ],
              ),
            );
          },
        ),
        if (feedDetail != null) ...[
          const SizedBox(height: 8),
          Text(
            feedDetail,
            style: PondOverviewStyle.text(11, color: PondOverviewStyle.muted),
          ),
        ],
        if (weightDetail != null) ...[
          const SizedBox(height: 8),
          Text(
            weightDetail,
            style: PondOverviewStyle.text(11, color: PondOverviewStyle.muted),
          ),
        ],
        if (canAddCount)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('pond-overview-add-count'),
              onPressed: onAddCount,
              style: TextButton.styleFrom(
                foregroundColor: PondOverviewStyle.ink,
                minimumSize: const Size(48, 48),
                padding: EdgeInsets.zero,
                textStyle: PondOverviewStyle.text(
                  12,
                  weight: FontWeight.w700,
                ).copyWith(decoration: TextDecoration.underline),
              ),
              child: const Text('Add shrimp count'),
            ),
          ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.widgetKey,
    required this.label,
    required this.labelStyle,
    required this.value,
    this.unit,
    this.labelHeight,
  });
  final Key widgetKey;
  final String label, value;
  final TextStyle labelStyle;
  final String? unit;
  final double? labelHeight;
  @override
  Widget build(BuildContext context) => Column(
    key: widgetKey,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        height: labelHeight,
        child: Text(label, style: labelStyle),
      ),
      const SizedBox(height: 5),
      Text.rich(
        TextSpan(
          text: value,
          children: [
            if (unit != null)
              TextSpan(
                text: ' $unit',
                style: PondOverviewStyle.text(
                  11,
                  color: PondOverviewStyle.muted,
                  weight: FontWeight.w600,
                ),
              ),
          ],
        ),
        style: PondOverviewStyle.text(
          18,
          weight: FontWeight.w800,
          height: 1.35,
        ),
      ),
    ],
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.widgetKey});
  final Key? widgetKey;
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
    key: widgetKey,
    color: PondOverviewStyle.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(PondOverviewStyle.radius),
      side: const BorderSide(color: PondOverviewStyle.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

class _Rule extends StatelessWidget {
  const _Rule();
  @override
  Widget build(BuildContext context) =>
      const Divider(height: 1, thickness: 1, color: PondOverviewStyle.line);
}

class _PrimaryAction extends StatelessWidget {
  const _PrimaryAction({
    required this.title,
    required this.onTap,
    this.icon,
    this.widgetKey,
    this.tonal = false,
  });
  final String title;
  final IconData? icon;
  final VoidCallback onTap;
  final Key? widgetKey;
  final bool tonal;
  @override
  Widget build(BuildContext context) => FilledButton(
    key: widgetKey,
    onPressed: onTap,
    style: FilledButton.styleFrom(
      backgroundColor: tonal ? AquaColors.brandSoft : PondOverviewStyle.primary,
      foregroundColor: tonal ? PondOverviewStyle.primary : Colors.white,
      minimumSize: const Size.fromHeight(50),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tonal ? 0 : 11),
      ),
      textStyle: PondOverviewStyle.text(
        14,
        color: tonal ? PondOverviewStyle.primary : Colors.white,
        weight: FontWeight.w800,
      ),
    ),
    child: Row(
      children: [
        if (icon != null) ...[Icon(icon, size: 22), const SizedBox(width: 10)],
        Expanded(child: Text(title)),
        const SizedBox(width: 10),
        const Icon(Icons.arrow_forward_rounded, size: 20),
      ],
    ),
  );
}

class _ActionRow extends StatelessWidget {
  const _ActionRow(this.title, this.icon, this.onTap, {this.locked = false});
  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final bool locked;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: locked ? '$title, available after stocking' : null,
    child: InkWell(
      key: ValueKey('pond-action-$title'),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 49),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 20, color: PondOverviewStyle.muted),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  title,
                  style: PondOverviewStyle.text(13, weight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                locked
                    ? Icons.lock_outline_rounded
                    : Icons.chevron_right_rounded,
                size: 17,
                color: PondOverviewStyle.muted,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _HarvestSupport extends StatelessWidget {
  const _HarvestSupport({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    key: const ValueKey('pond-overview-harvest'),
    color: PondOverviewStyle.primary,
    borderRadius: BorderRadius.circular(PondOverviewStyle.radius),
    clipBehavior: Clip.antiAlias,
    child: Semantics(
      button: true,
      child: InkWell(
        key: const ValueKey('pond-action-Harvest Support'),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 68),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Harvest Support',
                      style: PondOverviewStyle.text(
                        13,
                        color: Colors.white,
                        weight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Market prices, buyers & harvest help',
                      style: PondOverviewStyle.text(
                        11,
                        color: AquaColors.brandSoft,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              const Icon(
                Icons.arrow_forward_rounded,
                size: 19,
                color: Colors.white,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _InactivePond extends StatelessWidget {
  const _InactivePond({required this.pond, required this.onDailyRecords});
  final PondSummary pond;
  final VoidCallback onDailyRecords;

  void _explain(BuildContext context, String name) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$name is available after stocking.')),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 20),
      Text(
        'Pond Preparation',
        key: const ValueKey('pond-preparation-message'),
        style: PondOverviewStyle.text(14, weight: FontWeight.w800),
      ),
      const SizedBox(height: 10),
      LayoutBuilder(
        builder: (context, constraints) {
          final cost =
              pond.preparationRecordCount == 0 ||
                  pond.preparationCostRupees == null
              ? '—'
              : '₹${NumberFormat('#,##,##0.##', 'en_IN').format(pond.preparationCostRupees)}';
          final label = PondOverviewStyle.text(
            11,
            color: PondOverviewStyle.muted,
          );
          final metrics = [
            _Metric(
              widgetKey: const ValueKey('pond-preparation-records'),
              label: 'Records saved',
              labelStyle: label,
              value: '${pond.preparationRecordCount}',
            ),
            _Metric(
              widgetKey: const ValueKey('pond-preparation-cost'),
              label: 'Recorded cost',
              labelStyle: label,
              value: cost,
            ),
          ];
          var stacked =
              constraints.maxWidth < 300 ||
              MediaQuery.textScalerOf(context).scale(12) > 16;
          if (!stacked) {
            final painter = TextPainter(
              text: TextSpan(
                text: cost,
                style: PondOverviewStyle.text(
                  18,
                  weight: FontWeight.w800,
                  height: 1.35,
                ),
              ),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout();
            stacked = painter.width > (constraints.maxWidth - 22) / 2;
            painter.dispose();
          }
          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [metrics[0], const SizedBox(height: 12), metrics[1]],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: metrics[0]),
                const VerticalDivider(width: 22, color: PondOverviewStyle.line),
                Expanded(child: metrics[1]),
              ],
            ),
          );
        },
      ),
      const SizedBox(height: 20),
      _Panel(
        widgetKey: const ValueKey('pond-overview-manage'),
        child: Column(
          children: [
            SizedBox(
              width: double.infinity,
              child: _PrimaryAction(
                widgetKey: const ValueKey('pond-action-Daily Records'),
                title: 'Daily Records',
                icon: Icons.edit_calendar_outlined,
                onTap: onDailyRecords,
                tonal: true,
              ),
            ),
            const _Rule(),
            _ActionRow(
              'Pond Insights',
              Icons.insights_outlined,
              () => _explain(context, 'Pond Insights'),
              locked: true,
            ),
            const _Rule(),
            _ActionRow(
              'Pond History',
              Icons.history_outlined,
              () => context.push('/farmer/pond/${pond.id}/history'),
            ),
            const _Rule(),
            _ActionRow(
              'Nursery Shifting',
              Icons.move_up_outlined,
              () => _explain(context, 'Nursery Shifting'),
              locked: true,
            ),
            const _Rule(),
            _ActionRow(
              'Harvest',
              Icons.inventory_2_outlined,
              () => _explain(context, 'Harvest'),
              locked: true,
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
    ],
  );
}
