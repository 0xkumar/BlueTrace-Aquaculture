import '../../core/data/farm_workspace.dart';
import '../../core/widgets/session_draft.dart';
import '../../core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../app/theme.dart';
import '../../core/config/app_config.dart';
import '../../core/data/seed_repository.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/models/models.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/role_nav.dart';
import 'farmer_screens.dart'
    show
        pondsProvider,
        hatcheriesProvider,
        seedAgreementsProvider,
        pondInsightsProvider;
import '../../core/widgets/form_control_design.dart';

String pl(num value) => NumberFormat.decimalPattern('en_IN').format(value);
String money(num value) => NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 2,
).format(value);

void refreshSeed(WidgetRef ref, {String? pondId}) {
  ref.read(storeConsumptionRevisionProvider.notifier).changed();
  ref.invalidate(seedPurchasesProvider);
  ref.invalidate(farmSeedPurchasesProvider);
  ref.invalidate(seedAgreementsProvider);
  ref.invalidate(pondsProvider);
  if (pondId != null) {
    ref.invalidate(seedStocksProvider(pondId));
    ref.invalidate(pondInsightsProvider(pondId));
  } else {
    ref.invalidate(pondInsightsProvider);
  }
}

class SeedPurchasesScreen extends ConsumerWidget {
  const SeedPurchasesScreen({super.key, this.hatchery = false});
  final bool hatchery;
  @override
  Widget build(BuildContext context, WidgetRef ref) => AquaPage(
    title: hatchery ? 'Purchase requests' : 'My PL purchases',
    eyebrow: hatchery
        ? 'Confirm what the farmer collected'
        : 'From hatchery to pond',
    actions: [
      IconButton(
        onPressed: () => ref.invalidate(
          (hatchery ? seedPurchasesProvider : farmSeedPurchasesProvider),
        ),
        icon: const Icon(Icons.refresh),
        tooltip: 'Refresh purchases',
      ),
    ],
    bottomNavigationBar: hatchery
        ? const RoleNav(role: 'hatchery', index: 2)
        : null,
    child: RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(
          (hatchery ? seedPurchasesProvider : farmSeedPurchasesProvider),
        );
        await ref.read(
          (hatchery ? seedPurchasesProvider : farmSeedPurchasesProvider).future,
        );
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!hatchery) ...[
            const _SeedIntro(
              icon: Icons.egg_alt_outlined,
              title: 'One purchase. Every pond traced.',
              detail:
                  'Choose from listed government-registered hatcheries known for quality PL. Record the purchase once and trace the PL into your ponds.',
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => context.push('/farmer/seed-purchase/new'),
              icon: const Icon(Icons.add),
              label: const Text('Record PL purchase'),
            ),
            const SizedBox(height: 18),
          ],
          ref
              .watch(
                (hatchery ? seedPurchasesProvider : farmSeedPurchasesProvider),
              )
              .when(
                data: (rows) => Column(
                  children: [
                    if (rows.isEmpty)
                      const EmptyState(
                        title: 'No purchases yet',
                        detail:
                            'Purchase requests and hatchery responses will appear here. You can still record feed and applications without a purchase.',
                      ),
                    for (final p in rows)
                      Card(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () => context.push(
                            '${hatchery ? '/hatchery/agreement' : '/farmer/seed-agreement'}/${p.id}',
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  hatchery
                                      ? '${p.farmerName} · ${p.farmName}'
                                      : p.hatchery,
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '${pl(p.purchased + p.bonus)} PL · ${p.species == Species.tiger ? 'Tiger' : 'Vannamei'}',
                                ),
                                Text(
                                  hatchery
                                      ? 'Collected ${p.date} · ${p.amount == null ? 'Price not recorded' : money(p.amount!)}'
                                      : '${p.farmName} · Collected ${p.date}',
                                  style: const TextStyle(
                                    color: AquaColors.muted,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                StatusChip(
                                  p.label,
                                  tone: p.status == 'CONFIRMED'
                                      ? 'success'
                                      : 'warning',
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => _SeedError(
                  '$e',
                  () => ref.invalidate(
                    (hatchery
                        ? seedPurchasesProvider
                        : farmSeedPurchasesProvider),
                  ),
                ),
              ),
        ],
      ),
    ),
  );
}

Future<HatcherySummary?> pickHatchery(BuildContext context) =>
    showModalBottomSheet<HatcherySummary>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const HatcheryPicker(),
    );

class HatcheryPicker extends ConsumerStatefulWidget {
  const HatcheryPicker({super.key});
  @override
  ConsumerState<HatcheryPicker> createState() => _HatcheryPickerState();
}

class _HatcheryPickerState extends ConsumerState<HatcheryPicker>
    with SessionDraftMixin<HatcheryPicker> {
  @override
  String get sessionDraftKey => 'picker/hatchery';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'draftSearch': draftSearch,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String>('query', () => query, (value) => query = value),
  ];

  final draftSearch = TextEditingController();

  String query = '';
  @override
  void dispose() {
    draftSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .78,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Choose hatchery',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 6),
            const Text(
              'Tap a listed hatchery. Its details fill automatically.',
            ),
            const SizedBox(height: 16),
            TextField(
              style: FormControlDesign.value,
              controller: draftSearch,
              decoration: FormControlDesign.search(
                const InputDecoration(
                  labelText: 'Search hatchery or location',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              onChanged: (v) => setState(() => query = v.toLowerCase().trim()),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ref
                  .watch(hatcheriesProvider)
                  .when(
                    data: (all) {
                      final rows = all
                          .where(
                            (h) => '${h.companyName} ${h.location}'
                                .toLowerCase()
                                .contains(query),
                          )
                          .toList();
                      return rows.isEmpty
                          ? const EmptyState(
                              title: 'No matching hatcheries',
                              detail:
                                  'Try another name or town. Purchases from unlisted suppliers can be recorded directly in your pond.',
                            )
                          : ListView(
                              children: [
                                for (final h in rows)
                                  Card(
                                    child: ListTile(
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 8,
                                          ),
                                      leading: const CircleAvatar(
                                        backgroundColor: AquaColors.brandSoft,
                                        child: Icon(
                                          Icons.egg_alt_outlined,
                                          color: AquaColors.brand,
                                        ),
                                      ),
                                      title: Text(h.companyName),
                                      subtitle: Text(
                                        '${h.location}\nListed hatchery · ${h.mobile}',
                                      ),
                                      isThreeLine: true,
                                      trailing: const Icon(Icons.chevron_right),
                                      onTap: () => Navigator.pop(context, h),
                                    ),
                                  ),
                              ],
                            );
                    },
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => _SeedError(
                      '$e',
                      () => ref.invalidate(hatcheriesProvider),
                    ),
                  ),
            ),
          ],
        ),
      ),
    ),
  );
}

class NewSeedPurchaseScreen extends ConsumerStatefulWidget {
  const NewSeedPurchaseScreen({super.key, this.hatcheryId});
  final String? hatcheryId;
  @override
  ConsumerState<NewSeedPurchaseScreen> createState() =>
      _NewSeedPurchaseScreenState();
}

class _NewSeedPurchaseScreenState extends ConsumerState<NewSeedPurchaseScreen>
    with SessionDraftMixin<NewSeedPurchaseScreen> {
  @override
  String get sessionDraftKey =>
      'seed/purchase/new/${widget.hatcheryId ?? 'all'}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'purchased': purchased,
    'bonus': bonus,
    'price': price,
    'batch': batch,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<FarmChoice?>('farm', () => farm, (value) => farm = value),
    SessionDraftValue<HatcherySummary?>(
      'hatchery',
      () => hatchery,
      (value) => hatchery = value,
    ),
    SessionDraftValue<Species>(
      'species',
      () => species,
      (value) => species = value,
    ),
    SessionDraftValue<String>(
      'priceUnit',
      () => priceUnit,
      (value) => priceUnit = value,
    ),
    SessionDraftValue<DateTime>('date', () => date, (value) => date = value),
    SessionDraftValue<String>('key', () => key, (value) => key = value),
  ];

  final purchased = TextEditingController(),
      bonus = TextEditingController(text: '0'),
      price = TextEditingController(),
      batch = TextEditingController();
  FarmChoice? farm;
  HatcherySummary? hatchery;
  Species species = Species.vannamei;
  String priceUnit = 'PER_1000_PL';
  DateTime date = DateTime.now();
  String key = const Uuid().v4();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    purchased.dispose();
    bonus.dispose();
    price.dispose();
    batch.dispose();
    super.dispose();
  }

  void selectHatchery(HatcherySummary h) {
    hatchery = h;
    species = Species.vannamei;
  }

  Future<void> save() async {
    final priceText = price.text.trim();
    final p = int.tryParse(purchased.text.replaceAll(',', '').trim()),
        b = int.tryParse(bonus.text.replaceAll(',', '').trim()),
        amount = priceText.isEmpty ? null : double.tryParse(priceText);
    if (farm == null ||
        hatchery == null ||
        p == null ||
        b == null ||
        (priceText.isNotEmpty && amount == null)) {
      setState(
        () => error =
            'Choose your farm and hatchery, then enter the collected PL. Price is optional.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final id = await submitSessionDraft(
        () => ref
            .read(seedRepositoryProvider)
            .request(
              farm: farm!,
              hatchery: hatchery!,
              species: species,
              purchased: p,
              bonus: b,
              price: amount,
              priceUnit: priceUnit,
              date: date,
              batch: batch.text,
              key: key,
            ),
      );
      clearSessionDraft();
      refreshSeed(ref);
      if (mounted) context.pushReplacement('/farmer/seed-agreement/$id');
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final farms = ref.watch(currentFarmChoicesProvider);
    final hatcheries = ref.watch(hatcheriesProvider);
    final choices = (farms.asData?.value ?? <FarmChoice>[])
        .where((farm) => farm.isOwner)
        .toList();
    if (farm == null && choices.length == 1) farm = choices.single;
    if (hatchery == null && widget.hatcheryId != null) {
      final preselected = hatcheries.asData?.value
          .where((h) => h.id == widget.hatcheryId)
          .firstOrNull;
      if (preselected != null) selectHatchery(preselected);
    }
    final p = int.tryParse(purchased.text.replaceAll(',', '')) ?? 0,
        b = int.tryParse(bonus.text.replaceAll(',', '')) ?? 0;
    final unitPrice = double.tryParse(price.text);
    return AquaPage(
      title: 'Record PL purchase',
      eyebrow: 'Select first. Type less.',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const _SeedIntro(
            icon: Icons.touch_app_outlined,
            title: 'Choose your hatchery',
            detail:
                'Record the PL actually collected. Your hatchery will review and confirm these details.',
          ),
          const SizedBox(height: 16),
          if (farms.hasError)
            _SeedError(
              '${farms.error}',
              () => ref.invalidate(seedFarmsProvider),
            ),
          if (farms.isLoading) const LinearProgressIndicator(),
          if (farms.hasValue && choices.isEmpty)
            const EmptyState(
              title: 'Create a farm first',
              detail: 'A purchase must belong to a farm you own.',
            ),
          if (choices.isNotEmpty)
            AquaDropdownFormField<String>(
              key: ValueKey('farm-${farm?.id}'),
              initialValue: farm?.id,
              decoration: const InputDecoration(labelText: 'Farm'),
              isExpanded: true,
              items: choices
                  .map(
                    (f) => DropdownMenuItem(value: f.id, child: Text(f.name)),
                  )
                  .toList(),
              onChanged: busy
                  ? null
                  : (id) => setState(
                      () => farm = choices.firstWhere((f) => f.id == id),
                    ),
            ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              key: const ValueKey('choose-hatchery'),
              leading: const Icon(
                Icons.egg_alt_outlined,
                color: AquaColors.brand,
              ),
              title: Text(hatchery?.companyName ?? 'Select hatchery'),
              subtitle: Text(
                hatchery == null
                    ? 'Browse listed hatcheries'
                    : '${hatchery!.location} · ${hatchery!.mobile}',
              ),
              trailing: const Icon(Icons.expand_more),
              onTap: busy
                  ? null
                  : () async {
                      final h = await pickHatchery(context);
                      if (h != null && mounted) {
                        setState(() => selectHatchery(h));
                      }
                    },
            ),
          ),
          const SizedBox(height: 12),
          _SpeciesField(value: species),
          const SizedBox(height: 12),
          _QuantityField(
            controller: purchased,
            label: 'Purchased PL',
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: 12),
          _QuantityField(
            controller: bonus,
            label: 'Bonus PL',
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: 12),
          AquaDropdownFormField<String>(
            initialValue: priceUnit,
            decoration: const InputDecoration(labelText: 'Price unit'),
            items: const [
              DropdownMenuItem(
                value: 'PER_1000_PL',
                child: Text('Per 1,000 PL'),
              ),
              DropdownMenuItem(value: 'PER_PL', child: Text('Per PL')),
            ],
            onChanged: busy ? null : (v) => setState(() => priceUnit = v!),
          ),
          const SizedBox(height: 12),
          TextField(
            style: FormControlDesign.value,
            controller: price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Agreed price (optional)',
              prefixText: '₹ ',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          _DateField(
            label: 'Collection date',
            date: date,
            onChanged: (v) => setState(() => date = v),
          ),
          const SizedBox(height: 12),
          TextField(
            style: FormControlDesign.value,
            controller: batch,
            maxLength: 120,
            decoration: const InputDecoration(
              labelText: 'Batch / lot (optional)',
            ),
          ),
          _SeedIntro(
            icon: Icons.receipt_long_outlined,
            title: '${pl(p + b)} PL collected',
            detail:
                '${pl(p)} purchased + ${pl(b)} bonus\nPurchase amount: ${unitPrice == null ? 'Not recorded' : money(p * unitPrice / (priceUnit == 'PER_1000_PL' ? 1000 : 1))} · bonus is free',
          ),
          const SizedBox(height: 12),
          const Text(
            'Sending confirms these purchase details. Guarantee eligibility and replacement claims are reviewed separately. If details are incorrect, the hatchery can decline with a reason and you can submit a corrected request.',
          ),
          if (error != null) _SeedError(error!, null),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: busy || choices.isEmpty ? null : save,
            icon: const Icon(Icons.send_outlined),
            label: Text(busy ? 'Sending…' : 'Send for confirmation'),
          ),
        ],
      ),
    );
  }
}

class SeedPurchaseDetailScreen extends ConsumerStatefulWidget {
  const SeedPurchaseDetailScreen({
    super.key,
    required this.id,
    this.hatchery = false,
  });
  final String id;
  final bool hatchery;
  @override
  ConsumerState<SeedPurchaseDetailScreen> createState() =>
      _SeedPurchaseDetailScreenState();
}

class _SeedPurchaseDetailScreenState
    extends ConsumerState<SeedPurchaseDetailScreen>
    with SessionDraftMixin<SeedPurchaseDetailScreen> {
  @override
  String get sessionDraftKey => 'seed/respond/${widget.id}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'declineReason': declineReason,
  };

  final declineReason = TextEditingController();
  @override
  void dispose() {
    declineReason.dispose();
    super.dispose();
  }

  bool busy = false;
  String? error;
  Future<void> respond(bool accept) async {
    String? reason;
    if (!accept) {
      final controller = declineReason;
      reason = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Decline purchase'),
          content: TextField(
            style: FormControlDesign.value,
            controller: controller,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Reason / correction needed',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, controller.text.trim()),
              child: const Text('Decline'),
            ),
          ],
        ),
      );
      if (reason == null || !mounted) return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await submitSessionDraft(
        () => ref
            .read(seedRepositoryProvider)
            .respond(widget.id, accept, reason: reason),
      );
      clearSessionDraft();
      if (mounted) declineReason.clear();
      refreshSeed(ref);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AquaPage(
    title: 'PL purchase',
    eyebrow: 'Purchase & pond traceability',
    actions: [
      IconButton(
        onPressed: () => ref.invalidate(
          (widget.hatchery ? seedPurchasesProvider : farmSeedPurchasesProvider),
        ),
        icon: const Icon(Icons.refresh),
        tooltip: 'Refresh purchase',
      ),
    ],
    bottomNavigationBar: widget.hatchery
        ? const RoleNav(role: 'hatchery', index: 2)
        : null,
    child: ref
        .watch(
          (widget.hatchery ? seedPurchasesProvider : farmSeedPurchasesProvider),
        )
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => _SeedError(
            '$e',
            () => ref.invalidate(
              (widget.hatchery
                  ? seedPurchasesProvider
                  : farmSeedPurchasesProvider),
            ),
          ),
          data: (rows) {
            final p = rows.where((e) => e.id == widget.id).firstOrNull;
            if (p == null) {
              return const EmptyState(
                title: 'Purchase unavailable',
                detail: 'It may not belong to this account.',
              );
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _SeedIntro(
                  icon: Icons.verified_outlined,
                  title: p.hatchery,
                  detail:
                      '${p.farmName} · ${p.farmerName}\nCollected ${p.date}',
                ),
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerLeft,
                  child: StatusChip(
                    p.label,
                    tone: p.status == 'CONFIRMED' ? 'success' : 'warning',
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        _SeedLine(
                          'Species',
                          p.species == Species.tiger ? 'Tiger' : 'Vannamei',
                        ),
                        _SeedLine('Purchased PL', pl(p.purchased)),
                        _SeedLine('Bonus PL', pl(p.bonus)),
                        _SeedLine(
                          'Agreed price',
                          p.price == null
                              ? 'Not recorded'
                              : '${money(p.price!)} / ${p.priceUnit == 'PER_1000_PL' ? '1,000 PL' : 'PL'}',
                        ),
                        _SeedLine(
                          'Purchase amount',
                          p.amount == null ? 'Not recorded' : money(p.amount!),
                        ),
                        if ((p.batch ?? '').isNotEmpty)
                          _SeedLine('Batch / lot', p.batch!),
                        _SeedLine(
                          'Remaining to stock',
                          '${pl(p.remaining)} PL',
                        ),
                      ],
                    ),
                  ),
                ),
                if (p.reason != null)
                  _SeedError('Hatchery response: ${p.reason}', null),
                const SizedBox(height: 12),
                const Text(
                  'Verified hatchery purchases may qualify for the 40-day seed guarantee. This source record does not by itself approve a replacement claim; eligibility and evidence are reviewed separately.',
                ),
                if (p.needsReconciliation)
                  const _SeedError(
                    'This older purchase needs farm/allocation reconciliation before new stocking. Existing records have been preserved.',
                    null,
                  ),
                if (error != null) _SeedError(error!, null),
                if (p.status == 'PENDING' &&
                    (widget.hatchery || AppConfig.demoMode)) ...[
                  const SizedBox(height: 18),
                  if (!widget.hatchery)
                    const Text(
                      'DEMO ONLY · Simulate the hatchery response below. In the live app only the hatchery can accept.',
                    ),
                  FilledButton(
                    onPressed: busy ? null : () => respond(true),
                    child: Text(
                      busy
                          ? 'Saving…'
                          : widget.hatchery
                          ? 'Accept purchase'
                          : 'Demo: hatchery accepts',
                    ),
                  ),
                  OutlinedButton(
                    onPressed: busy ? null : () => respond(false),
                    child: const Text('Decline with reason'),
                  ),
                ],
                if (!widget.hatchery &&
                    p.status == 'CONFIRMED' &&
                    p.remaining > 0 &&
                    !p.needsReconciliation) ...[
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () =>
                        context.push('/farmer/stock-pond?purchase=${p.id}'),
                    icon: const Icon(Icons.water_outlined),
                    label: const Text('Stock my ponds'),
                  ),
                ],
                const SectionTitle('Where these PL were stocked'),
                if (p.stocks.isEmpty)
                  const Text('No pond stocking recorded yet.'),
                for (final s in p.stocks) _StockCard(s),
              ],
            );
          },
        ),
  );
}

class PondSeedScreen extends ConsumerWidget {
  const PondSeedScreen({super.key, required this.pondId});
  final String pondId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pond = ref
        .watch(pondsProvider)
        .asData
        ?.value
        .where((p) => p.id == pondId)
        .firstOrNull;
    final stocks = ref.watch(seedStocksProvider(pondId));
    final rows = stocks.asData?.value ?? const <SeedStock>[];
    final stock = rows.length == 1 ? rows.single : null;
    final remaining = stock?.correctionRemaining;
    final hoursLeft = remaining == null
        ? null
        : (remaining.inMinutes / 60).ceil();
    return AquaPage(
      title: 'Pond stocking',
      eyebrow: pond?.name ?? 'Pond traceability',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _SeedIntro(
            icon: Icons.water_outlined,
            title:
                '${pl((pond?.purchasedPl ?? 0) + (pond?.bonusPl ?? 0))} PL stocked',
            detail:
                'A pond can be stocked once. The source and quantity can be corrected for 48 hours after saving.',
          ),
          const SizedBox(height: 16),
          if (stocks.isLoading)
            const LinearProgressIndicator()
          else if (stocks.hasError)
            _SeedError(
              '${stocks.error}',
              () => ref.invalidate(seedStocksProvider(pondId)),
            )
          else if (rows.isEmpty)
            FilledButton.icon(
              onPressed: pond == null
                  ? null
                  : () => context.push('/farmer/stock-pond?pond=$pondId'),
              icon: const Icon(Icons.add),
              label: const Text('Record stocking'),
            )
          else if (stock != null && stock.canCorrect)
            FilledButton.icon(
              onPressed: pond == null
                  ? null
                  : () => context.push(
                      '/farmer/stock-pond?pond=$pondId&stock=${stock.id}',
                    ),
              icon: const Icon(Icons.edit_outlined),
              label: Text('Correct stocking · ${hoursLeft!}h left'),
            )
          else
            const _SeedIntro(
              icon: Icons.lock_outline,
              title: 'Stocking locked',
              detail:
                  'Stocking can be corrected only during the first 48 hours.',
            ),
          const SizedBox(height: 16),
          stocks.when(
            data: (rows) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (rows.isEmpty)
                  const EmptyState(
                    title: 'No source records yet',
                    detail:
                        'Choose a confirmed hatchery purchase or record PL from another supplier. Older pond totals are not automatically verified.',
                  ),
                if (rows.map((s) => s.purchaseId ?? s.supplier).toSet().length >
                    1)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Mixed sources · losses cannot automatically be attributed to one supplier.',
                    ),
                  ),
                for (final s in rows)
                  _StockCard(
                    s,
                    onTap: s.purchaseId == null
                        ? null
                        : () => context.push(
                            '/farmer/seed-agreement/${s.purchaseId}',
                          ),
                  ),
              ],
            ),
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => _SeedError(
              '$e',
              () => ref.invalidate(seedStocksProvider(pondId)),
            ),
          ),
        ],
      ),
    );
  }
}

class StockPondScreen extends ConsumerStatefulWidget {
  const StockPondScreen({
    super.key,
    this.pondId,
    this.purchaseId,
    this.stockId,
  });
  final String? pondId, purchaseId, stockId;
  @override
  ConsumerState<StockPondScreen> createState() => _StockPondScreenState();
}

class _StockPondScreenState extends ConsumerState<StockPondScreen>
    with SessionDraftMixin<StockPondScreen> {
  @override
  String get sessionDraftKey =>
      'seed/stock/${widget.pondId}/${widget.purchaseId}/${widget.stockId}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'quantity': quantity,
    'bonus': bonus,
    'supplier': supplier,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String?>(
      'pondId',
      () => pondId,
      (value) => pondId = value,
    ),
    SessionDraftValue<String?>(
      'purchaseId',
      () => purchaseId,
      (value) => purchaseId = value,
    ),
    SessionDraftValue<String?>(
      'autoFilledPurchaseId',
      () => autoFilledPurchaseId,
      (value) => autoFilledPurchaseId = value,
    ),
    SessionDraftValue<String?>(
      'configuredCorrectionId',
      () => configuredCorrectionId,
      (value) => configuredCorrectionId = value,
    ),
    SessionDraftValue<String?>(
      'sourceDefaultPondId',
      () => sourceDefaultPondId,
      (value) => sourceDefaultPondId = value,
    ),
    SessionDraftValue<bool>(
      'external',
      () => external,
      (value) => external = value,
    ),
    SessionDraftValue<Species>(
      'species',
      () => species,
      (value) => species = value,
    ),
    SessionDraftValue<DateTime>('date', () => date, (value) => date = value),
    SessionDraftValue<String>('key', () => key, (value) => key = value),
  ];

  String? pondId, purchaseId;
  String? autoFilledPurchaseId, configuredCorrectionId, sourceDefaultPondId;
  bool external = false, busy = false;
  Species species = Species.vannamei;
  DateTime date = DateTime.now();
  final quantity = TextEditingController(),
      bonus = TextEditingController(text: '0'),
      supplier = TextEditingController();
  String? error;
  String key = const Uuid().v4();

  @override
  void initState() {
    super.initState();
    pondId = widget.pondId;
    purchaseId = widget.purchaseId;
  }

  @override
  void dispose() {
    quantity.dispose();
    bonus.dispose();
    supplier.dispose();
    super.dispose();
  }

  void choosePurchase(SeedPurchase purchase, {SeedStock? correction}) {
    purchaseId = purchase.id;
    autoFilledPurchaseId = purchase.id;
    species = purchase.species;
    final capacity =
        purchase.remaining +
        (correction?.purchaseId == purchase.id ? correction!.total : 0);
    quantity.text = '${correction?.total ?? capacity}';
  }

  void configureCorrection(SeedStock correction) {
    if (configuredCorrectionId == correction.id) return;
    configuredCorrectionId = correction.id;
    external = correction.purchaseId == null;
    purchaseId = correction.purchaseId;
    species = correction.data['species'] == 'TIGER'
        ? Species.tiger
        : Species.vannamei;
    quantity.text = '${correction.total}';
    bonus.text = '${correction.bonus}';
    supplier.text = correction.supplier;
    date = DateTime.tryParse(correction.date) ?? date;
  }

  Future<void> save(
    PondSummary pond,
    SeedPurchase? purchase,
    SeedStock? correction,
    int purchaseCapacity,
  ) async {
    final total = int.tryParse(quantity.text.replaceAll(',', '').trim());
    final enteredBonus = int.tryParse(bonus.text.replaceAll(',', '').trim());
    if (total == null ||
        (!external && purchase == null) ||
        (external && enteredBonus == null)) {
      setState(() => error = 'Choose a source and enter the PL quantity.');
      return;
    }
    if (!external && total > purchaseCapacity) {
      setState(
        () => error =
            'Only ${pl(purchaseCapacity)} PL are available. Reduce another pond allocation first.',
      );
      return;
    }
    try {
      final sourcePurchase = purchase;
      final correctingThisPurchase =
          correction != null && correction.purchaseId == sourcePurchase?.id;
      final originalPurchased = correctingThisPurchase
          ? correction.purchased
          : 0;
      final originalBonus = correctingThisPurchase ? correction.bonus : 0;
      final split = external
          ? (purchased: total, bonus: enteredBonus!)
          : splitSeed(
              total,
              sourcePurchase!.remainingPurchased + originalPurchased,
              sourcePurchase.remainingBonus + originalBonus,
            );
      final isCorrection = correction != null;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('${isCorrection ? 'Correct' : 'Stock'} ${pond.name}?'),
          content: Text(
            '${pl(split.purchased)} purchased + ${pl(split.bonus)} bonus PL\n'
            '${purchase?.hatchery ?? supplier.text}\n'
            'Stocking date: ${seedDate(date)}\n\n'
            '${isCorrection ? 'This correction will keep the original source.' : 'Confirm the PL actually released.'}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Review'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(
                isCorrection ? 'Confirm correction' : 'Confirm stocking',
              ),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
      setState(() {
        busy = true;
        error = null;
      });
      await submitSessionDraft(
        () => ref
            .read(seedRepositoryProvider)
            .stock(
              pond: pond,
              purchase: external ? null : sourcePurchase,
              supplier: supplier.text,
              // Keep the external form safe even if its source has just changed.
              species: sourcePurchase?.species ?? species,
              purchased: split.purchased,
              bonus: split.bonus,
              date: date,
              key: key,
              correction: correction,
            ),
      );
      clearSessionDraft();
      refreshSeed(ref, pondId: pond.id);
      if (mounted) context.pushReplacement('/farmer/pond/${pond.id}/seed');
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ponds = ref.watch(pondsProvider);
    final purchases = ref.watch(farmSeedPurchasesProvider);
    final allPurchases = purchases.asData?.value ?? <SeedPurchase>[];
    final requestedPurchase = allPurchases
        .where((purchase) => purchase.id == widget.purchaseId)
        .firstOrNull;
    final options = (ponds.asData?.value ?? <PondSummary>[])
        .where(
          (pond) =>
              requestedPurchase == null ||
              pond.farmId == requestedPurchase.farmId,
        )
        .toList();
    if (pondId == null && options.length == 1) pondId = options.single.id;
    final pond = options.where((item) => item.id == pondId).firstOrNull;
    final stockRows = pond == null
        ? const <SeedStock>[]
        : ref.watch(seedStocksProvider(pond.id)).asData?.value ??
              const <SeedStock>[];
    final correction = widget.stockId == null
        ? null
        : stockRows.where((stock) => stock.id == widget.stockId).firstOrNull;
    final editing = correction?.canCorrect ?? false;
    if (editing) configureCorrection(correction!);
    final alreadyStocked = stockRows.isNotEmpty && !editing;
    final available = allPurchases
        .where(
          (purchase) =>
              purchase.status == 'CONFIRMED' &&
              (SpeciesPolicy.enabled.contains(purchase.species) ||
                  (editing && purchase.id == correction?.purchaseId)) &&
              !purchase.needsReconciliation &&
              (purchase.remaining > 0 ||
                  (editing && purchase.id == correction?.purchaseId)) &&
              (pond == null || purchase.farmId == pond.farmId),
        )
        .toList();
    // Pick a source only once for each pond. A farmer who has no unallocated,
    // confirmed purchase should start with the external-supplier form instead
    // of seeing an unusable verified-hatchery form.
    if (!editing &&
        pond != null &&
        purchases.hasValue &&
        sourceDefaultPondId != pond.id) {
      sourceDefaultPondId = pond.id;
      external = available.isEmpty;
    }
    if (!editing && !external && purchaseId == null && available.length == 1) {
      choosePurchase(available.single);
    }
    final purchase = external
        ? null
        : available.where((item) => item.id == purchaseId).firstOrNull;
    if (!editing && purchase != null && autoFilledPurchaseId != purchase.id) {
      choosePurchase(purchase);
    }
    final purchaseCapacity = purchase == null
        ? 0
        : purchase.remaining +
              (correction?.purchaseId == purchase.id ? correction!.total : 0);
    String? splitLabel;
    if (purchase != null) {
      try {
        final originalPurchased = correction?.purchaseId == purchase.id
            ? correction!.purchased
            : 0;
        final originalBonus = correction?.purchaseId == purchase.id
            ? correction!.bonus
            : 0;
        final split = splitSeed(
          int.tryParse(quantity.text.replaceAll(',', '')) ?? 0,
          purchase.remainingPurchased + originalPurchased,
          purchase.remainingBonus + originalBonus,
        );
        splitLabel =
            '${pl(split.purchased)} purchased + ${pl(split.bonus)} bonus';
      } catch (_) {
        splitLabel =
            'Only ${pl(purchaseCapacity)} PL can be allocated to this pond.';
      }
    }

    return AquaPage(
      title: editing ? 'Correct stocking' : 'Stock pond',
      eyebrow: editing ? '48-hour correction window' : 'Reuse purchase details',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (ponds.isLoading) const LinearProgressIndicator(),
          if (ponds.hasError)
            _SeedError('${ponds.error}', () => ref.invalidate(pondsProvider)),
          if (ponds.hasValue && options.isEmpty)
            EmptyState(
              title: 'Create a pond first',
              detail:
                  'Create and map a pond in this purchase’s farm before stocking it.',
              action: FilledButton(
                onPressed: () => context.push('/farmer/add-pond'),
                child: const Text('Create pond'),
              ),
            ),
          if (pond != null && widget.stockId != null && !editing)
            const _SeedIntro(
              icon: Icons.lock_outline,
              title: 'Stocking cannot be corrected',
              detail:
                  'This stocking is missing or its 48-hour correction window has ended.',
            )
          else if (alreadyStocked)
            const _SeedIntro(
              icon: Icons.lock_outline,
              title: 'This pond is already stocked',
              detail:
                  'Open Pond stocking and use Correct stocking during the first 48 hours.',
            )
          else ...[
            if (options.isNotEmpty)
              AquaDropdownFormField<String>(
                key: ValueKey('pond-$pondId'),
                initialValue: pond?.id,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Pond'),
                items: options
                    .map(
                      (item) => DropdownMenuItem(
                        value: item.id,
                        child: Text(item.name),
                      ),
                    )
                    .toList(),
                onChanged: busy || editing
                    ? null
                    : (id) => setState(() {
                        pondId = id;
                        purchaseId = null;
                        sourceDefaultPondId = null;
                        external = false;
                        quantity.clear();
                        species = Species.vannamei;
                      }),
              ),
            const SizedBox(height: 16),
            if (!editing)
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Verified hatchery')),
                  ButtonSegment(value: true, label: Text('External supplier')),
                ],
                selected: {external},
                onSelectionChanged: busy
                    ? null
                    : (value) => setState(() {
                        external = value.single;
                        autoFilledPurchaseId = null;
                        quantity.clear();
                        error = null;
                      }),
              ),
            if (editing) ...[
              const _SeedIntro(
                icon: Icons.edit_outlined,
                title: 'Original source retained',
                detail:
                    'You can correct quantity and date only. The supplier, purchase and species stay unchanged.',
              ),
              const SizedBox(height: 16),
            ] else
              const SizedBox(height: 16),
            if (!external) ...[
              if (purchases.isLoading) const LinearProgressIndicator(),
              if (purchases.hasError)
                _SeedError(
                  '${purchases.error}',
                  () => ref.invalidate(farmSeedPurchasesProvider),
                ),
              if (available.isEmpty && purchases.hasValue)
                EmptyState(
                  title: 'No confirmed PL available',
                  detail:
                      'Send a purchase request and wait for hatchery acceptance. Only purchases for this pond’s farm appear.',
                  action: OutlinedButton(
                    onPressed: () => context.push('/farmer/seed-purchases'),
                    child: const Text('My PL purchases'),
                  ),
                ),
              if (available.isNotEmpty)
                AquaDropdownFormField<String>(
                  key: ValueKey('purchase-$purchaseId'),
                  initialValue: purchase?.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirmed purchase',
                  ),
                  items: available
                      .map(
                        (item) => DropdownMenuItem(
                          value: item.id,
                          child: Text(
                            '${item.hatchery} · ${item.date}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: busy || editing
                      ? null
                      : (id) => setState(
                          () => choosePurchase(
                            available.firstWhere((item) => item.id == id),
                          ),
                        ),
                ),
              if (purchase != null) ...[
                const SizedBox(height: 14),
                _SeedIntro(
                  icon: Icons.auto_awesome_outlined,
                  title: '${pl(purchaseCapacity)} PL available',
                  detail:
                      '${purchase.species == Species.tiger ? 'Tiger' : 'Vannamei'} · ${purchase.farmName}\n'
                      'The remaining purchase balance is checked across every pond.',
                ),
                const SizedBox(height: 14),
                _QuantityField(
                  controller: quantity,
                  label: 'Total PL released into this pond',
                  onChanged: () => setState(() {}),
                ),
                const SizedBox(height: 8),
                Text(splitLabel ?? ''),
                if (!editing)
                  TextButton(
                    onPressed: () =>
                        setState(() => quantity.text = '$purchaseCapacity'),
                    child: const Text('Use all available PL'),
                  ),
              ],
            ] else ...[
              if (editing)
                Text(
                  'Supplier: ${correction!.supplier}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                )
              else ...[
                TextField(
                  style: FormControlDesign.value,
                  controller: supplier,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    labelText: 'Supplier name (optional)',
                    hintText: 'Example: Local PL supplier',
                  ),
                ),
                _SpeciesField(value: species),
              ],
              const SizedBox(height: 12),
              _QuantityField(
                controller: quantity,
                label: 'Purchased PL',
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 12),
              _QuantityField(
                controller: bonus,
                label: 'Bonus PL',
                onChanged: () => setState(() {}),
              ),
            ],
            const SizedBox(height: 14),
            _DateField(
              label: 'Actual stocking date',
              date: date,
              onChanged: (value) => setState(() => date = value),
            ),
            if (error != null) _SeedError(error!, null),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: busy || pond == null || (!external && purchase == null)
                  ? null
                  : () => save(pond, purchase, correction, purchaseCapacity),
              child: Text(
                busy
                    ? 'Saving…'
                    : editing
                    ? 'Review correction'
                    : 'Review stocking',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StockCard extends StatelessWidget {
  const _StockCard(this.stock, {this.onTap});
  final SeedStock stock;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final partner = stock.kind == 'PARTNER';
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      'Pond Name: ${stock.pondName}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (partner)
                    const Icon(
                      Icons.verified_rounded,
                      color: AquaColors.success,
                      semanticLabel: 'Hatchery confirmed',
                    ),
                ],
              ),
              const SizedBox(height: 14),
              _SeedLine('Total Stocking', '${pl(stock.total)} PL'),
              _SeedLine(partner ? 'Hatchery' : 'Supplier', stock.supplier),
              _SeedLine('Date of Stocking', stock.date),
              const SizedBox(height: 8),
              StatusChip(
                partner
                    ? 'Hatchery confirmed purchase'
                    : 'Farmer recorded source',
                tone: partner ? 'success' : 'neutral',
                icon: partner ? Icons.check_rounded : Icons.person_outline,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeedIntro extends StatelessWidget {
  const _SeedIntro({
    required this.icon,
    required this.title,
    required this.detail,
  });
  final IconData icon;
  final String title, detail;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: AquaColors.brandSoft,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: AquaColors.brand, size: 28),
        const SizedBox(height: 12),
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          detail,
          style: const TextStyle(color: AquaColors.brandStrong, height: 1.5),
        ),
      ],
    ),
  );
}

class _SeedLine extends StatelessWidget {
  const _SeedLine(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: AquaColors.muted)),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

class _SeedError extends StatelessWidget {
  const _SeedError(this.message, this.retry);
  final String message;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      children: [
        Text(message, style: const TextStyle(color: AquaColors.danger)),
        if (retry != null)
          TextButton(onPressed: retry, child: const Text('Retry')),
      ],
    ),
  );
}

class _QuantityField extends StatelessWidget {
  const _QuantityField({
    required this.controller,
    required this.label,
    required this.onChanged,
  });
  final TextEditingController controller;
  final String label;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) => TextField(
    style: FormControlDesign.value,
    controller: controller,
    keyboardType: TextInputType.number,
    decoration: InputDecoration(labelText: label, suffixText: 'PL'),
    onChanged: (_) => onChanged(),
  );
}

class _SpeciesField extends StatelessWidget {
  const _SpeciesField({required this.value});
  final Species value;
  @override
  Widget build(BuildContext context) => TextFormField(
    style: FormControlDesign.value,
    key: ValueKey(value),
    initialValue: value == Species.vannamei ? 'Vannamei' : 'Tiger (historical)',
    decoration: const InputDecoration(labelText: 'Species'),
    readOnly: true,
  );
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.date,
    required this.onChanged,
  });
  final String label;
  final DateTime date;
  final ValueChanged<DateTime> onChanged;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: FormControlDesign.value),
      const SizedBox(height: 6),
      OutlinedButton(
        style: FormControlDesign.date,
        child: Row(
          children: [
            Expanded(child: Text(DateFormat.yMMMd().format(date))),
            const Icon(Icons.calendar_today_outlined, size: 18),
          ],
        ),
        onPressed: () async {
          final result = await showDatePicker(
            context: context,
            initialDate: date,
            firstDate: DateTime(2015),
            lastDate: DateTime.now(),
          );
          if (result != null) onChanged(result);
        },
      ),
    ],
  );
}
