import 'dart:async';

import 'harvest_contact.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/theme.dart';
import '../../core/config/app_config.dart';
import '../../core/data/app_repository.dart';
import '../../core/data/seed_repository.dart';
import '../../core/domain/calculations.dart';
import '../../core/domain/count_protocol.dart';
import '../../core/domain/growth_benchmark.dart';
import '../../core/domain/pond_boundary.dart';
import '../../core/models/models.dart';
import '../../core/offline/local_command_queue.dart';
import '../../core/offline/sync_coordinator.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/role_nav.dart';
import 'pond_boundary_screen.dart';

final pondsProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).farmerPonds(),
);
final activityProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).activity(),
);
final buyersProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).buyers(),
);
final hatcheriesProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).hatcheries(),
);
final farmerDealsProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).farmerDeals(),
);
final seedAgreementsProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).seedAgreements(),
);
final feedProductsProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(appRepositoryProvider).feedProducts(),
);
final applicationCatalogProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(appRepositoryProvider).applicationCatalog(),
);
final farmerHarvestsProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).harvests(),
);
final pondInsightsProvider = FutureProvider.family<PondInsightsData, String>(
  (ref, pondId) => ref.watch(appRepositoryProvider).pondInsights(pondId),
);
final farmerIdentityProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).farmerIdentity(),
);
final pondHistoryProvider = FutureProvider.family<PondHistory, String>(
  (ref, pondId) => ref.watch(appRepositoryProvider).pondHistory(pondId),
);
final growthBenchmarkProvider =
    FutureProvider.family<GrowthBenchmark?, Species>(
      (ref, species) =>
          ref.watch(appRepositoryProvider).activeGrowthBenchmark(species),
    );

class FarmerHomeScreen extends ConsumerWidget {
  const FarmerHomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ponds = ref.watch(pondsProvider);
    final identity = ref.watch(farmerIdentityProvider);
    final greeting = _greetingFor(DateTime.now());
    return AquaPage(
      title: identity.when(
        data: (farmer) => '$greeting ${farmer.name}',
        loading: () => greeting,
        error: (_, _) => '$greeting Farmer',
      ),
      eyebrow: identity.when(
        data: (farmer) => farmer.farmName,
        loading: () => 'Your farm',
        error: (_, _) => 'Your farm',
      ),
      bottomNavigationBar: const RoleNav(role: 'farmer', index: 0),
      actions: [
        IconButton(
          onPressed: () => context.push('/farmer/add-pond'),
          icon: const Icon(Icons.add_circle_outline),
          tooltip: 'Add pond',
        ),
      ],
      child: RefreshIndicator(
        onRefresh: () => ref.refresh(pondsProvider.future),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            _FarmerPromoCarousel(
              onHarvestTap: () => context.push('/farmer/harvest-support'),
              onSeedGuaranteeTap: () => context.push('/farmer/seed-purchases'),
            ),
            const SizedBox(height: 12),
            ponds.when(
              data: (items) => _FarmHero(ponds: items),
              loading: () => const _FarmHero(ponds: []),
              error: (_, _) => const _FarmHero(ponds: []),
            ),
            ponds.when(
              data: (items) {
                final attention = items
                    .where(
                      (pond) => PondCountProtocol.needsAttention(pond.status),
                    )
                    .toList();
                if (attention.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: AttentionCard(
                    title:
                        '${attention.length} pond${attention.length == 1 ? ' needs' : 's need'} attention',
                    detail: attention
                        .take(2)
                        .map((pond) => '${pond.name}: ${_statusLabel(pond)}')
                        .join(' · '),
                    onTap: () => context.go('/farmer/activity'),
                  ),
                );
              },
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
            ),
            SectionTitle(
              'Your ponds',
              action: TextButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.tune, size: 18),
                label: const Text('Filter'),
              ),
            ),
            ponds.when(
              data: (items) => Column(
                children: [
                  if (items.isEmpty)
                    EmptyState(
                      title: 'No ponds yet',
                      detail:
                          'Your farm is ready. Create your first pond to start tracking it.',
                      action: FilledButton.icon(
                        onPressed: () => context.push('/farmer/add-pond'),
                        icon: const Icon(Icons.add),
                        label: const Text('Create pond'),
                      ),
                    ),
                  for (final p in items) ...[
                    _PondCard(p),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
              loading: () => const _PondSkeletons(),
              error: (e, _) => EmptyState(
                title: 'Could not load ponds',
                detail: 'Check your connection and try again.',
                action: FilledButton(
                  onPressed: () => ref.invalidate(pondsProvider),
                  child: const Text('Retry'),
                ),
              ),
            ),
            const SectionTitle('Quick tools'),
            Row(
              children: [
                Expanded(
                  child: _QuickAction(
                    icon: Icons.add,
                    title: 'Add pond',
                    onTap: () => context.push('/farmer/add-pond'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _QuickAction(
                    icon: Icons.calculate_outlined,
                    title: 'Calculator',
                    onTap: () => context.go('/farmer/calculator'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _QuickAction(
                    icon: Icons.storefront_outlined,
                    title: 'Harvest help',
                    onTap: () => context.go('/farmer/market'),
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

String _greetingFor(DateTime time) => switch (time.hour) {
  < 12 => 'Good morning',
  < 17 => 'Good afternoon',
  _ => 'Good evening',
};

class _FarmerPromoCarousel extends StatefulWidget {
  const _FarmerPromoCarousel({
    required this.onHarvestTap,
    required this.onSeedGuaranteeTap,
  });

  final VoidCallback onHarvestTap;
  final VoidCallback onSeedGuaranteeTap;

  @override
  State<_FarmerPromoCarousel> createState() => _FarmerPromoCarouselState();
}

class _FarmerPromoCarouselState extends State<_FarmerPromoCarousel> {
  final controller = PageController();
  Timer? timer;
  int page = 0;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || !controller.hasClients) return;
      controller.animateToPage(
        page == 0 ? 1 : 0,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SizedBox(
        height: 166,
        child: PageView(
          controller: controller,
          onPageChanged: (value) => setState(() => page = value),
          children: [
            _HarvestPriceBanner(onTap: widget.onHarvestTap),
            _SeedGuaranteeBanner(onTap: widget.onSeedGuaranteeTap),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Semantics(
        label: 'Promotion ${page + 1} of 2',
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(
            2,
            (index) => AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: index == page ? 18 : 7,
              height: 7,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: index == page ? AquaColors.brand : AquaColors.line,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

class _HarvestPriceBanner extends StatelessWidget {
  const _HarvestPriceBanner({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Get help with the best harvest price',
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          height: 166,
          decoration: BoxDecoration(
            color: AquaColors.mist,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AquaColors.line, width: 1.2),
            boxShadow: const [
              BoxShadow(
                color: AquaColors.shadow,
                blurRadius: 12,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(23),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  'assets/images/harvest-price-banner.png',
                  fit: BoxFit.cover,
                  alignment: Alignment.centerRight,
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        Color(0xFFF8FCF9),
                        Color(0xEEF8FCF9),
                        Color(0x6AF8FCF9),
                        Color(0x00F8FCF9),
                      ],
                      stops: [0, .42, .70, 1],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 18, 16, 15),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 230),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const EyebrowWhite('Harvest support'),
                        const SizedBox(height: 4),
                        Text(
                          'Best Harvest\nPrice',
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                color: AquaColors.ink,
                                fontWeight: FontWeight.w900,
                                height: .96,
                              ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Reach us for the best market price for your harvest.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AquaColors.brandStrong,
                            fontSize: 11,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Call us now',
                              style: TextStyle(
                                color: AquaColors.brandStrong,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(width: 4),
                            Icon(
                              Icons.arrow_forward_rounded,
                              color: AquaColors.brand,
                              size: 17,
                            ),
                          ],
                        ),
                      ],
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

class _SeedGuaranteeBanner extends StatelessWidget {
  const _SeedGuaranteeBanner({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Learn about the 40-day seed guarantee for verified hatchery PL',
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          decoration: BoxDecoration(
            color: const Color(0xFF07579B),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFF70B9DD), width: 1.2),
            boxShadow: const [
              BoxShadow(
                color: AquaColors.shadow,
                blurRadius: 12,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(23),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  'assets/images/seed-guarantee-banner.png',
                  fit: BoxFit.cover,
                  alignment: Alignment.centerRight,
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        Color(0xF2063D78),
                        Color(0xE6064A87),
                        Color(0x82075191),
                        Color(0x00075191),
                      ],
                      stops: [0, .45, .72, 1],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 16, 14),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 235),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'VERIFIED HATCHERY PL',
                          style: TextStyle(
                            color: Color(0xFFD7F2FF),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: .7,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '40-Day Seed\nGuarantee',
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                height: .96,
                              ),
                        ),
                        const SizedBox(height: 5),
                        const Text(
                          'Replacement support for eligible PL loss within 40 days. Terms apply.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Color(0xFFE4F6FF),
                            fontSize: 10.5,
                            height: 1.18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'View my PL purchases',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(width: 4),
                            Icon(
                              Icons.arrow_forward_rounded,
                              color: Color(0xFFD7F2FF),
                              size: 17,
                            ),
                          ],
                        ),
                      ],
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

String _statusLabel(PondSummary pond) => switch (pond.status) {
  DataStatus.unstocked => 'ready for stocking',
  DataStatus.countNotDue => 'building daily records',
  DataStatus.countOptional => 'count is optional until DOC 45',
  DataStatus.stale => 'count is stale',
  DataStatus.missing => 'count is missing',
  DataStatus.warning =>
    pond.todayFeedKg <= 0 ? 'feed is missing' : 'check records',
  DataStatus.good => 'data current',
};

class _FarmHero extends StatelessWidget {
  const _FarmHero({required this.ponds});
  final List<PondSummary> ponds;

  @override
  Widget build(BuildContext context) {
    final feed = ponds.fold<double>(0, (sum, pond) => sum + pond.todayFeedKg);
    final updated = ponds.where((pond) => pond.todayFeedKg > 0).length;
    final attention = ponds
        .where((pond) => PondCountProtocol.needsAttention(pond.status))
        .length;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AquaColors.brandSoft, AquaColors.mist],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AquaColors.line, width: 1.25),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EyebrowWhite('Farm overview'),
          const SizedBox(height: 5),
          Text(
            '${ponds.length} active pond${ponds.length == 1 ? '' : 's'}',
            style: Theme.of(
              context,
            ).textTheme.headlineMedium?.copyWith(color: AquaColors.ink),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _HeroMetric(
                'Feed today',
                '${feed.toStringAsFixed(1)} kg',
                '$updated of ${ponds.length} updated',
              ),
              const SizedBox(width: 10),
              _HeroMetric('Needs attention', '$attention', 'Count / feed'),
            ],
          ),
        ],
      ),
    );
  }
}

class EyebrowWhite extends StatelessWidget {
  const EyebrowWhite(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: const TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w800,
      letterSpacing: .6,
      color: AquaColors.muted,
    ),
  );
}

class _HeroMetric extends StatelessWidget {
  const _HeroMetric(this.label, this.value, this.detail);
  final String label, value, detail;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AquaColors.surface.withValues(alpha: .75),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: AquaColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: AquaColors.muted, fontSize: 11),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              color: AquaColors.ink,
              fontSize: 21,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            detail,
            style: const TextStyle(color: AquaColors.muted, fontSize: 11),
          ),
        ],
      ),
    ),
  );
}

class _PondCard extends StatelessWidget {
  const _PondCard(this.p);
  final PondSummary p;
  @override
  Widget build(BuildContext context) {
    final needsAttention = PondCountProtocol.needsAttention(p.status);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: AquaColors.inputLine, width: 1.4),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Eyebrow(
                        p.doc == 0
                            ? 'Ready for stocking'
                            : '${p.species == Species.tiger ? 'Tiger' : 'Vannamei'} · DOC ${p.doc}',
                      ),
                      Text(
                        p.name,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(switch (p.status) {
                        DataStatus.unstocked => 'Add seed to start the crop',
                        DataStatus.countNotDue => 'Daily records ready',
                        DataStatus.countOptional =>
                          p.latestCount == null
                              ? 'Count is optional until DOC ${PondCountProtocol.requiredFromDoc}'
                              : 'Count update remains optional until DOC ${PondCountProtocol.requiredFromDoc}',
                        DataStatus.stale => 'Count ${p.countAgeDays} days old',
                        DataStatus.missing => 'No count recorded yet',
                        _ => 'Updated today',
                      }, style: Theme.of(context).textTheme.bodyMedium),
                    ],
                  ),
                ),
                if (p.status != DataStatus.countNotDue)
                  StatusChip(
                    switch (p.status) {
                      DataStatus.unstocked => 'Ready to stock',
                      DataStatus.countNotDue => '',
                      DataStatus.countOptional => 'Count optional',
                      DataStatus.stale => 'Count due',
                      DataStatus.missing => 'Count missing',
                      DataStatus.warning => 'Check records',
                      DataStatus.good => 'Data current',
                    },
                    tone: needsAttention
                        ? 'warning'
                        : p.status == DataStatus.good
                        ? 'success'
                        : 'neutral',
                    icon: needsAttention
                        ? Icons.warning_amber
                        : p.status == DataStatus.unstocked
                        ? Icons.water_outlined
                        : Icons.schedule_outlined,
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _MiniMetric(
                    'Today feed',
                    p.todayFeedKg > 0
                        ? '${p.todayFeedKg.toStringAsFixed(1)} kg'
                        : '— kg',
                  ),
                ),
                Expanded(
                  child: _MiniMetric(
                    'Latest count',
                    p.latestCount?.toStringAsFixed(0) ??
                        switch (p.status) {
                          DataStatus.unstocked || DataStatus.countNotDue => '—',
                          DataStatus.countOptional => 'Optional',
                          _ => 'Missing',
                        },
                  ),
                ),
                Expanded(
                  child: _MiniMetric(
                    'Biomass',
                    p.estimatedBiomassKg == null
                        ? '—'
                        : '${(p.estimatedBiomassKg! / 1000).toStringAsFixed(1)} t est.',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (p.status == DataStatus.unstocked)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => context.push('/farmer/pond/${p.id}/seed'),
                  icon: const Icon(Icons.egg_alt_outlined),
                  label: const Text('Stock pond'),
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () =>
                          context.push('/farmer/pond/${p.id}/records'),
                      child: Text(
                        needsAttention ? 'Update records' : '+ Add feed',
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => context.push('/farmer/pond/${p.id}'),
                      child: const Text('Open pond'),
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

class _MiniMetric extends StatelessWidget {
  const _MiniMetric(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(right: 4),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    decoration: BoxDecoration(
      color: AquaColors.mist,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AquaColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: AquaColors.muted),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: AquaColors.ink,
          ),
        ),
      ],
    ),
  );
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.title,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
        child: Column(
          children: [
            Icon(icon, color: AquaColors.brand),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PondSkeletons extends StatelessWidget {
  const _PondSkeletons();
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (int i = 0; i < 3; i++)
        Container(
          height: 180,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AquaColors.line),
          ),
        ),
    ],
  );
}

class PondDetailScreen extends ConsumerWidget {
  const PondDetailScreen({super.key, required this.pondId});
  final String pondId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ponds = ref.watch(pondsProvider);
    final pond = ponds.asData?.value
        .where((item) => item.id == pondId)
        .firstOrNull;
    final title = pond?.name ?? 'Pond';
    final eyebrow = pond == null
        ? 'Loading pond details'
        : pond.doc == 0
        ? 'Ready for stocking'
        : '${pond.species == Species.tiger ? 'Tiger' : 'Vannamei'} · DOC ${pond.doc}';
    return AquaPage(
      title: title,
      eyebrow: eyebrow,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (ponds.hasError)
            EmptyState(
              title: 'Pond details unavailable',
              detail: 'Check your connection and try again.',
              action: FilledButton(
                onPressed: () => ref.invalidate(pondsProvider),
                child: const Text('Retry'),
              ),
            )
          else if (pond == null)
            const Center(child: CircularProgressIndicator())
          else if (pond.status == DataStatus.unstocked)
            EmptyState(
              title: 'Stock this pond first',
              detail:
                  'Add the PL quantity, source and stocking date before recording daily feed or pond applications.',
              action: FilledButton.icon(
                onPressed: () => context.push('/farmer/pond/$pondId/seed'),
                icon: const Icon(Icons.egg_alt_outlined),
                label: const Text('Stock pond'),
              ),
            )
          else ...[
            if (pond.doc >= PondCalculations.insightsStartDoc) ...[
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AquaColors.brandSoft, AquaColors.mist],
                  ),
                  border: Border.all(color: AquaColors.line, width: 1.25),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const EyebrowWhite('Estimated biomass'),
                    Text(
                      pond.estimatedBiomassKg == null
                          ? '—'
                          : '${(pond.estimatedBiomassKg! / 1000).toStringAsFixed(2)} tonnes',
                      style: const TextStyle(
                        color: AquaColors.ink,
                        fontSize: 29,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      pond.estimatedBiomassKg == null
                          ? 'Waiting for enough feed and size data'
                          : 'Estimated from recent feed, shrimp size and the approved species rule',
                      style: const TextStyle(color: AquaColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            Card(
              child: Column(
                children: [
                  _PondMenu(
                    icon: Icons.edit_note,
                    title: 'Daily records',
                    detail: 'Record feed, pond applications and shrimp count',
                    onTap: () => context.push('/farmer/pond/$pondId/records'),
                  ),
                  _PondMenu(
                    icon: Icons.egg_alt_outlined,
                    title: 'Pond stocking',
                    detail: pond.doc == 0
                        ? 'Stock from a purchase or another supplier'
                        : '${NumberFormat.decimalPattern('en_IN').format(pond.purchasedPl + pond.bonusPl)} PL · view source breakdown',
                    onTap: () => context.push('/farmer/pond/$pondId/seed'),
                  ),
                  _PondMenu(
                    icon: Icons.map_outlined,
                    title: 'Pond boundary',
                    detail: pond.boundary == null
                        ? 'No mapped boundary for this existing pond'
                        : '${((pond.areaSquareMeters ?? pond.boundary!.areaSquareMeters) / PondBoundary.squareMetersPerAcre).toStringAsFixed(2)} acres · ${pond.boundary!.points.length} corners',
                    onTap: () {
                      if (pond.boundary == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'This pond was created before boundary mapping was available.',
                            ),
                          ),
                        );
                        return;
                      }
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PondBoundaryScreen(
                            initialBoundary: pond.boundary,
                            pondName: pond.name,
                            readOnly: true,
                            savedAreaSquareMeters: pond.areaSquareMeters,
                          ),
                        ),
                      );
                    },
                  ),
                  if (pond.doc >= PondCalculations.insightsStartDoc)
                    _PondMenu(
                      icon: Icons.insights_outlined,
                      title: 'Pond insights',
                      detail: 'Feed-based biomass and crop estimates',
                      onTap: () =>
                          context.push('/farmer/pond/$pondId/insights'),
                    ),
                  _PondMenu(
                    icon: Icons.handshake_outlined,
                    title: 'Harvest',
                    detail: 'Contact BlueTrace for harvest support',
                    onTap: () => context.push('/farmer/harvest-support'),
                  ),
                  _PondMenu(
                    icon: Icons.history,
                    title: 'Pond history',
                    detail: 'Daily logs, feed table and shrimp growth',
                    onTap: () => context.push('/farmer/pond/$pondId/history'),
                    last: true,
                  ),
                ],
              ),
            ),
            const SectionTitle('Today'),
            Row(
              children: [
                Expanded(
                  child: MetricCard(
                    label: 'Feed',
                    value: pond.todayFeedKg > 0
                        ? '${pond.todayFeedKg.toStringAsFixed(1)} kg'
                        : '— kg',
                    detail: pond.todayFeedKg > 0
                        ? 'Recorded today'
                        : 'No feed yet',
                  ),
                ),
                if (pond.doc >= PondCountProtocol.optionalFromDoc) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: MetricCard(
                      label: 'Latest count',
                      value: pond.latestCount?.toStringAsFixed(0) ?? '—',
                      detail: pond.countAgeDays == null
                          ? pond.doc < PondCountProtocol.requiredFromDoc
                                ? 'Optional until DOC ${PondCountProtocol.requiredFromDoc}'
                                : 'No sample recorded'
                          : '${pond.countAgeDays} days ago',
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            const Row(
              children: [
                Expanded(
                  child: MetricCard(
                    label: 'Applications',
                    value: 'Daily record',
                    detail: 'Open to add or review',
                  ),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: MetricCard(
                    label: 'Sync',
                    value: 'Synced',
                    detail: 'All records current',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _PondGrowthSummary(pond: pond),
          ],
        ],
      ),
    );
  }
}

class _PondMenu extends StatelessWidget {
  const _PondMenu({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
    this.last = false,
  });
  final IconData icon;
  final String title, detail;
  final VoidCallback onTap;
  final bool last;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border(
          bottom: last
              ? BorderSide.none
              : const BorderSide(color: AquaColors.line),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AquaColors.brandSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: AquaColors.brand),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                Text(detail, style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          ),
          const Icon(Icons.chevron_right),
        ],
      ),
    ),
  );
}

class _PondGrowthSummary extends ConsumerWidget {
  const _PondGrowthSummary({required this.pond});
  final PondSummary pond;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (pond.doc <= 0) return const SizedBox.shrink();
    final benchmark = ref.watch(growthBenchmarkProvider(pond.species));
    return benchmark.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (curve) {
        final expectedToday = curve?.expectedAbw(pond.doc);
        if (curve == null || expectedToday == null) {
          return const SizedBox.shrink();
        }
        final sampleDoc = pond.latestCount == null
            ? pond.doc
            : pond.doc - (pond.countAgeDays ?? 0);
        final expectedSample = curve.expectedAbw(sampleDoc) ?? expectedToday;
        final assessment = pond.latestCount == null
            ? null
            : assessGrowth(
                pondAbwG: 1000 / pond.latestCount!,
                expectedAbwG: expectedSample,
              );
        return Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Growth',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      StatusChip('DOC ${pond.doc}'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (assessment == null) ...[
                    _HistoryLine(
                      label: 'Expected ABW',
                      value: '${expectedToday.toStringAsFixed(2)} g',
                      prominent: true,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      pond.doc < 31
                          ? 'Growth benchmark for ${pond.species == Species.tiger ? 'Tiger shrimp' : 'Vannamei'}.'
                          : 'Add a shrimp count to compare your pond with the benchmark.',
                      style: const TextStyle(color: AquaColors.muted),
                    ),
                  ] else ...[
                    Row(
                      children: [
                        Expanded(
                          child: _GrowthMetric(
                            'Pond ABW',
                            '${assessment.pondAbwG.toStringAsFixed(2)} g',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _GrowthMetric(
                            'Expected ABW',
                            '${assessment.expectedAbwG.toStringAsFixed(2)} g',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(
                          _growthIcon(assessment.status),
                          color: _growthColor(assessment.status),
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${assessment.status.label} · ${(assessment.performancePercent - 100).abs().toStringAsFixed(1)}% ${assessment.performancePercent >= 100 ? 'above' : 'below'} expected',
                          style: TextStyle(
                            color: _growthColor(assessment.status),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (assessment == null && pond.doc >= 31)
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                context.push('/farmer/pond/${pond.id}/records'),
                            child: const Text('Add count'),
                          ),
                        ),
                      if (assessment == null && pond.doc >= 31)
                        const SizedBox(width: 10),
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () =>
                              context.push('/farmer/pond/${pond.id}/history'),
                          icon: const Icon(
                            Icons.arrow_forward_rounded,
                            size: 17,
                          ),
                          label: const Text('View growth'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class DailyRecordsScreen extends ConsumerStatefulWidget {
  const DailyRecordsScreen({super.key, required this.pondId});
  final String pondId;
  @override
  ConsumerState<DailyRecordsScreen> createState() => _DailyRecordsScreenState();
}

class _DailyRecordsScreenState extends ConsumerState<DailyRecordsScreen>
    with WidgetsBindingObserver {
  final sessions = <double>[0, 0, 0, 0];
  final sessionNumbers = <int>[1, 2, 3, 4];
  late final List<TextEditingController> controllers;
  late DateTime recordDate;
  final savedSessions = <int>{};
  final lockedSessions = <int>{};
  bool saving = false;
  bool offline = false;
  String? selectedProductId;

  @override
  void initState() {
    super.initState();
    recordDate = DateUtils.dateOnly(DateTime.now());
    WidgetsBinding.instance.addObserver(this);
    controllers = List.generate(4, (_) => TextEditingController());
    Future.microtask(_retryPending);
    Future.microtask(_loadFeed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final controller in controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _startFreshDayIfNeeded();
  }

  void _startFreshDayIfNeeded() {
    final today = DateUtils.dateOnly(DateTime.now());
    if (DateUtils.isSameDay(today, recordDate)) return;
    setState(() {
      recordDate = today;
      while (sessionNumbers.length > 4) {
        sessionNumbers.removeLast();
        sessions.removeLast();
        controllers.removeLast().dispose();
      }
      for (var index = 0; index < 4; index++) {
        sessions[index] = 0;
        controllers[index].clear();
      }
      savedSessions.clear();
      lockedSessions.clear();
      offline = false;
    });
    _loadFeed();
  }

  void _addSlot({int? number}) {
    sessionNumbers.add(number ?? sessionNumbers.last + 1);
    sessions.add(0);
    controllers.add(TextEditingController());
  }

  Future<void> _loadFeed() async {
    final day = recordDate;
    try {
      final saved = await ref
          .read(appRepositoryProvider)
          .dailyFeedSessions(widget.pondId, day);
      if (!mounted || !DateUtils.isSameDay(day, recordDate) || saved.isEmpty) {
        return;
      }
      final largestSession = saved.keys.reduce(
        (left, right) => left > right ? left : right,
      );
      setState(() {
        while (sessionNumbers.length < largestSession) {
          _addSlot();
        }
        for (final entry in saved.entries) {
          final index = sessionNumbers.indexOf(entry.key);
          if (index < 0) continue;
          sessions[index] = entry.value.quantityKg;
          controllers[index].text = entry.value.quantityKg.toString();
          savedSessions.add(entry.key);
          if (!entry.value.canCorrect) lockedSessions.add(entry.key);
        }
      });
    } on PostgrestException catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(exception.message)));
      }
    } catch (_) {
      // Keep the entry form usable; the visible sync state reports any failure.
    }
  }

  Future<void> _retryPending() async {
    final result = await SyncCoordinator(
      ref.read(appRepositoryProvider),
    ).flush();
    if (mounted && result.sent > 0) {
      setState(() => offline = result.remaining > 0);
      await _loadFeed();
    }
  }

  double get total => sessions.fold(0, (sum, value) => sum + value);

  void _onQuantityChanged(int index, String value) {
    final session = sessionNumbers[index];
    if (lockedSessions.contains(session)) return;
    setState(() {
      sessions[index] = double.tryParse(value.trim()) ?? 0;
      savedSessions.remove(session);
    });
  }

  Future<void> _saveSession(int index) async {
    final session = sessionNumbers[index];
    final quantity = double.tryParse(controllers[index].text.trim()) ?? 0;
    if (lockedSessions.contains(session)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Feed entry is locked after 48 hours.')),
      );
      return;
    }
    if (quantity <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter the feed quantity before ticking it.'),
        ),
      );
      return;
    }
    final productId = selectedProductId;
    if (productId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select the feed product before saving a feeding.'),
        ),
      );
      return;
    }
    setState(() => saving = true);
    final payload = {
      'pondId': widget.pondId,
      'date': recordDate.toIso8601String(),
      'session': session,
      'feedProductId': productId,
      'quantityKg': quantity,
      'idempotencyKey': const Uuid().v4(),
    };
    try {
      if (offline) {
        await LocalCommandQueue().enqueue('SAVE_FEED', payload);
      } else {
        await ref
            .read(appRepositoryProvider)
            .saveFeed(
              pondId: widget.pondId,
              date: recordDate,
              session: session,
              feedProductId: productId,
              quantityKg: quantity,
              idempotencyKey: payload['idempotencyKey']! as String,
            );
      }
      if (mounted) {
        setState(() => savedSessions.add(session));
      }
      ref.invalidate(pondsProvider);
      ref.invalidate(pondInsightsProvider(widget.pondId));
      ref.invalidate(pondHistoryProvider(widget.pondId));
    } on PostgrestException catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(exception.message)));
      }
    } catch (_) {
      await LocalCommandQueue().enqueue('SAVE_FEED', payload);
      if (mounted) {
        setState(() {
          offline = true;
          savedSessions.add(session);
        });
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _removeExtraFeeding(int index) async {
    final session = sessionNumbers[index];
    if (lockedSessions.contains(session)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Feed entry is locked after 48 hours.')),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove Feed $session?'),
        content: const Text(
          'This feeding will be removed from today’s record.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final wasSaved = savedSessions.contains(session);
    setState(() => saving = wasSaved);
    try {
      if (wasSaved) {
        final payload = {
          'pondId': widget.pondId,
          'date': recordDate.toIso8601String(),
          'session': session,
        };
        if (offline) {
          await LocalCommandQueue().enqueue('DELETE_FEED', payload);
        } else {
          await ref
              .read(appRepositoryProvider)
              .deleteFeed(
                pondId: widget.pondId,
                date: recordDate,
                session: session,
              );
        }
      }
      if (!mounted) return;
      setState(() {
        sessionNumbers.removeAt(index);
        sessions.removeAt(index);
        controllers.removeAt(index).dispose();
        savedSessions.remove(session);
        lockedSessions.remove(session);
      });
      ref.invalidate(pondsProvider);
      ref.invalidate(pondInsightsProvider(widget.pondId));
      ref.invalidate(pondHistoryProvider(widget.pondId));
    } catch (_) {
      if (wasSaved) {
        await LocalCommandQueue().enqueue('DELETE_FEED', {
          'pondId': widget.pondId,
          'date': recordDate.toIso8601String(),
          'session': session,
        });
        if (mounted) {
          setState(() {
            offline = true;
            sessionNumbers.removeAt(index);
            sessions.removeAt(index);
            controllers.removeAt(index).dispose();
            savedSessions.remove(session);
            lockedSessions.remove(session);
          });
        }
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ponds = ref.watch(pondsProvider);
    final pond = ponds.asData?.value
        .where((item) => item.id == widget.pondId)
        .firstOrNull;
    if (ponds.isLoading) {
      return const AquaPage(
        title: 'Daily records',
        eyebrow: 'Loading pond',
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (pond == null) {
      return AquaPage(
        title: 'Daily records',
        eyebrow: 'Pond unavailable',
        child: EmptyState(
          title: 'Pond not available',
          detail: 'Refresh your ponds and try again.',
          action: FilledButton(
            onPressed: () => ref.invalidate(pondsProvider),
            child: const Text('Retry'),
          ),
        ),
      );
    }
    if (pond.status == DataStatus.unstocked) {
      return AquaPage(
        title: 'Daily records',
        eyebrow: pond.name,
        child: EmptyState(
          title: 'Stock this pond first',
          detail:
              'Feed and pond applications become available after stocking details are saved.',
          action: FilledButton.icon(
            onPressed: () => context.push('/farmer/pond/${widget.pondId}/seed'),
            icon: const Icon(Icons.egg_alt_outlined),
            label: const Text('Stock pond'),
          ),
        ),
      );
    }
    final products = ref.watch(feedProductsProvider);
    final history = ref.watch(pondHistoryProvider(widget.pondId));
    return AquaPage(
      title: 'Daily records',
      eyebrow: 'Pond · Today',
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Center(
            child: StatusChip(
              offline
                  ? 'Not synced'
                  : saving
                  ? 'Syncing…'
                  : 'Auto-saved',
              tone: offline ? 'warning' : 'success',
              icon: offline
                  ? Icons.cloud_off_outlined
                  : Icons.cloud_done_outlined,
            ),
          ),
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Eyebrow("Today's feed"),
                            Text(
                              'Feeding sessions',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => setState(() => offline = !offline),
                        tooltip: 'Simulate connectivity in preview',
                        icon: Icon(
                          offline ? Icons.cloud_off : Icons.cloud_done,
                          color: offline
                              ? AquaColors.warning
                              : AquaColors.success,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  products.when(
                    data: (items) {
                      if (items.isEmpty) {
                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AquaColors.warningSoft,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AquaColors.line),
                          ),
                          child: const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.info_outline,
                                color: AquaColors.warning,
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'No feed products are configured yet. Ask the BlueTrace admin to add a product and its current price in Feed Catalog.',
                                ),
                              ),
                            ],
                          ),
                        );
                      }
                      if (items.isNotEmpty) {
                        selectedProductId ??= items.first.id;
                      }
                      return DropdownButtonFormField<String>(
                        initialValue: selectedProductId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Feed product',
                        ),
                        hint: const Text('Select feed product'),
                        items: [
                          for (final product in items)
                            DropdownMenuItem(
                              value: product.id,
                              child: Text(
                                product.label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) =>
                            setState(() => selectedProductId = value),
                      );
                    },
                    loading: () => const LinearProgressIndicator(),
                    error: (error, _) => Text(
                      'Feed products unavailable: $error',
                      style: const TextStyle(color: AquaColors.danger),
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (var index = 0; index < sessions.length; index++)
                    _FeedRow(
                      number: sessionNumbers[index],
                      controller: controllers[index],
                      value: sessions[index],
                      cumulative: sessions
                          .take(index + 1)
                          .fold(0, (sum, value) => sum + value),
                      saved: savedSessions.contains(sessionNumbers[index]),
                      locked: lockedSessions.contains(sessionNumbers[index]),
                      canRemove: index >= 4,
                      onChanged: (value) => _onQuantityChanged(index, value),
                      onSave: () => _saveSession(index),
                      onRemove: () => _removeExtraFeeding(index),
                    ),
                  TextButton.icon(
                    onPressed: () => setState(_addSlot),
                    icon: const Icon(Icons.add),
                    label: const Text('Add another feeding'),
                  ),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AquaColors.brandSoft,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AquaColors.line),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Eyebrow("Today's total"),
                              Text(
                                'Updates as you enter feed',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AquaColors.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          total > 0 ? '${total.toStringAsFixed(1)} kg' : '— kg',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SectionTitle(
            'Pond applications',
            action: TextButton.icon(
              onPressed: () => _applicationSheet(context),
              icon: const Icon(Icons.add),
              label: const Text('Add'),
            ),
          ),
          _TodayApplicationsCard(
            history: history,
            date: recordDate,
            onRetry: () => ref.invalidate(pondHistoryProvider(widget.pondId)),
          ),
          if (pond.doc >= PondCountProtocol.optionalFromDoc) ...[
            SectionTitle(
              pond.doc < PondCountProtocol.requiredFromDoc
                  ? 'Optional count'
                  : 'Latest count',
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Eyebrow('Periodic sampling'),
                          Text(
                            pond.doc < PondCountProtocol.requiredFromDoc
                                ? 'Count is optional'
                                : pond.latestCount == null
                                ? 'Count is now due'
                                : 'Update count when sampled',
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            pond.doc < PondCountProtocol.requiredFromDoc
                                ? 'Optional through DOC ${PondCountProtocol.requiredFromDoc - 1} · required from DOC ${PondCountProtocol.requiredFromDoc}'
                                : 'Missing or stale counts pause current biomass estimates',
                            style: const TextStyle(color: AquaColors.muted),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.tonal(
                      onPressed: () => _countSheet(context),
                      child: Text(
                        pond.doc < PondCountProtocol.requiredFromDoc
                            ? 'Add optional'
                            : 'Update',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SectionTitle('Notes'),
          const TextField(
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'Optional observations for today',
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _applicationSheet(BuildContext context) async {
    // The catalog may have changed in Admin since this screen was opened.
    // Always start the sheet with a fresh platform/farm catalog query.
    ref.invalidate(applicationCatalogProvider);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _ApplicationSheet(pondId: widget.pondId),
    );
  }

  void _countSheet(BuildContext context) => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _CountSheet(pondId: widget.pondId),
  );
}

class _TodayApplicationsCard extends StatelessWidget {
  const _TodayApplicationsCard({
    required this.history,
    required this.date,
    required this.onRetry,
  });
  final AsyncValue<PondHistory> history;
  final DateTime date;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => history.when(
    loading: () => const Card(
      child: Padding(
        padding: EdgeInsets.all(18),
        child: Center(child: CircularProgressIndicator()),
      ),
    ),
    error: (_, _) => Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Expanded(child: Text("Today's applications unavailable")),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    ),
    data: (pondHistory) {
      final applications =
          pondHistory.applications
              .where((item) => DateUtils.isSameDay(item.date, date))
              .toList()
            ..sort((left, right) => left.date.compareTo(right.date));
      if (applications.isEmpty) {
        return const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(Icons.opacity_outlined, color: AquaColors.muted),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No pond applications added today',
                    style: TextStyle(color: AquaColors.muted),
                  ),
                ),
              ],
            ),
          ),
        );
      }
      return Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              for (var index = 0; index < applications.length; index++)
                _RecordRow(
                  title: applications[index].name,
                  detail:
                      '${applications[index].quantity.toStringAsFixed(applications[index].quantity.truncateToDouble() == applications[index].quantity ? 0 : 1)} ${applications[index].unit} · ${DateFormat('h:mm a').format(applications[index].date)}',
                  value: applications[index].amount > 0
                      ? '₹${applications[index].amount.toStringAsFixed(0)}'
                      : 'Added',
                  last: index == applications.length - 1,
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _FeedRow extends StatelessWidget {
  const _FeedRow({
    required this.number,
    required this.controller,
    required this.value,
    required this.cumulative,
    required this.saved,
    required this.locked,
    required this.canRemove,
    required this.onChanged,
    required this.onSave,
    required this.onRemove,
  });
  final int number;
  final TextEditingController controller;
  final double value, cumulative;
  final bool saved, locked, canRemove;
  final ValueChanged<String> onChanged;
  final VoidCallback onSave, onRemove;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 13),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: AquaColors.line)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Feed $number',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              Text(
                locked
                    ? 'Locked after 48 hours'
                    : saved
                    ? 'Saved · Cumulative ${cumulative.toStringAsFixed(1)} kg'
                    : value > 0
                    ? 'Tap the circle to save'
                    : 'Not entered',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        SizedBox(
          width: 142,
          child: TextField(
            controller: controller,
            enabled: !locked,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textAlign: TextAlign.right,
            decoration: InputDecoration(
              isDense: true,
              suffixText: 'kg',
              hintText: '',
              suffixIcon: IconButton(
                tooltip: locked
                    ? 'Feed locked'
                    : saved
                    ? 'Feed saved'
                    : 'Save Feed $number',
                onPressed: locked ? null : onSave,
                icon: Icon(
                  saved ? Icons.check_circle_rounded : Icons.circle_outlined,
                  color: saved ? AquaColors.success : AquaColors.muted,
                ),
              ),
            ),
            onChanged: onChanged,
          ),
        ),
        if (canRemove)
          IconButton(
            tooltip: locked ? 'Feed locked' : 'Remove Feed $number',
            onPressed: locked ? null : onRemove,
            icon: const Icon(Icons.delete_outline),
          ),
      ],
    ),
  );
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({
    required this.title,
    required this.detail,
    required this.value,
    this.last = false,
  });
  final String title, detail, value;
  final bool last;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14),
    decoration: BoxDecoration(
      border: Border(
        bottom: last
            ? BorderSide.none
            : const BorderSide(color: AquaColors.line),
      ),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(detail, style: Theme.of(context).textTheme.bodyMedium),
            ],
          ),
        ),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
      ],
    ),
  );
}

class _ApplicationSheet extends ConsumerStatefulWidget {
  const _ApplicationSheet({required this.pondId});
  final String pondId;
  @override
  ConsumerState<_ApplicationSheet> createState() => _ApplicationSheetState();
}

class _ApplicationSheetState extends ConsumerState<_ApplicationSheet> {
  String? selectedCatalogId;
  String unit = 'kg';
  final quantity = TextEditingController(), amount = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    quantity.dispose();
    amount.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final catalog =
        ref.read(applicationCatalogProvider).asData?.value ?? const [];
    final selected = catalog
        .where((item) => item.id == selectedCatalogId)
        .firstOrNull;
    if (selected == null) {
      setState(() => error = 'Select a pond application first.');
      return;
    }
    final q = double.tryParse(quantity.text), a = double.tryParse(amount.text);
    if (q == null || q <= 0 || a == null || a < 0) {
      setState(() => error = 'Enter a positive quantity and a valid amount.');
      return;
    }
    setState(() => busy = true);
    try {
      await ref
          .read(appRepositoryProvider)
          .saveApplication(
            pondId: widget.pondId,
            catalogItemId: selected.id,
            displayName: selected.name,
            quantity: q,
            unit: unit,
            amount: a,
          );
      ref.invalidate(pondHistoryProvider(widget.pondId));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = 'Could not save application: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(applicationCatalogProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Add pond application',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Common applications are quick to pick; custom catalog items can be managed at farm level.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (AppConfig.demoMode) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AquaColors.warningSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AquaColors.warning),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    color: AquaColors.warning,
                    size: 20,
                  ),
                  SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Demo catalog only. This build is not connected to Supabase, so applications added in Admin cannot appear here.',
                      style: TextStyle(
                        color: AquaColors.ink,
                        fontSize: 12,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          catalog.when(
            data: (items) {
              if (items.isEmpty) {
                return Text(
                  AppConfig.demoMode
                      ? 'The demo catalog is unavailable. Restart the app and try again.'
                      : 'No pond applications are available. Ask the BlueTrace admin to add one.',
                  style: const TextStyle(color: AquaColors.warning),
                );
              }
              if (selectedCatalogId == null) {
                selectedCatalogId = items.first.id;
                unit = items.first.defaultUnit;
              }
              return DropdownButtonFormField<String>(
                key: ValueKey(selectedCatalogId),
                initialValue: selectedCatalogId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Application'),
                items: items
                    .map(
                      (item) => DropdownMenuItem(
                        value: item.id,
                        child: Text(item.name),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  final item = items.firstWhere((entry) => entry.id == value);
                  setState(() {
                    selectedCatalogId = value;
                    unit = item.defaultUnit;
                  });
                },
              );
            },
            loading: () => const LinearProgressIndicator(),
            error: (value, _) => Row(
              children: [
                Expanded(
                  child: Text(
                    'Applications unavailable: $value',
                    style: const TextStyle(color: AquaColors.danger),
                  ),
                ),
                IconButton(
                  onPressed: () => ref.invalidate(applicationCatalogProvider),
                  icon: const Icon(Icons.refresh_rounded),
                  tooltip: 'Reload applications',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: quantity,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quantity'),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 110,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(unit),
                  initialValue: unit,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Unit'),
                  items: <String>{unit, 'kg', 'g', 'L', 'mL', 'packet', 'bag'}
                      .map(
                        (x) => DropdownMenuItem(
                          value: x,
                          child: Text(x, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => unit = v ?? unit),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: amount,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Total amount',
              prefixText: '₹ ',
            ),
          ),
          if (error != null) ...[
            const SizedBox(height: 10),
            Text(
              error!,
              style: const TextStyle(
                color: AquaColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed:
                busy || !catalog.hasValue || (catalog.value?.isEmpty ?? true)
                ? null
                : save,
            child: Text(busy ? 'Saving…' : 'Save application'),
          ),
        ],
      ),
    );
  }
}

class _CountSheet extends ConsumerStatefulWidget {
  const _CountSheet({required this.pondId});
  final String pondId;
  @override
  ConsumerState<_CountSheet> createState() => _CountSheetState();
}

class _CountSheetState extends ConsumerState<_CountSheet> {
  final ctrl = TextEditingController();
  bool busy = false;
  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pond = ref
        .watch(pondsProvider)
        .asData
        ?.value
        .where((item) => item.id == widget.pondId)
        .firstOrNull;
    final count = double.tryParse(ctrl.text.trim());
    final abw = count == null || count <= 0 ? null : 1000 / count;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Add growth check',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Enter count/kg whenever you sample—usually every 7–10 days.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 18),
          TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Count / kg',
              hintText: 'Example: 95',
              suffixText: 'shrimp',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AquaColors.brandSoft,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AquaColors.line),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Eyebrow('Calculated Pond ABW'),
                      Text(
                        abw == null ? '— g' : '${abw.toStringAsFixed(2)} g',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                ),
                if (pond != null) StatusChip('DOC ${pond.doc}'),
              ],
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    final v = double.tryParse(ctrl.text);
                    if (v == null || v <= 0) return;
                    setState(() => busy = true);
                    await ref
                        .read(appRepositoryProvider)
                        .saveCount(
                          pondId: widget.pondId,
                          date: DateTime.now(),
                          count: v,
                        );
                    ref.invalidate(pondsProvider);
                    ref.invalidate(pondInsightsProvider(widget.pondId));
                    ref.invalidate(pondHistoryProvider(widget.pondId));
                    if (context.mounted) Navigator.pop(context);
                  },
            child: Text(busy ? 'Saving…' : 'Save growth record'),
          ),
        ],
      ),
    );
  }
}

class PondInsightsScreen extends ConsumerWidget {
  const PondInsightsScreen({super.key, required this.pondId});
  final String pondId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pond = ref
        .watch(pondsProvider)
        .asData
        ?.value
        .where((item) => item.id == pondId)
        .firstOrNull;
    if (pond != null && pond.doc < PondCalculations.insightsStartDoc) {
      return AquaPage(
        title: 'Pond insights',
        eyebrow: pond.name,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: const [
            EmptyState(
              title: 'Insights will begin at DOC 15',
              detail:
                  'Keep recording daily feed. Until enough crop data exists, biomass and growth values stay empty.',
            ),
          ],
        ),
      );
    }
    return AquaPage(
      title: 'Pond insights',
      eyebrow: pond == null
          ? 'Calculated metrics'
          : '${pond.name} · DOC ${pond.doc}',
      child: ref
          .watch(pondInsightsProvider(pondId))
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => EmptyState(
              title: 'Insights unavailable',
              detail:
                  'Metrics may need a current count and an approved feed rule. $error',
              action: FilledButton(
                onPressed: () => ref.invalidate(pondInsightsProvider(pondId)),
                child: const Text('Retry'),
              ),
            ),
            data: (data) => RefreshIndicator(
              onRefresh: () => ref.refresh(pondInsightsProvider(pondId).future),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color:
                          pond != null &&
                              PondCountProtocol.needsAttention(pond.status)
                          ? AquaColors.warningSoft
                          : AquaColors.successSoft,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          switch (pond?.status) {
                            DataStatus.unstocked => Icons.water_outlined,
                            DataStatus.countNotDue => Icons.insights_outlined,
                            DataStatus.countOptional => Icons.schedule_outlined,
                            DataStatus.stale ||
                            DataStatus.missing ||
                            DataStatus.warning => Icons.warning_amber,
                            _ => Icons.verified_outlined,
                          },
                          color:
                              pond != null &&
                                  PondCountProtocol.needsAttention(pond.status)
                              ? AquaColors.warning
                              : AquaColors.success,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                switch (pond?.status) {
                                  DataStatus.unstocked => 'Crop not stocked',
                                  DataStatus.countNotDue =>
                                    'Building the feed-based estimate',
                                  DataStatus.countOptional =>
                                    'Count optional until DOC ${PondCountProtocol.requiredFromDoc}',
                                  DataStatus.stale => 'Count update needed',
                                  DataStatus.missing => 'Count is now required',
                                  _ => 'Data quality: Current',
                                },
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                data.calculatedAt == null
                                    ? 'No metric snapshot has been generated yet.'
                                    : 'Calculated ${DateFormat.yMMMd().add_jm().format(data.calculatedAt!.toLocal())}.',
                                style: const TextStyle(
                                  color: AquaColors.muted,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SectionTitle('Overview'),
                  Row(
                    children: [
                      Expanded(
                        child: MetricCard(
                          label: 'Estimated biomass',
                          value: data.estimatedBiomassKg == null
                              ? '—'
                              : '${(data.estimatedBiomassKg! / 1000).toStringAsFixed(2)} t',
                          detail: 'Derived estimate',
                          emphasis: true,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: MetricCard(
                          label: 'Estimated survival',
                          value: data.estimatedSurvivalPercent == null
                              ? '—'
                              : '${data.estimatedSurvivalPercent!.toStringAsFixed(1)}%',
                          detail: 'Derived estimate',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: MetricCard(
                          label: 'Average feed',
                          value: data.averageDailyFeedKg == null
                              ? '—'
                              : '${data.averageDailyFeedKg!.toStringAsFixed(1)} kg',
                          detail: 'Recent recorded feed',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: MetricCard(
                          label: 'Average shrimp weight',
                          value: pond?.latestCount == null
                              ? '—'
                              : '${PondCalculations.averageBodyWeightFromCount(pond!.latestCount!).toStringAsFixed(1)} g',
                          detail: pond?.latestCount == null
                              ? switch (pond?.status) {
                                  DataStatus.unstocked => 'Crop not stocked',
                                  DataStatus.countNotDue =>
                                    'Waiting for size data',
                                  DataStatus.countOptional => 'Optional',
                                  _ => 'Count required',
                                }
                              : 'From count ${pond!.latestCount!.toStringAsFixed(0)}',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: MetricCard(
                          label: 'Estimated shrimp',
                          value: data.estimatedPopulation == null
                              ? '—'
                              : NumberFormat.decimalPattern(
                                  'en_IN',
                                ).format(data.estimatedPopulation),
                          detail: 'Feed-derived estimate',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: MetricCard(
                          label: 'Feed rate',
                          value: data.feedPercent == null
                              ? '—'
                              : '${data.feedPercent!.toStringAsFixed(2)}%',
                          detail: 'Body weight per day',
                        ),
                      ),
                    ],
                  ),
                  TextButton.icon(
                    onPressed: () => _explain(context, data, pond),
                    icon: const Icon(Icons.info_outline),
                    label: const Text('How is biomass calculated?'),
                  ),
                  const SectionTitle('Growth & efficiency'),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        children: [
                          _RecordRow(
                            title: 'Daily growth',
                            detail: 'From last two valid samples',
                            value: data.dailyGrowthG == null
                                ? 'Unavailable'
                                : '${data.dailyGrowthG!.toStringAsFixed(2)} g/day',
                          ),
                          _RecordRow(
                            title: 'Weekly growth',
                            detail: 'Normalized from sampling interval',
                            value: data.weeklyGrowthG == null
                                ? 'Unavailable'
                                : '${data.weeklyGrowthG!.toStringAsFixed(2)} g/week',
                          ),
                          _RecordRow(
                            title: 'FCR',
                            detail: 'Approved baseline/harvest data required',
                            value:
                                data.fcr?.toStringAsFixed(2) ?? 'Unavailable',
                            last: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SectionTitle('Financials'),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        children: [
                          _RecordRow(
                            title: 'Feed cost',
                            detail: 'Prices saved with your records',
                            value: _money(data.feedCost),
                          ),
                          _RecordRow(
                            title: 'Applications',
                            detail: 'Recorded amounts',
                            value: _money(data.applicationCost),
                          ),
                          _RecordRow(
                            title: 'Other expenses',
                            detail: 'Recorded',
                            value: _money(data.otherExpenses),
                          ),
                          _RecordRow(
                            title: 'Total costs',
                            detail: 'Recorded costs',
                            value: _money(data.totalExpenditure),
                          ),
                          _RecordRow(
                            title: 'Estimated stock value',
                            detail: 'Estimate · not guaranteed revenue',
                            value: _money(data.estimatedStockValue),
                            last: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
    );
  }

  String _money(double? value) => value == null
      ? '—'
      : NumberFormat.currency(
          locale: 'en_IN',
          symbol: '₹',
          decimalDigits: 0,
        ).format(value);

  void _explain(
    BuildContext context,
    PondInsightsData data,
    PondSummary? pond,
  ) => showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (c) => Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'How calculated?',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 12),
          const Text(
            'Estimated biomass = average daily feed ÷ approved feed percentage. Estimated shrimp = biomass ÷ average shrimp weight. The server stores the inputs and rule version with the metric snapshot.',
          ),
          const SizedBox(height: 12),
          StatusChip(
            pond?.latestCount == null
                ? switch (pond?.status) {
                    DataStatus.unstocked => 'Size data unavailable',
                    DataStatus.countNotDue => 'Size data unavailable',
                    DataStatus.countOptional =>
                      'Count optional until DOC ${PondCountProtocol.requiredFromDoc}',
                    _ => 'Current count required',
                  }
                : 'Count ${pond!.latestCount!.toStringAsFixed(0)} · ${pond.countAgeDays} days ago',
            tone: pond != null && PondCountProtocol.needsAttention(pond.status)
                ? 'warning'
                : 'success',
          ),
          const SizedBox(height: 8),
          StatusChip(
            data.averageDailyFeedKg == null
                ? 'Recent feed data required'
                : '${data.feedWindowDays ?? 0}-day feed average · ${data.averageDailyFeedKg!.toStringAsFixed(1)} kg',
          ),
          const SizedBox(height: 8),
          StatusChip(
            data.ruleVersion == null
                ? 'Approved rule required'
                : 'Rule version · ${data.ruleVersion}',
          ),
        ],
      ),
    ),
  );
}

class FarmerMarketScreen extends ConsumerStatefulWidget {
  const FarmerMarketScreen({super.key});
  @override
  ConsumerState<FarmerMarketScreen> createState() => _FarmerMarketScreenState();
}

class _FarmerMarketScreenState extends ConsumerState<FarmerMarketScreen> {
  int tab = 0;
  @override
  Widget build(BuildContext context) => AquaPage(
    title: 'Market',
    eyebrow: 'Harvest support & PL availability',
    bottomNavigationBar: const RoleNav(role: 'farmer', index: 1),
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(
              value: 0,
              label: Text('Harvest help'),
              icon: Icon(Icons.storefront_outlined),
            ),
            ButtonSegment(
              value: 1,
              label: Text('Hatcheries'),
              icon: Icon(Icons.egg_alt_outlined),
            ),
          ],
          selected: {tab},
          onSelectionChanged: (s) => setState(() => tab = s.first),
        ),
        const SizedBox(height: 12),
        if (tab == 0) const HarvestContactCard() else _HatcheryList(ref: ref),
      ],
    ),
  );
}

class _HatcheryList extends StatelessWidget {
  const _HatcheryList({required this.ref});
  final WidgetRef ref;
  @override
  Widget build(BuildContext context) => ref
      .watch(hatcheriesProvider)
      .when(
        data: (hatcheries) => Column(
          children: [
            if (hatcheries.isEmpty)
              const EmptyState(
                title: 'No verified hatcheries',
                detail:
                    'Verified hatcheries with current availability will appear here.',
              )
            else
              for (final hatchery in hatcheries) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const CircleAvatar(
                              backgroundColor: AquaColors.brandSoft,
                              child: Icon(
                                Icons.egg_alt_outlined,
                                color: AquaColors.brand,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    hatchery.companyName,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                  Text(
                                    '${hatchery.location} · ${hatchery.rating.toStringAsFixed(1)} ★ · Verified',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodyMedium,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _RecordRow(
                          title: 'Vannamei',
                          detail: hatchery.updatedLabel,
                          value: hatchery.availability[Species.vannamei] == true
                              ? 'Available'
                              : 'Unavailable',
                        ),
                        _RecordRow(
                          title: 'Tiger',
                          detail: hatchery.updatedLabel,
                          value: hatchery.availability[Species.tiger] == true
                              ? 'Available'
                              : 'Unavailable',
                          last: true,
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: hatchery.mobile.isEmpty
                                ? null
                                : () => launchUrl(
                                    Uri(scheme: 'tel', path: hatchery.mobile),
                                  ),
                            icon: const Icon(Icons.call_outlined),
                            label: const Text('Call hatchery'),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () => context.push(
                              '/farmer/seed-purchase/new?hatchery=${hatchery.id}',
                            ),
                            icon: const Icon(Icons.receipt_long_outlined),
                            label: const Text('Record purchase'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
          ],
        ),
        loading: () => const LinearProgressIndicator(),
        error: (error, _) =>
            EmptyState(title: 'Hatcheries unavailable', detail: '$error'),
      );
}

class PondHistoryScreen extends ConsumerStatefulWidget {
  const PondHistoryScreen({super.key, required this.pondId});
  final String pondId;

  @override
  ConsumerState<PondHistoryScreen> createState() => _PondHistoryScreenState();
}

class _PondHistoryScreenState extends ConsumerState<PondHistoryScreen> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    final pond = ref
        .watch(pondsProvider)
        .asData
        ?.value
        .where((item) => item.id == widget.pondId)
        .firstOrNull;
    final history = ref.watch(pondHistoryProvider(widget.pondId));
    return AquaPage(
      title: 'Pond records',
      eyebrow: pond == null ? 'Loading pond' : pond.name,
      child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(pondHistoryProvider(widget.pondId));
          await ref.read(pondHistoryProvider(widget.pondId).future);
        },
        child: history.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              EmptyState(
                title: 'Pond history unavailable',
                detail: '$error',
                action: FilledButton(
                  onPressed: () =>
                      ref.invalidate(pondHistoryProvider(widget.pondId)),
                  child: const Text('Retry'),
                ),
              ),
            ],
          ),
          data: (data) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, label: Text('Pond log')),
                  ButtonSegment(value: 1, label: Text('Feed history')),
                  ButtonSegment(value: 2, label: Text('Growth')),
                ],
                selected: {tab},
                onSelectionChanged: (value) =>
                    setState(() => tab = value.single),
              ),
              const SizedBox(height: 16),
              if (pond == null)
                const EmptyState(
                  title: 'Pond details are loading',
                  detail: 'Pull down to refresh if this takes too long.',
                )
              else if (tab == 0)
                _PondLogTimeline(pond: pond, history: data)
              else if (tab == 1)
                _FeedHistoryTable(pond: pond, feeds: data.feedEntries)
              else
                _PondGrowthView(pond: pond, counts: data.counts),
            ],
          ),
        ),
      ),
    );
  }
}

class _PondLogTimeline extends StatelessWidget {
  const _PondLogTimeline({required this.pond, required this.history});
  final PondSummary pond;
  final PondHistory history;

  @override
  Widget build(BuildContext context) {
    final feedsByDate = <String, List<PondFeedHistoryEntry>>{};
    for (final feed in history.feedEntries) {
      feedsByDate.putIfAbsent(_historyDay(feed.date), () => []).add(feed);
    }
    final appsByDate = <String, List<PondApplicationHistoryEntry>>{};
    for (final application in history.applications) {
      appsByDate
          .putIfAbsent(_historyDay(application.date), () => [])
          .add(application);
    }
    final days = {...feedsByDate.keys, ...appsByDate.keys}.toList()
      ..sort((a, b) => b.compareTo(a));
    if (days.isEmpty) {
      return const EmptyState(
        title: 'No daily records yet',
        detail: 'Saved feed and pond applications will appear here day by day.',
      );
    }
    return Column(
      children: [
        for (final day in days) ...[
          _DailyPondLogCard(
            pond: pond,
            date: DateTime.parse(day),
            feeds: feedsByDate[day] ?? const [],
            applications: appsByDate[day] ?? const [],
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _DailyPondLogCard extends StatelessWidget {
  const _DailyPondLogCard({
    required this.pond,
    required this.date,
    required this.feeds,
    required this.applications,
  });
  final PondSummary pond;
  final DateTime date;
  final List<PondFeedHistoryEntry> feeds;
  final List<PondApplicationHistoryEntry> applications;

  @override
  Widget build(BuildContext context) {
    final orderedFeeds = [...feeds]
      ..sort((a, b) => a.session.compareTo(b.session));
    final total = orderedFeeds.fold<double>(
      0,
      (sum, item) => sum + item.quantityKg,
    );
    final doc = _historyDoc(pond, date);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    DateFormat('EEE, dd MMM yyyy').format(date),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                StatusChip(doc == null ? 'Before stocking' : 'DOC $doc'),
              ],
            ),
            if (orderedFeeds.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Eyebrow('Feed recorded'),
              const SizedBox(height: 6),
              for (final feed in orderedFeeds)
                _HistoryLine(
                  label: 'Feed ${feed.session}',
                  value: '${feed.quantityKg.toStringAsFixed(1)} kg',
                ),
              const Divider(height: 20),
              _HistoryLine(
                label: 'Total feed',
                value: '${total.toStringAsFixed(1)} kg',
                prominent: true,
              ),
            ],
            if (applications.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Eyebrow('Pond applications'),
              const SizedBox(height: 6),
              for (final application in applications)
                _HistoryLine(
                  label: application.name,
                  value:
                      '${application.quantity.toStringAsFixed(application.quantity.truncateToDouble() == application.quantity ? 0 : 1)} ${application.unit}',
                  detail: application.amount > 0
                      ? '₹${application.amount.toStringAsFixed(0)}'
                      : null,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HistoryLine extends StatelessWidget {
  const _HistoryLine({
    required this.label,
    required this.value,
    this.detail,
    this.prominent = false,
  });
  final String label, value;
  final String? detail;
  final bool prominent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontWeight: prominent ? FontWeight.w900 : FontWeight.w600,
            ),
          ),
        ),
        if (detail != null) ...[
          Text(detail!, style: const TextStyle(color: AquaColors.muted)),
          const SizedBox(width: 10),
        ],
        Flexible(
          child: Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: prominent ? AquaColors.brandStrong : AquaColors.ink,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    ),
  );
}

class _FeedHistoryTable extends StatelessWidget {
  const _FeedHistoryTable({required this.pond, required this.feeds});
  final PondSummary pond;
  final List<PondFeedHistoryEntry> feeds;

  @override
  Widget build(BuildContext context) {
    final byDate = <String, Map<int, double>>{};
    for (final feed in feeds) {
      byDate.putIfAbsent(_historyDay(feed.date), () => {})[feed.session] =
          feed.quantityKg;
    }
    final dates = byDate.keys.toList()..sort((a, b) => b.compareTo(a));
    if (dates.isEmpty) {
      return const EmptyState(
        title: 'No feed history yet',
        detail:
            'Each saved feeding will be shown here in a simple daily table.',
      );
    }
    Widget cell(String text, {bool header = false, bool bold = false}) =>
        Container(
          width: header ? null : 68,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
          alignment: Alignment.center,
          color: header ? AquaColors.brandSoft : null,
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: header ? AquaColors.brandStrong : AquaColors.ink,
              fontWeight: header || bold ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        );
    return Card(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(
          children: [
            Row(
              children: [
                SizedBox(width: 116, child: cell('Date · DOC', header: true)),
                for (var session = 1; session <= 4; session++)
                  cell('Feed $session', header: true),
                cell('Total', header: true),
              ],
            ),
            for (final day in dates)
              Builder(
                builder: (context) {
                  final values = byDate[day]!;
                  final total = values.values.fold<double>(0, (a, b) => a + b);
                  final date = DateTime.parse(day);
                  final doc = _historyDoc(pond, date);
                  return Container(
                    decoration: const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: AquaColors.line),
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 116,
                          child: cell(
                            '${DateFormat('dd MMM').format(date)}\n${doc == null ? 'Pre-stock' : 'DOC $doc'}',
                            bold: true,
                          ),
                        ),
                        for (var session = 1; session <= 4; session++)
                          cell(
                            values[session] == null
                                ? '—'
                                : values[session]!.toStringAsFixed(1),
                          ),
                        cell(total.toStringAsFixed(1), bold: true),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _PondGrowthView extends ConsumerWidget {
  const _PondGrowthView({required this.pond, required this.counts});
  final PondSummary pond;
  final List<PondCountHistoryEntry> counts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final benchmark = ref.watch(growthBenchmarkProvider(pond.species));
    return benchmark.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => const EmptyState(
        title: 'Growth benchmark is being prepared',
        detail: 'Your saved shrimp counts remain safe. Pull down to try again.',
      ),
      data: (data) => data == null
          ? const EmptyState(
              title: 'Growth benchmark not available yet',
              detail:
                  'A species-specific Expected ABW curve will appear here once configured.',
            )
          : _GrowthBenchmarkContent(
              pond: pond,
              counts: counts,
              benchmark: data,
            ),
    );
  }
}

class _GrowthBenchmarkContent extends StatelessWidget {
  const _GrowthBenchmarkContent({
    required this.pond,
    required this.counts,
    required this.benchmark,
  });
  final PondSummary pond;
  final List<PondCountHistoryEntry> counts;
  final GrowthBenchmark benchmark;

  @override
  Widget build(BuildContext context) {
    final sorted = [...counts]..sort((a, b) => a.date.compareTo(b.date));
    final latest = sorted.isEmpty ? null : sorted.last;
    final expectedToday = benchmark.expectedAbw(pond.doc);
    if (expectedToday == null) {
      return const EmptyState(
        title: 'Benchmark range ended',
        detail: 'Expected ABW is not configured for this DOC yet.',
      );
    }
    final latestDoc = latest == null ? null : _historyDoc(pond, latest.date);
    final expectedAtSample =
        latest?.expectedAbwG ??
        (latestDoc == null ? null : benchmark.expectedAbw(latestDoc));
    final assessment = latest == null || expectedAtSample == null
        ? null
        : assessGrowth(
            pondAbwG: latest.averageBodyWeightG,
            expectedAbwG: expectedAtSample,
          );
    final savedStatus = GrowthStatusCopy.fromDatabase(latest?.growthStatus);
    final status = savedStatus ?? assessment?.status;
    final performance =
        latest?.performancePercent ?? assessment?.performancePercent;
    final previous = sorted.length < 2 ? null : sorted[sorted.length - 2];
    final adg = latest == null || previous == null
        ? null
        : averageDailyGain(
            currentAbwG: latest.averageBodyWeightG,
            currentDate: DateUtils.dateOnly(latest.date),
            previousAbwG: previous.averageBodyWeightG,
            previousDate: DateUtils.dateOnly(previous.date),
          );
    final expectedAdg = latestDoc == null
        ? null
        : benchmark.expectedDailyGain(latestDoc);
    final beforeComparison = pond.doc < 31 && latest == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ExpectedAbwCard(
          doc: pond.doc,
          expectedAbw: expectedToday,
          showBenchmarkOnly: beforeComparison,
          benchmarkVersion: benchmark.version,
        ),
        if (beforeComparison) ...[
          const SizedBox(height: 12),
          const _GrowthHint(
            'Add a count any time to see Pond ABW. Benchmark comparison becomes the main view from DOC 31.',
          ),
        ] else if (latest == null) ...[
          const SizedBox(height: 12),
          _MissingGrowthMeasurement(pond: pond),
        ] else ...[
          const SizedBox(height: 14),
          _GrowthStatusCard(
            pond: pond,
            latest: latest,
            sampleDoc: latestDoc ?? pond.doc,
            assessment: assessment!,
            status: status ?? assessment.status,
            performancePercent: performance ?? assessment.performancePercent,
          ),
          const SizedBox(height: 12),
          _AdgCard(
            adg: adg,
            expectedAdg: expectedAdg,
            previous: previous,
            latest: latest,
          ),
          const SizedBox(height: 12),
          _BenchmarkRanges(expectedAbw: assessment.expectedAbwG),
          if (sorted.isNotEmpty) ...[
            const SectionTitle('Recent growth checks'),
            _GrowthHistoryList(
              pond: pond,
              benchmark: benchmark,
              entries: sorted.reversed.take(4).toList(),
            ),
          ],
        ],
      ],
    );
  }
}

class _ExpectedAbwCard extends StatelessWidget {
  const _ExpectedAbwCard({
    required this.doc,
    required this.expectedAbw,
    required this.showBenchmarkOnly,
    required this.benchmarkVersion,
  });
  final int doc;
  final double expectedAbw;
  final bool showBenchmarkOnly;
  final String benchmarkVersion;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: AquaColors.brandSoft,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AquaColors.line),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                showBenchmarkOnly ? 'GROWTH BENCHMARK' : 'EXPECTED ABW',
                style: const TextStyle(
                  color: AquaColors.brandStrong,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .6,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${expectedAbw.toStringAsFixed(2)} g',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: AquaColors.ink,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                'DOC $doc · $benchmarkVersion',
                style: const TextStyle(color: AquaColors.muted, fontSize: 12),
              ),
            ],
          ),
        ),
        const Icon(
          Icons.track_changes_rounded,
          color: AquaColors.brand,
          size: 30,
        ),
      ],
    ),
  );
}

class _MissingGrowthMeasurement extends StatelessWidget {
  const _MissingGrowthMeasurement({required this.pond});
  final PondSummary pond;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your Pond vs Growth Benchmark',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          const Text(
            'Add your current shrimp count to calculate Pond ABW and Growth Status.',
            style: TextStyle(color: AquaColors.muted),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => context.push('/farmer/pond/${pond.id}/records'),
            icon: const Icon(Icons.add_chart_outlined),
            label: const Text('Add count'),
          ),
        ],
      ),
    ),
  );
}

class _GrowthStatusCard extends StatelessWidget {
  const _GrowthStatusCard({
    required this.pond,
    required this.latest,
    required this.sampleDoc,
    required this.assessment,
    required this.status,
    required this.performancePercent,
  });
  final PondSummary pond;
  final PondCountHistoryEntry latest;
  final int sampleDoc;
  final GrowthAssessment assessment;
  final GrowthStatus status;
  final double performancePercent;

  @override
  Widget build(BuildContext context) {
    final positive = assessment.varianceG >= 0;
    final color = _growthColor(status);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Your Pond vs Growth Benchmark',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                StatusChip(
                  status.label.toUpperCase(),
                  tone: _growthTone(status),
                  icon: _growthIcon(status),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _GrowthMetric(
                    'Pond ABW',
                    '${latest.averageBodyWeightG.toStringAsFixed(2)} g',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _GrowthMetric(
                    'Expected ABW',
                    '${assessment.expectedAbwG.toStringAsFixed(2)} g',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '${positive ? '+' : ''}${assessment.varianceG.toStringAsFixed(2)} g · ${positive ? 'above' : 'below'} expected (${performancePercent >= 100 ? '+' : ''}${(performancePercent - 100).toStringAsFixed(1)}%)',
              style: TextStyle(color: color, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              '${latest.count.toStringAsFixed(0)} count/kg · measured at DOC $sampleDoc',
              style: const TextStyle(color: AquaColors.muted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdgCard extends StatelessWidget {
  const _AdgCard({
    required this.adg,
    required this.expectedAdg,
    required this.previous,
    required this.latest,
  });
  final double? adg, expectedAdg;
  final PondCountHistoryEntry? previous;
  final PondCountHistoryEntry latest;

  @override
  Widget build(BuildContext context) {
    final days = previous == null
        ? null
        : DateUtils.dateOnly(
            latest.date,
          ).difference(DateUtils.dateOnly(previous!.date)).inDays;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: adg == null
            ? const _GrowthHint(
                'Add another count 7–10 days after this sample to calculate Average Daily Gain (ADG).',
              )
            : Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Eyebrow('Average Daily Gain'),
                        Text(
                          '${adg!.toStringAsFixed(2)} g/day',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(
                          'Since your last growth check${days == null ? '' : ' · $days days'}',
                          style: const TextStyle(
                            color: AquaColors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (expectedAdg != null)
                    _GrowthMetric(
                      'Benchmark ADG',
                      '${expectedAdg!.toStringAsFixed(2)} g/day',
                    ),
                ],
              ),
      ),
    );
  }
}

class _GrowthHint extends StatelessWidget {
  const _GrowthHint(this.text);
  final String text;
  @override
  Widget build(BuildContext context) =>
      Text(text, style: const TextStyle(color: AquaColors.muted, height: 1.4));
}

class _BenchmarkRanges extends StatelessWidget {
  const _BenchmarkRanges({required this.expectedAbw});
  final double expectedAbw;

  @override
  Widget build(BuildContext context) {
    final poor = expectedAbw * .8;
    final average = expectedAbw * .95;
    final good = expectedAbw * 1.15;
    return Card(
      child: ExpansionTile(
        title: const Text('Today’s benchmark range'),
        subtitle: const Text('Tap to view the ABW ranges'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          _HistoryLine(label: 'Poor', value: '< ${poor.toStringAsFixed(2)} g'),
          _HistoryLine(
            label: 'Average',
            value:
                '${poor.toStringAsFixed(2)} – <${average.toStringAsFixed(2)} g',
          ),
          _HistoryLine(
            label: 'Good',
            value:
                '${average.toStringAsFixed(2)} – ${good.toStringAsFixed(2)} g',
          ),
          _HistoryLine(
            label: 'Excellent',
            value: '> ${good.toStringAsFixed(2)} g',
          ),
        ],
      ),
    );
  }
}

class _GrowthHistoryList extends StatelessWidget {
  const _GrowthHistoryList({
    required this.pond,
    required this.benchmark,
    required this.entries,
  });
  final PondSummary pond;
  final GrowthBenchmark benchmark;
  final List<PondCountHistoryEntry> entries;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          for (var index = 0; index < entries.length; index++)
            Builder(
              builder: (context) {
                final entry = entries[index];
                final doc = _historyDoc(pond, entry.date);
                final expected =
                    entry.expectedAbwG ??
                    (doc == null ? null : benchmark.expectedAbw(doc));
                final status =
                    GrowthStatusCopy.fromDatabase(entry.growthStatus) ??
                    (expected == null
                        ? null
                        : assessGrowth(
                            pondAbwG: entry.averageBodyWeightG,
                            expectedAbwG: expected,
                          ).status);
                return _HistoryLine(
                  label:
                      '${DateFormat('dd MMM').format(entry.date)} · DOC ${doc ?? '—'}',
                  value:
                      '${entry.count.toStringAsFixed(0)} /kg · ${entry.averageBodyWeightG.toStringAsFixed(2)} g${status == null ? '' : ' · ${status.label}'}',
                  prominent: index == 0,
                );
              },
            ),
        ],
      ),
    ),
  );
}

Color _growthColor(GrowthStatus status) => switch (status) {
  GrowthStatus.poor => AquaColors.danger,
  GrowthStatus.average => AquaColors.warning,
  GrowthStatus.good => AquaColors.success,
  GrowthStatus.excellent => AquaColors.brand,
};

String _growthTone(GrowthStatus status) => switch (status) {
  GrowthStatus.poor => 'danger',
  GrowthStatus.average => 'warning',
  GrowthStatus.good || GrowthStatus.excellent => 'success',
};

IconData _growthIcon(GrowthStatus status) => switch (status) {
  GrowthStatus.poor => Icons.south_rounded,
  GrowthStatus.average => Icons.remove_rounded,
  GrowthStatus.good => Icons.check_rounded,
  GrowthStatus.excellent => Icons.star_rounded,
};

class _GrowthMetric extends StatelessWidget {
  const _GrowthMetric(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: AquaColors.field,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AquaColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: AquaColors.muted, fontSize: 10),
        ),
        const SizedBox(height: 3),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w900)),
      ],
    ),
  );
}

String _historyDay(DateTime date) =>
    DateUtils.dateOnly(date).toIso8601String().substring(0, 10);

int? _historyDoc(PondSummary pond, DateTime date) {
  if (pond.doc <= 0) return null;
  final ago = DateUtils.dateOnly(
    DateTime.now(),
  ).difference(DateUtils.dateOnly(date)).inDays;
  final value = pond.doc - ago;
  return value > 0 ? value : null;
}

class FarmerActivityScreen extends ConsumerWidget {
  const FarmerActivityScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => AquaPage(
    title: 'Activity',
    eyebrow: 'Updates & actions',
    bottomNavigationBar: const RoleNav(role: 'farmer', index: 3),
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const AttentionCard(
          title: '2 actions need you',
          detail: 'Count update and missing feed entry',
        ),
        const SizedBox(height: 12),
        ref
            .watch(activityProvider)
            .when(
              data: (items) => Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    children: [
                      for (int i = 0; i < items.length; i++)
                        _ActivityRow(items[i], last: i == items.length - 1),
                    ],
                  ),
                ),
              ),
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Text('$e'),
            ),
      ],
    ),
  );
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow(this.item, {this.last = false});
  final ActivityEvent item;
  final bool last;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14),
    decoration: BoxDecoration(
      border: Border(
        bottom: last
            ? BorderSide.none
            : const BorderSide(color: AquaColors.line),
      ),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: item.kind == 'warning'
                ? AquaColors.warningSoft
                : AquaColors.brandSoft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            item.kind == 'warning'
                ? Icons.warning_amber
                : Icons.notifications_none,
            color: item.kind == 'warning'
                ? AquaColors.warning
                : AquaColors.brand,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              Text(item.detail, style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 4),
              Text(
                item.time,
                style: const TextStyle(fontSize: 11, color: AquaColors.muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class FarmerProfileScreen extends ConsumerStatefulWidget {
  const FarmerProfileScreen({super.key});

  @override
  ConsumerState<FarmerProfileScreen> createState() =>
      _FarmerProfileScreenState();
}

class _FarmerProfileScreenState extends ConsumerState<FarmerProfileScreen> {
  bool signingOut = false;

  Future<void> _editName() async {
    final current = ref.read(farmerIdentityProvider).asData?.value.name ?? '';
    final controller = TextEditingController(text: current);
    final updatedName = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit your name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          autofillHints: const [AutofillHints.name],
          decoration: const InputDecoration(labelText: 'Your name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final name = controller.text.trim();
              if (name.isNotEmpty) Navigator.pop(dialogContext, name);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updatedName == null || !mounted) return;
    try {
      await ref.read(appRepositoryProvider).updateProfileName(updatedName);
      ref.invalidate(farmerIdentityProvider);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Your name could not be updated. Try again.'),
          ),
        );
      }
    }
  }

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out of BlueTrace?'),
        content: const Text(
          'Your farm and pond records will stay saved. Sign in again with the same credentials to see them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => signingOut = true);
    try {
      if (AppConfig.hasSupabase) {
        await Supabase.instance.client.auth.signOut();
      }
      // Drop account-scoped Riverpod results before another person signs in.
      // This does not delete any persisted local or server farm records.
      ref.invalidate(appRepositoryProvider);
      ref.invalidate(seedRepositoryProvider);
      ref.invalidate(seedFarmsProvider);
      ref.invalidate(seedPurchasesProvider);
      ref.invalidate(seedStocksProvider);
      if (mounted) context.go('/login');
    } on AuthException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not log out: ${error.message}')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not log out. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final identity = ref.watch(farmerIdentityProvider);
    return AquaPage(
      title: 'Profile',
      eyebrow: 'Account & farm',
      bottomNavigationBar: const RoleNav(role: 'farmer', index: 4),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          identity.when(
            loading: () => const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: LinearProgressIndicator(),
              ),
            ),
            error: (_, _) => Card(
              child: ListTile(
                leading: const Icon(Icons.person_outline),
                title: const Text('Could not load account details'),
                trailing: IconButton(
                  onPressed: () => ref.invalidate(farmerIdentityProvider),
                  tooltip: 'Retry',
                  icon: const Icon(Icons.refresh),
                ),
              ),
            ),
            data: (farmer) => Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 26,
                      backgroundColor: AquaColors.brand,
                      child: Text(
                        _profileInitials(farmer.name),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            farmer.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Text(
                            '${farmer.farmName} · Farm workspace',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _editName,
                      tooltip: 'Edit your name',
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                _SettingsRow('Farm settings', Icons.water_outlined, () {}),
                _SettingsRow(
                  'Team & permissions',
                  Icons.groups_outlined,
                  () => context.push('/farmer/team'),
                ),
                _SettingsRow(
                  'Price & privacy settings',
                  Icons.lock_outline,
                  () {},
                ),
                _SettingsRow('Units', Icons.straighten_outlined, () {}),
                _SettingsRow('Language', Icons.translate, () {}),
                _SettingsRow(
                  'Notifications',
                  Icons.notifications_none,
                  () {},
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: signingOut ? null : _signOut,
            style: OutlinedButton.styleFrom(
              foregroundColor: AquaColors.danger,
              side: const BorderSide(color: AquaColors.danger),
            ),
            icon: signingOut
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.logout),
            label: Text(signingOut ? 'Logging out…' : 'Log out'),
          ),
        ],
      ),
    );
  }
}

String _profileInitials(String name) {
  final words = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList();
  if (words.isEmpty) return 'F';
  if (words.length == 1) {
    return words.first.substring(0, 1).toUpperCase();
  }
  return '${words.first.substring(0, 1)}${words.last.substring(0, 1)}'
      .toUpperCase();
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow(this.title, this.icon, this.onTap, {this.last = false});
  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final bool last;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border(
          bottom: last
              ? BorderSide.none
              : const BorderSide(color: AquaColors.line),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: AquaColors.brand),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const Icon(Icons.chevron_right),
        ],
      ),
    ),
  );
}

class AddPondScreen extends ConsumerStatefulWidget {
  const AddPondScreen({super.key});
  @override
  ConsumerState<AddPondScreen> createState() => _AddPondScreenState();
}

class _AddPondScreenState extends ConsumerState<AddPondScreen> {
  final name = TextEditingController();
  PondBoundary? boundary;
  bool busy = false;
  String? error;
  String? farmId;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> markBoundary() async {
    final result = await Navigator.of(context).push<PondBoundary>(
      MaterialPageRoute(
        builder: (_) =>
            PondBoundaryScreen(initialBoundary: boundary, pondName: name.text),
      ),
    );
    if (mounted && result != null) {
      setState(() {
        boundary = result;
        error = null;
      });
    }
  }

  Future<void> create() async {
    if (name.text.trim().isEmpty || farmId == null) {
      setState(() => error = 'Choose a farm and enter the pond name.');
      return;
    }
    if (boundary == null) {
      setState(
        () =>
            error = 'Mark your pond on the map and confirm its boundary first.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(appRepositoryProvider)
          .createPond(
            name: name.text.trim(),
            species: Species.vannamei,
            stockingDate: DateTime.now(),
            purchasedPl: 0,
            bonusPl: 0,
            boundary: boundary!,
            farmId: farmId,
            prepareOnly: true,
          );
      ref.invalidate(pondsProvider);
      if (mounted) context.pop();
    } catch (exception) {
      if (mounted) {
        setState(() => error = 'Pond could not be created: $exception');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final farms = ref.watch(seedFarmsProvider);
    final choices = farms.asData?.value ?? <FarmChoice>[];
    if (farmId == null && choices.length == 1) farmId = choices.single.id;
    return AquaPage(
      title: 'Create pond',
      eyebrow: 'Map now. Stock when ready.',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  if (farms.isLoading) const LinearProgressIndicator(),
                  if (farms.hasError) Text('Farms unavailable: ${farms.error}'),
                  if (choices.isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      key: ValueKey(farmId),
                      initialValue: farmId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Farm'),
                      items: choices
                          .map(
                            (f) => DropdownMenuItem(
                              value: f.id,
                              child: Text(f.name),
                            ),
                          )
                          .toList(),
                      onChanged: busy
                          ? null
                          : (v) => setState(() => farmId = v),
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextField(
                    controller: name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Pond name',
                      hintText: 'e.g. Pond G',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AquaColors.brandSoft,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: AquaColors.brand.withValues(alpha: .15),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              boundary == null
                                  ? Icons.map_outlined
                                  : Icons.check_circle,
                              color: boundary == null
                                  ? AquaColors.brand
                                  : AquaColors.success,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              boundary == null
                                  ? 'Pond Location'
                                  : 'Location selected',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AquaColors.brand,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          boundary == null
                              ? 'Find your pond on the satellite map and trace its outer edge. We’ll calculate the area.'
                              : 'Area: ${boundary!.areaAcres.toStringAsFixed(2)} acres · ${boundary!.points.length} boundary points',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AquaColors.brandStrong,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            key: const ValueKey('mark-pond-on-map'),
                            onPressed: busy ? null : markBoundary,
                            icon: Icon(
                              boundary == null
                                  ? Icons.add_location_alt_outlined
                                  : Icons.edit_location_alt_outlined,
                            ),
                            label: Text(
                              boundary == null
                                  ? 'Mark Pond on Map'
                                  : 'View / Edit Boundary',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Save your pond first. Then open Pond stocking to select a confirmed hatchery purchase or record PL from another supplier. No purchase is required for daily records.',
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      error!,
                      style: const TextStyle(
                        color: AquaColors.danger,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: busy || farmId == null ? null : create,
                    child: Text(busy ? 'Saving pond…' : 'Save Pond'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class TeamScreen extends ConsumerWidget {
  const TeamScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => AquaPage(
    title: 'Team & permissions',
    eyebrow: 'Farm access',
    actions: [
      IconButton(
        onPressed: () => showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (c) => const _InviteMemberSheet(),
        ),
        icon: const Icon(Icons.person_add_alt),
        tooltip: 'Invite member',
      ),
    ],
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const AttentionCard(
          title: 'Privacy by default',
          detail:
              'Managers can record operations, but financial dashboards and buyer data stay hidden unless the owner explicitly grants access.',
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Invite managers and workers securely',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 5),
                Text(
                  'Invitation codes expire after 7 days and only work for the mobile number selected by the owner.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 14),
                FilledButton.tonalIcon(
                  onPressed: () => showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    showDragHandle: true,
                    builder: (c) => const _InviteMemberSheet(),
                  ),
                  icon: const Icon(Icons.group_add_outlined),
                  label: const Text('Create invitation'),
                ),
              ],
            ),
          ),
        ),
        const SectionTitle('Access model'),
        const Card(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                _TeamRow('Owner', 'All ponds', 'Financials + market'),
                _TeamRow(
                  'Manager',
                  'Assigned/all ponds',
                  'Operations by default',
                ),
                _TeamRow('Worker', 'Assigned ponds', 'Entry only', last: true),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _TeamRow extends StatelessWidget {
  const _TeamRow(this.name, this.detail, this.permission, {this.last = false});
  final String name, detail, permission;
  final bool last;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 15),
    decoration: BoxDecoration(
      border: Border(
        bottom: last
            ? BorderSide.none
            : const BorderSide(color: AquaColors.line),
      ),
    ),
    child: Row(
      children: [
        CircleAvatar(
          backgroundColor: AquaColors.brandSoft,
          child: Text(
            name[0],
            style: const TextStyle(
              color: AquaColors.brand,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(detail, style: Theme.of(context).textTheme.bodyMedium),
            ],
          ),
        ),
        Flexible(
          child: Text(
            permission,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AquaColors.muted,
            ),
          ),
        ),
      ],
    ),
  );
}

class _InviteMemberSheet extends ConsumerStatefulWidget {
  const _InviteMemberSheet();
  @override
  ConsumerState<_InviteMemberSheet> createState() => _InviteMemberSheetState();
}

class _InviteMemberSheetState extends ConsumerState<_InviteMemberSheet> {
  final mobile = TextEditingController();
  String role = 'MANAGER';
  bool financials = false, market = false, busy = false;
  String? code, error;
  Future<void> create() async {
    setState(() => busy = true);
    try {
      final c = await ref
          .read(appRepositoryProvider)
          .createFarmInvitation(
            mobile: mobile.text.trim(),
            role: role,
            canViewFinancials: financials,
            canViewMarket: market,
          );
      if (mounted) setState(() => code = c);
    } catch (e) {
      if (mounted) {
        setState(() => error = 'Invitation could not be created: $e');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      0,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 24,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          code == null ? 'Invite team member' : 'Invitation ready',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 8),
        if (code != null) ...[
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AquaColors.successSoft,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                const Text(
                  'Share this code with the invited person',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  code!,
                  style: const TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'They must sign in with the invited mobile number. Code expires in 7 days.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AquaColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ] else ...[
          TextField(
            controller: mobile,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Member mobile number',
              hintText: '+91 98765 43210',
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: role,
            decoration: const InputDecoration(labelText: 'Role'),
            items: const [
              DropdownMenuItem(value: 'MANAGER', child: Text('Manager')),
              DropdownMenuItem(value: 'WORKER', child: Text('Worker')),
            ],
            onChanged: (v) => setState(() => role = v ?? role),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Can view farm financials'),
            subtitle: const Text('Off by default'),
            value: financials,
            onChanged: (v) => setState(() => financials = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Can use buyer marketplace'),
            subtitle: const Text('Off by default'),
            value: market,
            onChanged: (v) => setState(() => market = v),
          ),
          if (error != null)
            Text(
              error!,
              style: const TextStyle(
                color: AquaColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy ? null : create,
            child: Text(busy ? 'Creating…' : 'Create 7-day invitation'),
          ),
        ],
        if (code != null) ...[
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ],
    ),
  );
}

class FarmerDealScreen extends ConsumerStatefulWidget {
  const FarmerDealScreen({super.key, required this.buyerId});
  final String buyerId;
  @override
  ConsumerState<FarmerDealScreen> createState() => _FarmerDealScreenState();
}

class _FarmerDealScreenState extends ConsumerState<FarmerDealScreen> {
  final count = TextEditingController(text: '40');
  final price = TextEditingController();
  String? pondId;
  String paymentType = 'SPOT';
  bool sent = false;
  bool busy = false;
  String? error;

  Future<void> send() async {
    final countValue = double.tryParse(count.text);
    final priceValue = double.tryParse(price.text);
    if (pondId == null ||
        countValue == null ||
        countValue <= 0 ||
        priceValue == null ||
        priceValue <= 0) {
      setState(
        () => error = 'Choose a pond and enter a valid count and price.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(appRepositoryProvider)
          .createDeal(
            pondId: pondId!,
            buyerId: widget.buyerId,
            expectedCount: countValue,
            indicativePrice: priceValue,
            paymentType: paymentType,
          );
      ref.invalidate(farmerDealsProvider);
      if (mounted) setState(() => sent = true);
    } catch (exception) {
      if (mounted) {
        setState(() => error = 'Deal request could not be sent: $exception');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ponds =
        ref.watch(pondsProvider).asData?.value ?? const <PondSummary>[];
    final buyers =
        ref.watch(buyersProvider).asData?.value ?? const <BuyerSummary>[];
    final buyer = buyers.where((item) => item.id == widget.buyerId).firstOrNull;
    pondId ??= ponds.firstOrNull?.id;
    if (price.text.isEmpty && buyer?.prices.isNotEmpty == true) {
      price.text = buyer!.prices.values.first.toStringAsFixed(0);
    }
    return AquaPage(
      title: sent ? 'Request sent' : 'Request buyer',
      eyebrow:
          '${buyer?.companyName ?? 'Verified buyer'} · ${buyer == null ? 'Marketplace' : '${buyer.rating.toStringAsFixed(1)} ★'}',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (sent) ...[
            AttentionCard(
              title: 'Waiting for buyer confirmation',
              detail:
                  '${ponds.where((pond) => pond.id == pondId).firstOrNull?.name ?? 'The pond'} is now protected by the single-active-buyer rule. You can still browse other offers.',
            ),
            const SizedBox(height: 12),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: pondId,
                    decoration: const InputDecoration(labelText: 'Pond'),
                    items: ponds
                        .map(
                          (pond) => DropdownMenuItem(
                            value: pond.id,
                            child: Text('${pond.name} · DOC ${pond.doc}'),
                          ),
                        )
                        .toList(),
                    onChanged: sent
                        ? null
                        : (value) => setState(() => pondId = value),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: count,
                    enabled: !sent,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Expected count',
                      suffixText: 'shrimp/kg',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: price,
                    enabled: !sent,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Indicative price',
                      prefixText: '₹ ',
                      suffixText: '/kg',
                      helperText: 'Stored as an immutable deal snapshot',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: paymentType,
                    decoration: const InputDecoration(
                      labelText: 'Payment terms',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'SPOT',
                        child: Text('Spot payment'),
                      ),
                      DropdownMenuItem(
                        value: 'DELAYED',
                        child: Text('Delayed payment'),
                      ),
                      DropdownMenuItem(
                        value: 'BOTH',
                        child: Text('Both / to be finalized'),
                      ),
                    ],
                    onChanged: sent
                        ? null
                        : (value) => setState(
                            () => paymentType = value ?? paymentType,
                          ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      error!,
                      style: const TextStyle(
                        color: AquaColors.danger,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (!sent)
                    FilledButton(
                      onPressed: busy || ponds.isEmpty ? null : send,
                      child: Text(busy ? 'Sending…' : 'Send deal request'),
                    )
                  else
                    OutlinedButton(
                      onPressed: () => context.go('/farmer/activity'),
                      child: const Text('View deal activity'),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class HarvestScreen extends ConsumerStatefulWidget {
  const HarvestScreen({super.key, required this.harvestId});
  final String harvestId;
  @override
  ConsumerState<HarvestScreen> createState() => _HarvestScreenState();
}

class _HarvestScreenState extends ConsumerState<HarvestScreen> {
  final count = TextEditingController();
  final weight = TextEditingController();
  final price = TextEditingController();
  final notes = TextEditingController();
  bool busy = false;
  bool submitted = false;
  String? message;

  Future<void> submit() async {
    final countValue = double.tryParse(count.text);
    final weightValue = double.tryParse(weight.text);
    final priceValue = double.tryParse(price.text);
    if (countValue == null ||
        countValue <= 0 ||
        weightValue == null ||
        weightValue <= 0 ||
        priceValue == null ||
        priceValue <= 0) {
      setState(
        () => message = 'Count, weight and price must all be positive numbers.',
      );
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await ref
          .read(appRepositoryProvider)
          .submitHarvest(
            harvestId: widget.harvestId,
            count: countValue,
            weightKg: weightValue,
            pricePerKg: priceValue,
            notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
          );
      ref.invalidate(farmerHarvestsProvider);
      if (mounted) {
        setState(() {
          submitted = true;
          message =
              'Your measurement is saved. The server will compare both parties independently.';
        });
      }
    } catch (exception) {
      if (mounted) setState(() => message = 'Submission failed: $exception');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> accept() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await ref
          .read(appRepositoryProvider)
          .acceptHarvest(harvestId: widget.harvestId);
      ref.invalidate(farmerHarvestsProvider);
      if (mounted) {
        setState(
          () => message =
              'Finalization accepted. Revenue posts only after both parties confirm.',
        );
      }
    } catch (exception) {
      if (mounted) setState(() => message = 'Finalization failed: $exception');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final harvests =
        ref.watch(farmerHarvestsProvider).asData?.value ??
        const <HarvestSummary>[];
    final harvest = harvests
        .where((item) => item.id == widget.harvestId)
        .firstOrNull;
    final canFinalize =
        harvest?.status == 'MATCHED' ||
        harvest?.status == 'AWAITING_FINAL_ACCEPTANCE';
    return AquaPage(
      title: 'Harvest reconciliation',
      eyebrow: harvest == null
          ? 'Independent farmer measurement'
          : '${harvest.pondName} · ${harvest.counterparty}',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AttentionCard(
            title: canFinalize
                ? 'Measurements match'
                : 'Enter only your measured values',
            detail: canFinalize
                ? 'Review the matched submission, then accept finalization. Revenue posts after both confirmations.'
                : 'The buyer cannot edit your submission and you cannot edit theirs. The server reconciles both records.',
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextField(
                    controller: count,
                    enabled: !canFinalize,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Count',
                      suffixText: 'shrimp/kg',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: weight,
                    enabled: !canFinalize,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Total harvested weight',
                      suffixText: 'kg',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: price,
                    enabled: !canFinalize,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Agreed price',
                      prefixText: '₹ ',
                      suffixText: '/kg',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: notes,
                    enabled: !canFinalize,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Notes (optional)',
                    ),
                  ),
                  if (message != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      message!,
                      style: TextStyle(
                        color:
                            message!.contains('failed') ||
                                message!.startsWith('Count')
                            ? AquaColors.danger
                            : AquaColors.success,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: busy
                          ? null
                          : canFinalize
                          ? accept
                          : submit,
                      child: Text(
                        busy
                            ? 'Saving…'
                            : canFinalize
                            ? 'Accept finalization'
                            : submitted
                            ? 'Update my submission'
                            : 'Submit harvest details',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SeedAgreementScreen extends ConsumerStatefulWidget {
  const SeedAgreementScreen({super.key, required this.agreementId});
  final String agreementId;
  @override
  ConsumerState<SeedAgreementScreen> createState() =>
      _SeedAgreementScreenState();
}

class _SeedAgreementScreenState extends ConsumerState<SeedAgreementScreen> {
  bool busy = false;
  String? message;

  Future<void> confirm() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await ref
          .read(appRepositoryProvider)
          .confirmSeedAgreement(agreementId: widget.agreementId);
      ref.invalidate(seedAgreementsProvider);
      if (mounted) {
        setState(
          () => message =
              'Your confirmation was recorded. The agreement locks after both parties confirm.',
        );
      }
    } catch (exception) {
      if (mounted) setState(() => message = 'Confirmation failed: $exception');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final agreements =
        ref.watch(seedAgreementsProvider).asData?.value ??
        const <SeedAgreementSummary>[];
    final agreement = agreements
        .where((item) => item.id == widget.agreementId)
        .firstOrNull;
    final total = (agreement?.purchasedSeed ?? 0) + (agreement?.bonusSeed ?? 0);
    return AquaPage(
      title: 'PL purchase',
      eyebrow: agreement?.counterparty ?? 'Verified hatchery purchase',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  _RecordRow(
                    title: 'Species',
                    detail: 'Confirmed source',
                    value: agreement == null
                        ? '—'
                        : agreement.species == Species.vannamei
                        ? 'Vannamei'
                        : 'Tiger',
                  ),
                  _RecordRow(
                    title: 'Purchased PL',
                    detail: 'PL',
                    value: NumberFormat.decimalPattern(
                      'en_IN',
                    ).format(agreement?.purchasedSeed ?? 0),
                  ),
                  _RecordRow(
                    title: 'Bonus PL',
                    detail: 'PL',
                    value: NumberFormat.decimalPattern(
                      'en_IN',
                    ).format(agreement?.bonusSeed ?? 0),
                  ),
                  _RecordRow(
                    title: 'Total received',
                    detail: 'Derived',
                    value: NumberFormat.decimalPattern('en_IN').format(total),
                  ),
                  _RecordRow(
                    title: 'Status',
                    detail: 'Both parties confirm independently',
                    value: agreement?.status ?? '—',
                    last: true,
                  ),
                ],
              ),
            ),
          ),
          if (message != null) ...[
            const SizedBox(height: 12),
            Text(
              message!,
              style: TextStyle(
                color: message!.startsWith('Confirmation failed')
                    ? AquaColors.danger
                    : AquaColors.success,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy || agreement?.status == 'CONFIRMED'
                ? null
                : confirm,
            child: Text(
              busy
                  ? 'Confirming…'
                  : agreement?.status == 'CONFIRMED'
                  ? 'Agreement confirmed'
                  : 'Confirm agreement',
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: agreement?.status == 'CONFIRMED'
                ? () => _allocateSeed(context, agreement!, total)
                : null,
            child: const Text('Stock a pond'),
          ),
        ],
      ),
    );
  }

  void _allocateSeed(
    BuildContext context,
    SeedAgreementSummary agreement,
    int total,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SeedAllocationSheet(agreement: agreement, total: total),
    );
  }
}

class _SeedAllocationSheet extends ConsumerStatefulWidget {
  const _SeedAllocationSheet({required this.agreement, required this.total});
  final SeedAgreementSummary agreement;
  final int total;
  @override
  ConsumerState<_SeedAllocationSheet> createState() =>
      _SeedAllocationSheetState();
}

class _SeedAllocationSheetState extends ConsumerState<_SeedAllocationSheet> {
  final quantity = TextEditingController();
  String? pondId;
  bool busy = false;
  String? error;

  Future<void> allocate() async {
    final amount = int.tryParse(quantity.text);
    if (pondId == null ||
        amount == null ||
        amount <= 0 ||
        amount > widget.total) {
      setState(
        () =>
            error = 'Choose a pond and enter a quantity up to ${widget.total}.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(appRepositoryProvider)
          .allocateSeed(
            agreementId: widget.agreement.id,
            pondId: pondId!,
            quantity: amount,
          );
      if (mounted) Navigator.pop(context);
    } catch (exception) {
      if (mounted) setState(() => error = 'Allocation failed: $exception');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ponds =
        ref.watch(pondsProvider).asData?.value ?? const <PondSummary>[];
    pondId ??= ponds.firstOrNull?.id;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Allocate seed to pond',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'You can split a confirmed agreement across several ponds. The server prevents over-allocation.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 18),
          DropdownButtonFormField<String>(
            initialValue: pondId,
            decoration: const InputDecoration(labelText: 'Pond'),
            items: ponds
                .map(
                  (pond) =>
                      DropdownMenuItem(value: pond.id, child: Text(pond.name)),
                )
                .toList(),
            onChanged: (value) => setState(() => pondId = value),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: quantity,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'PL for this pond',
              helperText:
                  "Agreement total: ${NumberFormat.decimalPattern('en_IN').format(widget.total)}",
            ),
          ),
          if (error != null) ...[
            const SizedBox(height: 10),
            Text(
              error!,
              style: const TextStyle(
                color: AquaColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: busy || ponds.isEmpty ? null : allocate,
            child: Text(busy ? 'Allocating…' : 'Allocate seed'),
          ),
        ],
      ),
    );
  }
}
