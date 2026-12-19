import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;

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
    required this.insights,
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
  final PondInsightsData? insights;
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
                      insights: insights,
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

class PondStartCycleFooter extends StatelessWidget {
  const PondStartCycleFooter({super.key, required this.onStartCycle});

  final VoidCallback onStartCycle;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: PondOverviewStyle.line)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 584),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('pond-overview-start-cycle'),
                onPressed: onStartCycle,
                style: FilledButton.styleFrom(
                  backgroundColor: AquaColors.brand,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(52),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: PondOverviewStyle.text(
                    14,
                    weight: FontWeight.w800,
                  ),
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 22),
                label: const Text('Start Cycle'),
              ),
            ),
          ),
        ),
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
    final status = active
        ? 'Running'
        : pond.isPreparing
        ? 'Pond Preparation'
        : 'Ready';
    final doc = Container(
      key: const ValueKey('pond-overview-doc-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AquaColors.brandSoft,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        'DOC ${pond.doc}',
        key: const ValueKey('pond-overview-status-doc'),
        style: PondOverviewStyle.text(
          16,
          color: PondOverviewStyle.primary,
          weight: FontWeight.w800,
        ),
      ),
    );
    final name = Text(
      pond.name,
      style: PondOverviewStyle.text(
        24,
        height: 1.2,
        weight: FontWeight.w800,
      ).copyWith(letterSpacing: -.6),
    );
    final facts = [
      (
        'area',
        'Area',
        area == null
            ? 'Not recorded'
            : '$area ${area == '1.00' ? 'acre' : 'acres'}',
      ),
      (
        'stocked-date',
        'Stocked',
        !active || pond.cultureStartDate == null
            ? '—'
            : DateFormat('d MMM yyyy').format(pond.cultureStartDate!),
      ),
      (
        'stocked-pl',
        'PL',
        !active
            ? '—'
            : NumberFormat.decimalPattern(
                'en_IN',
              ).format(pond.purchasedPl + pond.bonusPl),
      ),
      (
        'species',
        'Species',
        !active
            ? '—'
            : pond.species == Species.tiger
            ? 'Tiger'
            : 'Vannamei',
      ),
    ];
    return _Panel(
      widgetKey: const ValueKey('pond-overview-header'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, box) {
                if (MediaQuery.textScalerOf(context).scale(12) > 17 ||
                    box.maxWidth < 220) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      name,
                      if (active) ...[const SizedBox(height: 8), doc],
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: name),
                    if (active) ...[const SizedBox(width: 8), doc],
                  ],
                );
              },
            ),
            const SizedBox(height: 6),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 5,
              children: [
                Text(
                  farmName ??
                      (farmLoading ? 'Loading farm…' : 'Farm unavailable'),
                  style: PondOverviewStyle.text(
                    11,
                    color: PondOverviewStyle.muted,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: active
                            ? AquaColors.success
                            : PondOverviewStyle.muted,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      status,
                      style: PondOverviewStyle.text(
                        10.5,
                        color: active
                            ? AquaColors.success
                            : PondOverviewStyle.muted,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            const _Rule(),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, box) {
                final paired =
                    box.maxWidth >= 240 &&
                    MediaQuery.textScalerOf(context).scale(12) <= 17;
                final width = paired ? (box.maxWidth - 12) / 2 : box.maxWidth;
                return Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    for (final fact in facts)
                      SizedBox(
                        width: width,
                        child: Text.rich(
                          TextSpan(
                            text: '${fact.$2}  ',
                            style: PondOverviewStyle.text(
                              10,
                              color: PondOverviewStyle.muted,
                            ),
                            children: [
                              TextSpan(
                                text: fact.$3,
                                style: PondOverviewStyle.text(
                                  10.5,
                                  weight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          key: ValueKey('pond-header-${fact.$1}'),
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
    required this.insights,
  });
  final PondSummary pond;
  final PondCropFeedBreakdown? cropFeed;
  final PondWeightReading? growth;
  final PondInsightsData? insights;
  final bool cropFeedLoading,
      cropFeedError,
      growthLoading,
      growthError,
      summaryRefreshing;
  final VoidCallback onAddCount;

  @override
  Widget build(BuildContext context) {
    final data = insights;
    final totalFeed = data?.totalFeedKg ?? cropFeed?.totalKg;
    final feedDetail = totalFeed == null && cropFeedError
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
    final weight = growth?.grams;
    final modeled =
        growth?.isEstimate ?? pond.doc < PondCountProtocol.requiredFromDoc;
    final canAddCount =
        !growthLoading && !growthError && weight == null && !modeled;
    final hasBiology =
        weight != null ||
        data?.estimatedBiomassKg != null ||
        data?.estimatedPopulation != null ||
        data?.fcr != null;
    final date = hasBiology
        ? data?.estimateBasisDate ??
              growth?.calculatedOn ??
              data?.calculatedAt?.toLocal()
        : null;
    final detail = summaryRefreshing || cropFeedLoading || growthLoading
        ? 'Updating cycle summary…'
        : growthError
        ? 'Estimates unavailable'
        : !hasBiology
        ? 'Not enough data for estimates'
        : date == null
        ? 'Calculation date unavailable'
        : 'Estimates as of ${DateFormat('d MMM yyyy').format(date)}';
    final fcrDetail = data?.fcrFrozen == true
        ? data?.fcrBasisDate == null
              ? 'Update count for current FCR'
              : 'FCR retained from ${DateFormat('d MMM yyyy').format(data!.fcrBasisDate!)} · Update shrimp count'
        : null;
    return Column(
      key: const ValueKey('pond-overview-metrics'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Current cycle',
          style: PondOverviewStyle.text(14, weight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        _OverviewMetricsGrid(
          items: [
            _OverviewMetricData(
              'total-feed',
              'Total Feed',
              totalFeed == null
                  ? '—'
                  : NumberFormat('#,##,##0.#', 'en_IN').format(totalFeed),
              unit: totalFeed == null ? null : 'kg',
            ),
            _OverviewMetricData(
              'today-feed',
              'Today Feed',
              NumberFormat('#,##,##0.#', 'en_IN').format(pond.todayFeedKg),
              unit: 'kg',
            ),
            _OverviewMetricData(
              'fcr',
              'Est FCR',
              data?.fcr?.toStringAsFixed(2) ?? '—',
            ),
            _OverviewMetricData(
              'biomass',
              'Est Biomass',
              data?.estimatedBiomassKg == null
                  ? '—'
                  : NumberFormat(
                      '#,##,##0.#',
                      'en_IN',
                    ).format(data!.estimatedBiomassKg),
              unit: data?.estimatedBiomassKg == null ? null : 'kg',
            ),
            _OverviewMetricData(
              'weight',
              'Shrimp Count',
              weight == null
                  ? '—'
                  : NumberFormat.decimalPattern(
                      'en_IN',
                    ).format((1000 / weight).round()),
              unit: weight == null ? null : 'Count',
              secondary: weight == null
                  ? null
                  : '${NumberFormat('0.##').format(weight)}g',
              emphasis: true,
            ),
            _OverviewMetricData(
              'survival',
              'Est Survival',
              data?.estimatedPopulation == null
                  ? '—'
                  : NumberFormat.decimalPattern(
                      'en_IN',
                    ).format(data!.estimatedPopulation),
              secondary:
                  data?.estimatedPopulation == null ||
                      data?.estimatedSurvivalPercent == null
                  ? null
                  : '${data!.estimatedSurvivalPercent!.toStringAsFixed(1)}%',
            ),
          ],
        ),
        if (feedDetail != null) ...[
          const SizedBox(height: 8),
          Text(
            feedDetail,
            style: PondOverviewStyle.text(11, color: PondOverviewStyle.muted),
          ),
        ],
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              !hasBiology || growthError
                  ? Icons.info_outline_rounded
                  : Icons.schedule_rounded,
              size: 13,
              color: PondOverviewStyle.muted,
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                detail,
                key: const ValueKey('pond-overview-estimate-date'),
                style: PondOverviewStyle.text(
                  11,
                  color: PondOverviewStyle.muted,
                ),
              ),
            ),
          ],
        ),
        if (fcrDetail != null) ...[
          const SizedBox(height: 4),
          Text(
            fcrDetail,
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

class _OverviewMetricData {
  const _OverviewMetricData(
    this.key,
    this.label,
    this.value, {
    this.unit,
    this.secondary,
    this.emphasis = false,
  });
  final String key, label, value;
  final String? unit, secondary;
  final bool emphasis;
}

abstract final class _CycleMetricColours {
  static const feedSurface = Color(0xFFEEF3F8);
  static const stockSurface = Color(0xFFE8F3EF);
  static const feedBorder = Color(0xFFC2D1DF);
  static const stockBorder = Color(0xFFBAD6CB);
  static const ink = Color(0xFF183B40);
  static const label = Color(0xFF405C60);
  static const accent = Color(0xFF0A625D);
}

class _OverviewMetricsGrid extends StatelessWidget {
  const _OverviewMetricsGrid({required this.items});
  final List<_OverviewMetricData> items;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scaler = MediaQuery.textScalerOf(context);
      // Shared widths and text slots keep all six outlined tiles aligned.
      const horizontalPadding = 8.0;
      final fontSize = box.maxWidth < 310 ? 16.0 : 19.0;
      final columnWidth = (box.maxWidth - 16) / 3 - horizontalPadding * 2;
      final labelStyle = PondOverviewStyle.text(
        11,
        color: _CycleMetricColours.label,
        weight: FontWeight.w600,
        height: 1.4,
      ).copyWith(letterSpacing: 0);
      var labelHeight = 0.0;
      for (var i = 0; i < items.length; i++) {
        final label = TextPainter(
          text: TextSpan(text: items[i].label, style: labelStyle),
          textDirection: Directionality.of(context),
          textScaler: scaler,
        )..layout(maxWidth: columnWidth);
        if (label.height > labelHeight) labelHeight = label.height;
        label.dispose();
      }
      // Keep the approved three columns for every pond. Long values adapt
      // inside their own tile; all tiles retain shared label and value slots.
      final layouts = [
        for (final item in items)
          _metricValueLayout(
            item,
            fontSize,
            columnWidth,
            scaler,
            Directionality.of(context),
          ),
      ];
      var valueHeight =
          scaler.scale(fontSize) * 1.3 + scaler.scale(10) * 1.4 + 4;
      for (final layout in layouts) {
        if (layout.height > valueHeight) valueHeight = layout.height;
      }
      Widget metric(int i) => Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: horizontalPadding,
          vertical: 12,
        ),
        child: Column(
          key: ValueKey('pond-overview-${items[i].key}'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              key: ValueKey('pond-overview-${items[i].key}-label'),
              height: labelHeight,
              child: Text(items[i].label, style: labelStyle),
            ),
            const SizedBox(height: 6),
            SizedBox(
              key: ValueKey('pond-overview-${items[i].key}-value'),
              height: valueHeight,
              child: _OverviewMetricValue(layout: layouts[i]),
            ),
          ],
        ),
      );
      Widget tile(int i) => DecoratedBox(
        key: ValueKey('pond-overview-${items[i].key}-tile'),
        decoration: BoxDecoration(
          color: i < 3
              ? _CycleMetricColours.feedSurface
              : _CycleMetricColours.stockSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: i < 3
                ? _CycleMetricColours.feedBorder
                : _CycleMetricColours.stockBorder,
          ),
        ),
        child: metric(i),
      );
      Widget row(int start) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = start; i < start + 3; i++) ...[
              if (i > start) const SizedBox(width: 8),
              Expanded(child: tile(i)),
            ],
          ],
        ),
      );
      return Column(children: [row(0), const SizedBox(height: 8), row(3)]);
    },
  );
}

TextSpan _valueSpan(
  _OverviewMetricData item,
  double size, {
  bool includeUnit = true,
}) => TextSpan(
  text: item.value,
  style: PondOverviewStyle.text(
    size,
    color: item.emphasis ? _CycleMetricColours.accent : _CycleMetricColours.ink,
    height: 1.3,
    weight: FontWeight.w800,
  ).copyWith(letterSpacing: 0),
  children: [
    if (includeUnit && item.unit != null)
      TextSpan(
        text: ' ${item.unit}',
        style: PondOverviewStyle.text(
          10.5,
          color: item.emphasis
              ? _CycleMetricColours.accent
              : _CycleMetricColours.label,
          weight: FontWeight.w600,
        ).copyWith(letterSpacing: 0),
      ),
  ],
);

typedef _MetricValueLayout = ({
  TextSpan primary,
  String? support,
  TextStyle supportStyle,
  bool scaleDown,
  double primaryHeight,
  double height,
});

final _metricSupportStyle = PondOverviewStyle.text(
  10,
  height: 1.4,
  color: _CycleMetricColours.label,
).copyWith(letterSpacing: 0);

_MetricValueLayout _metricValueLayout(
  _OverviewMetricData item,
  double fontSize,
  double width,
  TextScaler scaler,
  TextDirection direction,
) {
  (double, double) measure(InlineSpan span, {double? maxWidth}) {
    final painter = TextPainter(
      text: span,
      textDirection: direction,
      textScaler: scaler,
    )..layout(maxWidth: maxWidth ?? double.infinity);
    final size = (painter.width, painter.height);
    painter.dispose();
    return size;
  }

  final supportStyle = _metricSupportStyle.copyWith(
    color: item.emphasis
        ? _CycleMetricColours.accent
        : _CycleMetricColours.label,
  );
  var primary = _valueSpan(item, fontSize);
  var support = item.secondary;
  var size = measure(primary);
  if (size.$1 > width) {
    // Keep every digit visible. Put units with the supporting value first,
    // then scale only an oversized number within this tile if necessary.
    primary = _valueSpan(item, fontSize, includeUnit: false);
    support = [
      if (item.unit != null) item.unit!,
      if (item.secondary != null) item.secondary!,
    ].join(' | ');
    if (support.isEmpty) support = null;
    size = measure(primary);
  } else if (support != null) {
    final pair = TextSpan(
      children: [
        primary,
        TextSpan(
          text: ' | ',
          style: PondOverviewStyle.text(
            9,
            color: _CycleMetricColours.label,
          ).copyWith(letterSpacing: 0),
        ),
        TextSpan(text: support, style: supportStyle),
      ],
    );
    final pairSize = measure(pair);
    if (pairSize.$1 <= width) {
      primary = pair;
      size = pairSize;
      support = null;
    }
  }
  final supportHeight = support == null
      ? 0.0
      : measure(
              TextSpan(text: support, style: supportStyle),
              maxWidth: width,
            ).$2 +
            3;
  return (
    primary: primary,
    support: support,
    supportStyle: supportStyle,
    scaleDown: size.$1 > width,
    primaryHeight: size.$2,
    height: size.$2 + supportHeight,
  );
}

class _OverviewMetricValue extends StatelessWidget {
  const _OverviewMetricValue({required this.layout});
  final _MetricValueLayout layout;

  @override
  Widget build(BuildContext context) {
    final primary = layout.scaleDown
        ? SizedBox(
            width: double.infinity,
            height: layout.primaryHeight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topLeft,
              child: Text.rich(layout.primary, maxLines: 1),
            ),
          )
        : Text.rich(layout.primary);
    if (layout.support == null) return primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        primary,
        const SizedBox(height: 3),
        Text(layout.support!, style: layout.supportStyle),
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
  });
  final Key widgetKey;
  final String label, value;
  final TextStyle labelStyle;
  @override
  Widget build(BuildContext context) => Column(
    key: widgetKey,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: labelStyle),
      const SizedBox(height: 5),
      Text.rich(
        TextSpan(text: value),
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
