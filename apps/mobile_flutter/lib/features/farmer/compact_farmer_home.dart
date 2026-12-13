import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/domain/farm_overview.dart';
import '../../core/models/models.dart';
import '../../core/widgets/role_nav.dart';
import 'moon_phase_section.dart';
import 'home_contact_footer.dart';

const _homeText = TextStyle(fontFamily: 'Manrope', color: AquaColors.ink);

class CompactFarmerHome extends StatelessWidget {
  const CompactFarmerHome({
    super.key,
    required this.identity,
    required this.totals,
    required this.loading,
    required this.failed,
    required this.onRefresh,
    required this.onRetry,
  });

  final FarmerIdentity? identity;
  final FarmOverviewTotals? totals;
  final bool loading, failed;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark.copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.white,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
    child: Scaffold(
      backgroundColor: AquaColors.background,
      bottomNavigationBar: NavigationBarTheme(
        data: Theme.of(context).navigationBarTheme.copyWith(
          indicatorColor: Colors.transparent,
          labelTextStyle: WidgetStateProperty.resolveWith(
            (states) => _homeText.copyWith(
              fontSize: 11,
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w800
                  : FontWeight.w600,
              color: states.contains(WidgetState.selected)
                  ? AquaColors.brand
                  : AquaColors.muted,
            ),
          ),
        ),
        child: const RoleNav(role: 'farmer', index: 0),
      ),
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final dense = box.maxHeight < 740 && scale <= 1.15;
            final short = box.maxHeight < 700 && scale <= 1.15;
            final compact = box.maxHeight < 650 && scale <= 1.15;
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Column(
                  children: [
                    KeyedSubtree(
                      key: const ValueKey('home-fixed-header'),
                      child: _HomeHeader(identity: identity, short: short),
                    ),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: onRefresh,
                        child: ListView(
                          key: const ValueKey('compact-home-scroll'),
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.zero,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: _CompactOverview(
                                totals: totals,
                                loading: loading,
                                failed: failed,
                                dense: dense,
                                onRetry: onRetry,
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                16,
                                compact
                                    ? 8
                                    : dense
                                    ? 12
                                    : 17,
                                16,
                                0,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (!short) ...[
                                    const _HomeSectionHeading('Farm tools'),
                                    SizedBox(height: dense ? 9 : 10),
                                  ],
                                  _HomeTools(compact: compact),
                                ],
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                16,
                                compact
                                    ? 8
                                    : dense
                                    ? 12
                                    : 16,
                                16,
                                0,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _HomeSectionHeading(
                                    'Harvest Support',
                                    action: 'View',
                                    onAction: () =>
                                        context.push('/farmer/harvest-support'),
                                  ),
                                  SizedBox(height: dense ? 8 : 10),
                                  _CompactHarvestBanner(
                                    dense: dense,
                                    compact: compact,
                                  ),
                                ],
                              ),
                            ),
                            const Padding(
                              padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                              child: MoonPhaseSection(),
                            ),
                            const SizedBox(height: 8),
                            const HomeContactFooter(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({required this.identity, required this.short});
  final FarmerIdentity? identity;
  final bool short;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final greeting = switch (now.hour) {
      < 12 => 'Good morning',
      < 17 => 'Good afternoon',
      _ => 'Good evening',
    };
    final name = identity?.name.trim() ?? '';
    final farm = identity?.farmName ?? 'Your farm';
    return Material(
      color: Colors.white,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 4, 18, short ? 10 : 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.waves_rounded,
                  color: AquaColors.brand,
                  size: 28,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'BlueTrace',
                      style: _homeText.copyWith(
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.7,
                        color: AquaColors.brand,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('home-notifications'),
                  tooltip: 'Notifications',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => context.push('/farmer/notifications'),
                  icon: const Icon(
                    Icons.notifications_none_rounded,
                    size: 22,
                    color: AquaColors.brand,
                  ),
                ),
              ],
            ),
            if (!short) ...[
              const SizedBox(height: 10),
              Text(
                name.isEmpty ? greeting : '$greeting $name',
                style: _homeText.copyWith(
                  fontSize: 21,
                  height: 1.3,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.5,
                ),
              ),
              const SizedBox(height: 5),
            ] else
              const SizedBox(height: 5),
            Row(
              children: [
                const Icon(
                  Icons.water_drop_outlined,
                  size: 15,
                  color: AquaColors.muted,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    farm,
                    style: _homeText.copyWith(
                      fontSize: 13,
                      height: 1.4,
                      color: AquaColors.muted,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  DateFormat('EEE, d MMM').format(now),
                  style: _homeText.copyWith(
                    fontSize: 12,
                    color: AquaColors.muted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactOverview extends StatelessWidget {
  const _CompactOverview({
    required this.totals,
    required this.loading,
    required this.failed,
    required this.dense,
    required this.onRetry,
  });
  final FarmOverviewTotals? totals;
  final bool loading, failed, dense;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final number = NumberFormat('#,##0.0', 'en_IN');
    final feed = NumberFormat('#,##0.#', 'en_IN');
    final currency = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    );
    String amount(double? value, [NumberFormat? format]) => loading
        ? '…'
        : value == null
        ? '—'
        : (format ?? number).format(value);
    final pondCount = totals?.pondCount ?? 0;
    final retained = totals?.hasRetainedEstimates ?? false;
    final valueDetail = totals?.runningValueRupees == null
        ? 'Value unavailable'
        : pondCount > 0 && totals?.above200PondCount == pondCount
        ? 'No eligible ponds'
        : '${totals?.valuedPondCount ?? 0} of $pondCount ponds valued';
    final valueExplanation = totals?.runningValueRupees == null
        ? 'Awaiting count, biomass or price'
        : '${totals?.valuedPondCount ?? 0} of $pondCount running ponds valued. '
              'Only ponds at or below 200 count are included.';
    void explainValue() => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Estimated farm value',
                style: _homeText.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              Text(valueDetail, style: _homeText.copyWith(fontSize: 16)),
              const SizedBox(height: 8),
              Text(
                valueExplanation,
                style: _homeText.copyWith(
                  fontSize: 14,
                  height: 1.5,
                  color: AquaColors.muted,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'The total uses each eligible pond’s estimated biomass and '
                'available reference price. Missing measurements or prices '
                'can leave some ponds unvalued.',
                style: _homeText.copyWith(fontSize: 14, height: 1.5),
              ),
              if (retained) ...[
                const SizedBox(height: 12),
                const Text('Update pond counts to refresh retained estimates.'),
              ],
            ],
          ),
        ),
      ),
    );
    return Material(
      key: const ValueKey('farm-overview-card'),
      color: AquaColors.brand,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: failed ? onRetry : null,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      'Farm overview',
                      style: _homeText.copyWith(
                        color: Colors.white,
                        fontSize: 17,
                        height: 1.4,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Tooltip(
                      message: failed
                          ? 'Could not load farm totals. Tap the overview to retry.'
                          : retained
                          ? 'Includes retained pond estimates. Update pond counts to refresh.'
                          : 'Current running ponds',
                      child: Text(
                        loading
                            ? 'Updating…'
                            : failed
                            ? 'Load failed · Retry'
                            : retained
                            ? '$pondCount ponds · Retained'
                            : '$pondCount running ponds',
                        textAlign: TextAlign.right,
                        style: _homeText.copyWith(
                          color: const Color(0xFFD9EFF3),
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: dense ? 8 : 10),
              LayoutBuilder(
                builder: (context, box) {
                  final scale = MediaQuery.textScalerOf(context).scale(1);
                  final columns = scale > 1.25 ? 1 : 2;
                  final width = (box.maxWidth - (columns - 1) * 9) / columns;
                  final metrics = [
                    _HomeMetric(
                      label: 'Estimated biomass',
                      value: amount(totals?.biomassKg),
                      unit: totals?.biomassKg == null || loading ? '' : ' kg',
                      icon: Icons.waves_rounded,
                      detail: totals?.biomassKg == null
                          ? 'Awaiting pond estimates'
                          : 'All running ponds',
                      dense: dense,
                    ),
                    _HomeMetric(
                      label: 'Total feed',
                      value: amount(totals?.feedKg, feed),
                      unit: totals?.feedKg == null || loading ? '' : ' kg',
                      icon: Icons.grain_outlined,
                      detail: totals?.feedKg == null
                          ? 'Awaiting feed totals'
                          : 'Current running cycles',
                      dense: dense,
                    ),
                    _HomeMetric(
                      label: 'Estimated survival',
                      value: amount(totals?.survivalPercent),
                      unit: totals?.survivalPercent == null || loading
                          ? ''
                          : '%',
                      icon: Icons.shield_outlined,
                      detail: totals?.survivalPercent == null
                          ? 'Awaiting pond estimates'
                          : 'Weighted by available PL',
                      dense: dense,
                    ),
                    _HomeMetric(
                      label: 'Est. farm value',
                      value: amount(totals?.runningValueRupees, currency),
                      icon: Icons.currency_rupee_rounded,
                      detail: valueExplanation,
                      dense: dense,
                      onTap: failed ? onRetry : explainValue,
                    ),
                  ];
                  return Wrap(
                    spacing: 9,
                    runSpacing: 9,
                    children: [
                      for (final metric in metrics)
                        SizedBox(width: width, child: metric),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeMetric extends StatelessWidget {
  const _HomeMetric({
    required this.label,
    required this.value,
    required this.icon,
    required this.detail,
    required this.dense,
    this.unit = '',
    this.onTap,
  });
  final String label, value, unit, detail;
  final IconData icon;
  final bool dense;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: detail,
    child: Material(
      key: ValueKey('home-metric-$label'),
      color: Colors.white,
      borderRadius: BorderRadius.circular(11),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: dense ? 69 : 70),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (MediaQuery.sizeOf(context).width > 340) ...[
                      Icon(icon, color: AquaColors.brand, size: 14),
                      const SizedBox(width: 5),
                    ],
                    Expanded(
                      child: Text(
                        label,
                        style: _homeText.copyWith(
                          fontSize: MediaQuery.sizeOf(context).width <= 360
                              ? 11
                              : 12,
                          height: 1.4,
                          fontWeight: FontWeight.w500,
                          color: AquaColors.muted,
                        ),
                      ),
                    ),
                    if (onTap != null) ...[
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.info_outline_rounded,
                        color: AquaColors.brand,
                        size: 12,
                      ),
                    ],
                  ],
                ),
                SizedBox(height: dense ? 3 : 5),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      text: value,
                      children: [
                        if (unit.isNotEmpty)
                          TextSpan(
                            text: unit,
                            style: _homeText.copyWith(
                              fontSize: 12,
                              color: AquaColors.muted,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0,
                            ),
                          ),
                      ],
                    ),
                    style: _homeText.copyWith(
                      fontSize: 25,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.6,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _HomeSectionHeading extends StatelessWidget {
  const _HomeSectionHeading(this.title, {this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: _homeText.copyWith(
            fontSize: 18,
            height: 1.4,
            fontWeight: FontWeight.w800,
            letterSpacing: -.35,
          ),
        ),
      ),
      if (action != null)
        Semantics(
          button: true,
          label: '$action $title',
          child: InkWell(
            onTap: onAction,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    action!,
                    style: _homeText.copyWith(
                      color: AquaColors.brand,
                      fontSize: 12,
                      height: 1.4,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 5),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    color: AquaColors.brand,
                    size: 15,
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}

class _HomeTools extends StatelessWidget {
  const _HomeTools({required this.compact});
  final bool compact;
  static const _tools = [
    ('Ponds', Icons.waves_rounded, '/farmer/ponds'),
    ('Reports', Icons.summarize_outlined, '/farmer/reports'),
    ('Pond History', Icons.history_outlined, '/farmer/pond-history'),
    ('Today prices', Icons.currency_rupee_rounded, '/farmer/today-prices'),
    ('Hatcheries', Icons.water_drop_outlined, '/farmer/hatcheries'),
    ('Farm Guide', Icons.shield_outlined, '/farmer/events-safety'),
    ('News', Icons.newspaper_outlined, '/farmer/news'),
    ('Calculator', Icons.calculate_outlined, '/farmer/calculator'),
  ];

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('farmer-home-shortcuts'),
    children: [
      for (var row = 0; row < 2; row++) ...[
        if (row > 0) const SizedBox(height: 8),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final tool in _tools.skip(row * 4).take(4))
                Expanded(
                  child: Semantics(
                    button: true,
                    child: InkWell(
                      key: ValueKey('home-tool-${tool.$1}'),
                      onTap: () => context.push(tool.$3),
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Column(
                          children: [
                            Container(
                              width: compact ? 36 : 44,
                              height: compact ? 36 : 44,
                              decoration: BoxDecoration(
                                color: AquaColors.brandSoft,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                tool.$2,
                                size: 23,
                                color: AquaColors.brand,
                              ),
                            ),
                            SizedBox(height: compact ? 5 : 6),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: compact ? 30 : 32,
                              ),
                              child: Text(
                                tool.$1,
                                textAlign: TextAlign.center,
                                style: _homeText.copyWith(
                                  fontSize: 12,
                                  height: 1.33,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    ],
  );
}

class _CompactHarvestBanner extends StatelessWidget {
  const _CompactHarvestBanner({required this.dense, required this.compact});
  final bool dense, compact;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final height =
        (compact
            ? 96.0
            : dense
            ? 100.0
            : 108.0) *
        scale.clamp(1.0, 2.5);
    return Semantics(
      button: true,
      label: 'Explore Harvest Support for harvest pricing and finding a buyer',
      child: Material(
        key: const ValueKey('home-harvest-banner'),
        color: AquaColors.brand,
        borderRadius: BorderRadius.circular(13),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/farmer/harvest-support'),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Best harvest price',
                            style: _homeText.copyWith(
                              color: Colors.white,
                              fontSize: compact ? 17 : 18,
                              height: 1.25,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -.4,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            'Get help finding a buyer.',
                            style: _homeText.copyWith(
                              fontSize: 12,
                              height: 1.4,
                              color: AquaColors.brandSoft,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Explore support',
                                  style: _homeText.copyWith(
                                    color: Colors.white,
                                    fontSize: 12,
                                    height: 1.4,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.arrow_forward_rounded,
                                color: Colors.white,
                                size: 16,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  Image.asset(
                    'assets/images/harvest-support-hero.webp',
                    width: MediaQuery.sizeOf(context).width <= 360 ? 90 : 108,
                    fit: BoxFit.cover,
                    alignment: Alignment.center,
                    excludeFromSemantics: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
