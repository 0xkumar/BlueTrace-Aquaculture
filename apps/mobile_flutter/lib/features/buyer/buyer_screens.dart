import '../../core/widgets/session_draft.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/data/app_repository.dart';
import '../../core/models/models.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/role_nav.dart';
import '../../core/widgets/form_control_design.dart';

final buyerDealsProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).buyerDeals(),
);
final harvestsProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).harvests(),
);

class BuyerHomeScreen extends ConsumerWidget {
  const BuyerHomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => AquaPage(
    title: 'Buyer home',
    eyebrow: 'Daily pricing · commitments · purchases',
    bottomNavigationBar: const RoleNav(role: 'buyer', index: 0),
    child: RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(buyerDealsProvider);
        ref.invalidate(harvestsProvider);
        await Future.wait([
          ref.read(buyerDealsProvider.future),
          ref.read(harvestsProvider.future),
        ]);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AquaColors.brandSoft, AquaColors.mist],
              ),
              border: Border.all(color: AquaColors.line, width: 1.25),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _LightEyebrow('Today’s price board'),
                const Text(
                  'Keep prices current',
                  style: TextStyle(
                    color: AquaColors.ink,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Publish only counts you are buying today.',
                  style: TextStyle(color: AquaColors.muted),
                ),
                const SizedBox(height: 14),
                FilledButton.tonal(
                  onPressed: () => context.go('/buyer/prices'),
                  child: const Text('Open price board'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ref
              .watch(buyerDealsProvider)
              .when(
                data: (deals) {
                  final pending = deals
                      .where((d) => d.status == 'REQUESTED')
                      .length;
                  return pending > 0
                      ? AttentionCard(
                          title:
                              '$pending farmer request${pending == 1 ? '' : 's'} waiting',
                          detail:
                              'Review the pond, count, price and payment terms before accepting.',
                          onTap: () => context.go('/buyer/deals'),
                        )
                      : const AttentionCard(
                          title: 'No pending requests',
                          detail: 'New farmer deal requests will appear here.',
                        );
                },
                loading: () => const LinearProgressIndicator(),
                error: (_, _) => const AttentionCard(
                  title: 'Could not refresh requests',
                  detail: 'Pull down to retry.',
                ),
              ),
          const SectionTitle('At a glance'),
          Row(
            children: [
              Expanded(
                child: ref
                    .watch(buyerDealsProvider)
                    .when(
                      data: (d) => MetricCard(
                        label: 'Active deals',
                        value:
                            '${d.where((x) => ['REQUESTED', 'CONFIRMED', 'HARVESTING', 'RECONCILIATION'].contains(x.status)).length}',
                        detail: 'Current commitments',
                      ),
                      loading: () => const MetricCard(
                        label: 'Active deals',
                        value: '—',
                        detail: 'Loading',
                      ),
                      error: (_, _) => const MetricCard(
                        label: 'Active deals',
                        value: '—',
                        detail: 'Unavailable',
                      ),
                    ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ref
                    .watch(harvestsProvider)
                    .when(
                      data: (h) => MetricCard(
                        label: 'Harvest actions',
                        value:
                            '${h.where((x) => x.status != 'COMPLETED').length}',
                        detail: 'Open reconciliation',
                      ),
                      loading: () => const MetricCard(
                        label: 'Harvest actions',
                        value: '—',
                        detail: 'Loading',
                      ),
                      error: (_, _) => const MetricCard(
                        label: 'Harvest actions',
                        value: '—',
                        detail: 'Unavailable',
                      ),
                    ),
              ),
            ],
          ),
          const SectionTitle('Recent deal activity'),
          ref
              .watch(buyerDealsProvider)
              .when(
                data: (deals) => deals.isEmpty
                    ? const EmptyState(
                        title: 'No deals yet',
                        detail:
                            'Farmer requests will appear here after they choose your published offer.',
                      )
                    : Card(
                        child: Column(
                          children: [
                            for (final d in deals.take(4)) _DealListTile(d),
                          ],
                        ),
                      ),
                loading: () => const LinearProgressIndicator(),
                error: (e, _) =>
                    EmptyState(title: 'Deals unavailable', detail: '$e'),
              ),
        ],
      ),
    ),
  );
}

class _LightEyebrow extends StatelessWidget {
  const _LightEyebrow(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: .6,
      color: AquaColors.muted,
    ),
  );
}

class _DealListTile extends StatelessWidget {
  const _DealListTile(this.deal);
  final DealSummary deal;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
    title: Text(
      '${deal.pondName} · Count ${deal.count.toStringAsFixed(0)}',
      style: const TextStyle(fontWeight: FontWeight.w700),
    ),
    subtitle: Text(
      '${deal.counterparty} · ₹${deal.price.toStringAsFixed(0)}/kg',
    ),
    trailing: StatusChip(
      deal.status,
      tone: deal.status == 'REQUESTED'
          ? 'warning'
          : deal.status == 'COMPLETED'
          ? 'success'
          : 'neutral',
    ),
    onTap: () => context.push('/buyer/deal/${deal.id}'),
  );
}

class BuyerPricesScreen extends ConsumerStatefulWidget {
  const BuyerPricesScreen({super.key});
  @override
  ConsumerState<BuyerPricesScreen> createState() => _BuyerPricesScreenState();
}

class _BuyerPricesScreenState extends ConsumerState<BuyerPricesScreen>
    with SessionDraftMixin<BuyerPricesScreen> {
  @override
  String get sessionDraftKey => 'buyer/prices';
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<Species>(
      'species',
      () => species,
      (value) => species = value,
    ),
    SessionDraftValue<Map<int, double?>>(
      'prices',
      () => Map<int, double?>.of(prices),
      (value) {
        prices
          ..clear()
          ..addAll(value);
      },
    ),
  ];

  final priceControllers = <String, TextEditingController>{};
  @override
  Map<String, TextEditingController> get sessionDraftControllers =>
      priceControllers;
  @override
  void initState() {
    super.initState();
    for (final c in counts) {
      priceControllers['$c'] = TextEditingController(
        text: prices[c]?.toStringAsFixed(0) ?? '',
      );
    }
  }

  @override
  void dispose() {
    for (final c in priceControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  final counts = [30, 40, 50, 60, 70, 80, 90, 100];
  final prices = <int, double?>{40: 410, 50: 365, 60: 330};
  Species species = Species.vannamei;
  bool published = false;
  bool busy = false;
  String? error;

  Future<void> publish() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await submitSessionDraft(
        () => ref
            .read(appRepositoryProvider)
            .publishBuyerPrices(
              species: species,
              prices: {for (final c in counts) c: prices[c]},
            ),
      );
      clearSessionDraft();
      if (mounted) setState(() => published = true);
    } catch (e) {
      if (mounted) setState(() => error = 'Prices could not be published: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AquaPage(
    title: 'Today’s prices',
    eyebrow: 'Count-wise price per kg',
    bottomNavigationBar: const RoleNav(role: 'buyer', index: 1),
    actions: [
      Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Center(
          child: StatusChip(
            published ? 'Published' : 'Draft',
            tone: published ? 'success' : 'warning',
          ),
        ),
      ),
    ],
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Vannamei prices',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                for (final c in counts)
                  _PriceEditRow(
                    count: c,
                    controller: priceControllers['$c']!,
                    value: prices[c],
                    onChanged: (v) => setState(() {
                      prices[c] = v;
                      published = false;
                    }),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Leave a count blank when you are not buying it. Farmers see the publication timestamp so stale offers are obvious.',
          style: Theme.of(context).textTheme.bodyMedium,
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
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: busy ? null : publish,
          icon: const Icon(Icons.publish_outlined),
          label: Text(busy ? 'Publishing…' : 'Publish today’s prices'),
        ),
      ],
    ),
  );
}

class _PriceEditRow extends StatefulWidget {
  const _PriceEditRow({
    required this.count,
    required this.controller,
    required this.value,
    required this.onChanged,
  });
  final int count;
  final TextEditingController controller;
  final double? value;
  final ValueChanged<double?> onChanged;
  @override
  State<_PriceEditRow> createState() => _PriceEditRowState();
}

class _PriceEditRowState extends State<_PriceEditRow> {
  TextEditingController get controller => widget.controller;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: AquaColors.line)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            'Count ${widget.count}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        SizedBox(
          width: 136,
          child: TextField(
            style: FormControlDesign.value,
            controller: controller,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.right,
            decoration: const InputDecoration(
              prefixText: '₹ ',
              suffixText: '/kg',
              isDense: true,
              hintText: 'Unavailable',
            ),
            onChanged: (v) => widget.onChanged(double.tryParse(v)),
          ),
        ),
      ],
    ),
  );
}

class BuyerDealsScreen extends ConsumerWidget {
  const BuyerDealsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => AquaPage(
    title: 'Deals',
    eyebrow: 'Requests & commitments',
    bottomNavigationBar: const RoleNav(role: 'buyer', index: 2),
    child: ref
        .watch(buyerDealsProvider)
        .when(
          data: (deals) => RefreshIndicator(
            onRefresh: () => ref.refresh(buyerDealsProvider.future),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const AttentionCard(
                  title: 'Commitment rule',
                  detail:
                      'Accept only after confirming count, price and payment terms. The server locks a pond to one active buyer commitment.',
                ),
                const SizedBox(height: 12),
                if (deals.isEmpty)
                  const EmptyState(
                    title: 'No deals',
                    detail:
                        'There are no active or historical deal requests yet.',
                  )
                else
                  for (final d in deals) Card(child: _DealListTile(d)),
              ],
            ),
          ),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('$e')),
        ),
  );
}

class BuyerDealDetailScreen extends ConsumerStatefulWidget {
  const BuyerDealDetailScreen({super.key, required this.dealId});
  final String dealId;
  @override
  ConsumerState<BuyerDealDetailScreen> createState() =>
      _BuyerDealDetailScreenState();
}

class _BuyerDealDetailScreenState extends ConsumerState<BuyerDealDetailScreen> {
  bool busy = false;
  String? result;
  Future<void> respond(bool accept) async {
    setState(() => busy = true);
    try {
      await ref
          .read(appRepositoryProvider)
          .respondDeal(dealId: widget.dealId, accept: accept);
      ref.invalidate(buyerDealsProvider);
      if (mounted) {
        setState(
          () => result = accept
              ? 'Deal confirmed. The farmer has been committed to this buyer for the pond.'
              : 'Deal declined.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => result = 'Could not update the deal: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final deals =
        ref.watch(buyerDealsProvider).asData?.value ?? const <DealSummary>[];
    DealSummary? deal;
    for (final item in deals) {
      if (item.id == widget.dealId) {
        deal = item;
        break;
      }
    }
    return AquaPage(
      title: deal?.status == 'CONFIRMED' ? 'Deal confirmed' : 'Farmer request',
      eyebrow: deal?.counterparty ?? 'Buyer deal',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (result != null) ...[
            AttentionCard(
              title: result!.startsWith('Could')
                  ? 'Action failed'
                  : 'Deal updated',
              detail: result!,
            ),
            const SizedBox(height: 12),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  _ValueRow('Pond', deal?.pondName ?? 'Loading…'),
                  _ValueRow(
                    'Expected count',
                    deal == null ? '—' : deal.count.toStringAsFixed(0),
                  ),
                  _ValueRow(
                    'Indicative price',
                    deal == null ? '—' : '₹${deal.price.toStringAsFixed(0)}/kg',
                  ),
                  _ValueRow('State', deal?.status ?? '—', last: true),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (deal?.status == 'REQUESTED')
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: busy ? null : () => respond(false),
                    child: const Text('Decline'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: busy ? null : () => respond(true),
                    child: Text(busy ? 'Saving…' : 'Accept deal'),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class BuyerPurchasesScreen extends ConsumerWidget {
  const BuyerPurchasesScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => AquaPage(
    title: 'Purchases',
    eyebrow: 'Harvest reconciliation & history',
    bottomNavigationBar: const RoleNav(role: 'buyer', index: 3),
    child: ref
        .watch(harvestsProvider)
        .when(
          data: (items) => RefreshIndicator(
            onRefresh: () => ref.refresh(harvestsProvider.future),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (items.where((h) => h.status != 'COMPLETED').isNotEmpty)
                  const AttentionCard(
                    title: 'Harvest action required',
                    detail:
                        'Open transactions need your independent measurement or final confirmation.',
                  ),
                const SizedBox(height: 12),
                if (items.isEmpty)
                  const EmptyState(
                    title: 'No purchases yet',
                    detail: 'Confirmed harvests will appear here.',
                  )
                else
                  for (final h in items)
                    Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(16),
                        title: Text(
                          h.pondName,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text('${h.harvestDate} · ${h.counterparty}'),
                        trailing: StatusChip(
                          h.status,
                          tone: h.status == 'COMPLETED'
                              ? 'success'
                              : h.status == 'MISMATCH'
                              ? 'warning'
                              : 'neutral',
                        ),
                        onTap: () => context.push('/buyer/harvest/${h.id}'),
                      ),
                    ),
              ],
            ),
          ),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('$e')),
        ),
  );
}

class BuyerHarvestScreen extends ConsumerStatefulWidget {
  const BuyerHarvestScreen({super.key, required this.harvestId});
  final String harvestId;
  @override
  ConsumerState<BuyerHarvestScreen> createState() => _BuyerHarvestScreenState();
}

class _BuyerHarvestScreenState extends ConsumerState<BuyerHarvestScreen>
    with SessionDraftMixin<BuyerHarvestScreen> {
  @override
  String get sessionDraftKey => 'buyer/harvest/${widget.harvestId}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'count': count,
    'weight': weight,
    'price': price,
    'notes': notes,
  };

  final count = TextEditingController(),
      weight = TextEditingController(),
      price = TextEditingController(),
      notes = TextEditingController();
  bool busy = false;
  String? message;
  Future<void> submit() async {
    final c = double.tryParse(count.text),
        w = double.tryParse(weight.text),
        p = double.tryParse(price.text);
    if (c == null || w == null || p == null || c <= 0 || w <= 0 || p <= 0) {
      setState(
        () => message = 'Count, weight and price must all be positive numbers.',
      );
      return;
    }
    setState(() => busy = true);
    try {
      await submitSessionDraft(
        () => ref
            .read(appRepositoryProvider)
            .submitHarvest(
              harvestId: widget.harvestId,
              count: c,
              weightKg: w,
              pricePerKg: p,
              notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
            ),
      );
      clearSessionDraft();
      ref.invalidate(harvestsProvider);
      if (mounted) {
        setState(
          () => message =
              'Submitted. The server will compare both parties independently.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => message = 'Submission failed: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AquaPage(
    title: 'Submit harvest',
    eyebrow: 'Independent buyer measurement',
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const AttentionCard(
          title: 'Enter only your own measured values',
          detail:
              'The farmer cannot edit your submission and you cannot edit theirs. The server reconciles both records.',
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                TextField(
                  style: FormControlDesign.value,
                  controller: count,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Count'),
                ),
                const SizedBox(height: 12),
                TextField(
                  style: FormControlDesign.value,
                  controller: weight,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Total weight',
                    suffixText: 'kg',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  style: FormControlDesign.value,
                  controller: price,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Agreed price',
                    prefixText: '₹ ',
                    suffixText: '/kg',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  style: FormControlDesign.value,
                  controller: notes,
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
                      color: message!.startsWith('Submission failed')
                          ? AquaColors.danger
                          : AquaColors.muted,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: busy ? null : submit,
                  child: Text(busy ? 'Submitting…' : 'Submit harvest details'),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class BuyerProfileScreen extends StatelessWidget {
  const BuyerProfileScreen({super.key});
  @override
  Widget build(BuildContext context) => AquaPage(
    title: 'Business profile',
    eyebrow: 'Buyer',
    bottomNavigationBar: const RoleNav(role: 'buyer', index: 4),
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Buyer profile',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  'Business details, species purchased, payment options and verification status.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 14),
                const _ValueRow('Verification', 'Managed by platform review'),
                const _ValueRow('Marketplace contact', 'Business number only'),
                const _ValueRow(
                  'Reviews',
                  'Transaction-backed only',
                  last: true,
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _ValueRow extends StatelessWidget {
  const _ValueRow(this.label, this.value, {this.last = false});
  final String label, value;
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
          child: Text(label, style: const TextStyle(color: AquaColors.muted)),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}
