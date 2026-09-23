import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/theme.dart';
import '../../core/config/app_config.dart';
import '../../core/data/app_repository.dart';
import '../../core/data/seed_repository.dart';
import '../../core/models/models.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/role_nav.dart';

final seedAgreementsProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).seedAgreements(),
);

class HatcheryHomeScreen extends ConsumerWidget {
  const HatcheryHomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => AquaPage(
    title: 'My hatchery',
    eyebrow: 'PL availability · purchases · reviews',
    bottomNavigationBar: const RoleNav(role: 'hatchery', index: 0),
    child: RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(seedAgreementsProvider);
        ref.invalidate(seedPurchasesProvider);
        await Future.wait([
          ref.read(seedAgreementsProvider.future),
          ref.read(seedPurchasesProvider.future),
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
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Availability is visible to farmers',
                  style: TextStyle(color: AquaColors.muted),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Keep today’s status accurate',
                  style: TextStyle(
                    color: AquaColors.ink,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.tonal(
                  onPressed: () => context.push('/hatchery/availability'),
                  child: const Text('Update availability'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ref
              .watch(seedPurchasesProvider)
              .when(
                data: (items) {
                  final pending = items
                      .where((purchase) => purchase.status == 'PENDING')
                      .length;
                  if (pending == 0) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: AttentionCard(
                      title:
                          '$pending purchase request${pending == 1 ? ' needs' : 's need'} confirmation',
                      detail:
                          'Verify the quantity and purchase terms before confirming.',
                      onTap: () => context.push('/hatchery/agreements'),
                    ),
                  );
                },
                loading: () => const LinearProgressIndicator(),
                error: (_, _) => const AttentionCard(
                  title: 'Could not refresh purchases',
                  detail: 'Pull down to retry.',
                ),
              ),
          ref
              .watch(seedPurchasesProvider)
              .when(
                data: (items) => _HatcherySalesSection(purchases: items),
                loading: () => const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: LinearProgressIndicator(),
                ),
                error: (error, _) => Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: AttentionCard(
                    title: 'Sales summary unavailable',
                    detail: 'Pull down to retry. $error',
                  ),
                ),
              ),
        ],
      ),
    ),
  );
}

class _HatcherySalesSection extends StatelessWidget {
  const _HatcherySalesSection({required this.purchases});
  final List<SeedPurchase> purchases;

  @override
  Widget build(BuildContext context) {
    final summary = summarizeHatcherySales(purchases);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Sales through BlueTrace',
          action: TextButton(
            onPressed: () => context.push('/hatchery/agreements'),
            child: const Text('View all'),
          ),
        ),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 1.42,
          children: [
            _HatcherySalesMetric(
              label: 'Last 7 days',
              value: '${_hatcheryPl(summary.lastSevenDaysPl)} PL',
              detail: 'Purchased',
            ),
            _HatcherySalesMetric(
              label: 'This month',
              value: '${_hatcheryPl(summary.monthPl)} PL',
              detail: 'Purchased',
            ),
            _HatcherySalesMetric(
              label: 'This year',
              value: '${_hatcheryPl(summary.yearPl)} PL',
              detail: 'Purchased',
            ),
            _HatcherySalesMetric(
              label: 'Earnings this year',
              value: _hatcheryMoney(summary.yearEarnings),
              detail: 'Recorded prices',
            ),
          ],
        ),
        const SizedBox(height: 9),
        Text(
          summary.unpricedYearPurchases == 0
              ? 'Confirmed purchases only. Free bonus PL are excluded from sales and earnings.'
              : 'Confirmed purchases only. ${summary.unpricedYearPurchases} purchase${summary.unpricedYearPurchases == 1 ? ' has' : 's have'} no recorded price and ${summary.unpricedYearPurchases == 1 ? 'is' : 'are'} excluded from earnings.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 11),
        ),
        const SectionTitle('Recent customers'),
        if (summary.confirmedPurchases.isEmpty)
          const EmptyState(
            title: 'No confirmed sales yet',
            detail:
                'Accepted farmer purchase requests will build your verified sales history.',
          )
        else
          Card(
            child: Column(
              children: [
                for (
                  var index = 0;
                  index < summary.confirmedPurchases.take(5).length;
                  index++
                )
                  _HatcheryCustomerSale(
                    purchase: summary.confirmedPurchases[index],
                    last:
                        index == summary.confirmedPurchases.take(5).length - 1,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _HatcherySalesMetric extends StatelessWidget {
  const _HatcherySalesMetric({
    required this.label,
    required this.value,
    required this.detail,
  });
  final String label, value, detail;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AquaColors.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AquaColors.line, width: 1.2),
      boxShadow: const [
        BoxShadow(
          color: AquaColors.shadow,
          blurRadius: 10,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          label.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AquaColors.muted,
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            letterSpacing: .45,
          ),
        ),
        const SizedBox(height: 5),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: AquaColors.brandStrong,
              fontSize: 21,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          detail,
          style: const TextStyle(color: AquaColors.muted, fontSize: 10),
        ),
      ],
    ),
  );
}

class _HatcheryCustomerSale extends StatelessWidget {
  const _HatcheryCustomerSale({required this.purchase, required this.last});
  final SeedPurchase purchase;
  final bool last;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => context.push('/hatchery/agreement/${purchase.id}'),
    child: Container(
      padding: const EdgeInsets.all(14),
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
            foregroundColor: AquaColors.brandStrong,
            child: Text(
              purchase.farmerName.trim().isEmpty
                  ? 'F'
                  : purchase.farmerName.trim()[0].toUpperCase(),
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  purchase.farmerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  '${purchase.farmName} · ${purchase.date}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${_hatcheryPl(purchase.purchased)} PL',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
              Text(
                purchase.amount == null
                    ? 'Price not recorded'
                    : _hatcheryMoney(purchase.amount!),
                style: const TextStyle(color: AquaColors.muted, fontSize: 10),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

String _hatcheryPl(num value) =>
    NumberFormat.decimalPattern('en_IN').format(value);
String _hatcheryMoney(num value) => NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
).format(value);

class HatcheryAvailabilityScreen extends ConsumerStatefulWidget {
  const HatcheryAvailabilityScreen({super.key});
  @override
  ConsumerState<HatcheryAvailabilityScreen> createState() =>
      _HatcheryAvailabilityScreenState();
}

class _HatcheryAvailabilityScreenState
    extends ConsumerState<HatcheryAvailabilityScreen> {
  bool vannamei = true,
      tiger = false,
      loading = false,
      busyV = false,
      busyT = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    if (!AppConfig.hasSupabase) return;
    setState(() => loading = true);
    try {
      final db = Supabase.instance.client;
      final hatchery = await db
          .from('hatchery_profiles')
          .select('id')
          .eq('user_id', db.auth.currentUser!.id)
          .eq('verification_status', 'VERIFIED')
          .single();
      final rows = await db
          .from('hatchery_species_availability')
          .select('species,is_available')
          .eq('hatchery_id', hatchery['id']);
      if (!mounted) return;
      setState(() {
        for (final row in rows) {
          if (row['species'] == 'VANNAMEI') {
            vannamei = row['is_available'] == true;
          } else if (row['species'] == 'TIGER') {
            tiger = row['is_available'] == true;
          }
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Availability could not be loaded: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> update(Species species, bool value) async {
    setState(() {
      if (species == Species.vannamei) {
        vannamei = value;
        busyV = true;
      } else {
        tiger = value;
        busyT = true;
      }
    });
    try {
      await ref
          .read(appRepositoryProvider)
          .setHatcheryAvailability(species: species, available: value);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${species == Species.vannamei ? 'Vannamei' : 'Tiger'} availability updated.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          if (species == Species.vannamei) {
            vannamei = !value;
          } else {
            tiger = !value;
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Availability could not be updated: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          if (species == Species.vannamei) {
            busyV = false;
          } else {
            busyT = false;
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AquaPage(
    title: 'Availability',
    eyebrow: 'What farmers can see today',
    bottomNavigationBar: const RoleNav(role: 'hatchery', index: 1),
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (loading) const LinearProgressIndicator(),
        if (loading) const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              _AvailabilityRow(
                title: 'Vannamei',
                value: vannamei,
                busy: busyV || loading,
                onChanged: (x) => update(Species.vannamei, x),
                updated: vannamei
                    ? 'Available to farmers'
                    : 'Marked unavailable',
              ),
              _AvailabilityRow(
                title: 'Tiger',
                value: tiger,
                busy: busyT || loading,
                onChanged: (x) => update(Species.tiger, x),
                updated: tiger ? 'Available to farmers' : 'Marked unavailable',
                last: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Availability always includes a text label as well as color, so the state stays accessible and unambiguous.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    ),
  );
}

class _AvailabilityRow extends StatelessWidget {
  const _AvailabilityRow({
    required this.title,
    required this.value,
    required this.busy,
    required this.onChanged,
    required this.updated,
    this.last = false,
  });
  final String title, updated;
  final bool value, busy, last;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => Container(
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
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              Text(updated, style: Theme.of(context).textTheme.bodyMedium),
            ],
          ),
        ),
        StatusChip(
          value ? 'Available' : 'Unavailable',
          tone: value ? 'success' : 'neutral',
        ),
        const SizedBox(width: 8),
        if (busy)
          const SizedBox(
            width: 40,
            height: 40,
            child: Padding(
              padding: EdgeInsets.all(10),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else
          Switch(value: value, onChanged: onChanged),
      ],
    ),
  );
}

class HatcheryAgreementsScreen extends ConsumerWidget {
  const HatcheryAgreementsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => AquaPage(
    title: 'PL purchases',
    eyebrow: 'Seed purchase confirmations',
    bottomNavigationBar: const RoleNav(role: 'hatchery', index: 2),
    child: ref
        .watch(seedAgreementsProvider)
        .when(
          data: (items) => RefreshIndicator(
            onRefresh: () => ref.refresh(seedAgreementsProvider.future),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const AttentionCard(
                  title: 'Confirm the PL you supplied',
                  detail:
                      'Critical seed quantity and pricing fields lock after both parties accept. Corrections must use an amendment workflow.',
                ),
                const SizedBox(height: 12),
                if (items.isEmpty)
                  const EmptyState(
                    title: 'No agreements',
                    detail:
                        'Farmer seed purchase confirmations will appear here.',
                  )
                else
                  for (final a in items) Card(child: _AgreementTile(a)),
              ],
            ),
          ),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('$e')),
        ),
  );
}

class _AgreementTile extends StatelessWidget {
  const _AgreementTile(this.a);
  final SeedAgreementSummary a;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.all(16),
    title: Text(
      a.counterparty,
      style: const TextStyle(fontWeight: FontWeight.w800),
    ),
    subtitle: Text(
      '${a.purchasedSeed + a.bonusSeed} PL · ${a.species == Species.vannamei ? 'Vannamei' : 'Tiger'}',
    ),
    trailing: StatusChip(
      a.status,
      tone: a.status == 'CONFIRMED' ? 'success' : 'warning',
    ),
    onTap: () => context.push('/hatchery/agreement/${a.id}'),
  );
}

class HatcheryAgreementDetailScreen extends ConsumerStatefulWidget {
  const HatcheryAgreementDetailScreen({super.key, required this.agreementId});
  final String agreementId;
  @override
  ConsumerState<HatcheryAgreementDetailScreen> createState() =>
      _HatcheryAgreementDetailScreenState();
}

class _HatcheryAgreementDetailScreenState
    extends ConsumerState<HatcheryAgreementDetailScreen> {
  bool busy = false;
  String? message;
  Future<void> confirm() async {
    setState(() => busy = true);
    try {
      await ref
          .read(appRepositoryProvider)
          .confirmSeedAgreement(agreementId: widget.agreementId);
      ref.invalidate(seedAgreementsProvider);
      if (mounted) {
        setState(
          () => message =
              'Your confirmation was recorded. The agreement becomes final after both parties have accepted.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => message = 'Confirmation failed: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items =
        ref.watch(seedAgreementsProvider).asData?.value ??
        const <SeedAgreementSummary>[];
    SeedAgreementSummary? a;
    for (final x in items) {
      if (x.id == widget.agreementId) {
        a = x;
        break;
      }
    }
    return AquaPage(
      title: 'PL purchase',
      eyebrow: a?.counterparty ?? 'Farmer purchase',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (message != null) ...[
            AttentionCard(
              title: message!.startsWith('Confirmation failed')
                  ? 'Action failed'
                  : 'Confirmation recorded',
              detail: message!,
            ),
            const SizedBox(height: 12),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  _HatchRow(
                    'Species',
                    a == null
                        ? '—'
                        : a.species == Species.vannamei
                        ? 'Vannamei'
                        : 'Tiger',
                  ),
                  _HatchRow(
                    'Purchased PL',
                    a == null ? '—' : a.purchasedSeed.toString(),
                  ),
                  _HatchRow(
                    'Bonus PL',
                    a == null ? '—' : a.bonusSeed.toString(),
                  ),
                  _HatchRow(
                    'Total received',
                    a == null
                        ? '—'
                        : (a.purchasedSeed + a.bonusSeed).toString(),
                  ),
                  _HatchRow('State', a?.status ?? '—', last: true),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (a?.status != 'CONFIRMED')
            FilledButton(
              onPressed: busy ? null : confirm,
              child: Text(busy ? 'Confirming…' : 'Confirm agreement'),
            ),
        ],
      ),
    );
  }
}

class _HatchRow extends StatelessWidget {
  const _HatchRow(this.l, this.v, {this.last = false});
  final String l, v;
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
          child: Text(l, style: const TextStyle(color: AquaColors.muted)),
        ),
        Flexible(
          child: Text(
            v,
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );
}

class HatcheryReviewsScreen extends StatelessWidget {
  const HatcheryReviewsScreen({super.key});
  @override
  Widget build(BuildContext context) => AquaPage(
    title: 'Reviews',
    eyebrow: 'Verified purchase feedback',
    bottomNavigationBar: const RoleNav(role: 'hatchery', index: 3),
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Row(
          children: [
            Expanded(
              child: MetricCard(
                label: 'Average',
                value: '4.7 ★',
                detail: 'Transaction-backed',
              ),
            ),
            SizedBox(width: 10),
            Expanded(
              child: MetricCard(
                label: 'Seed quality',
                value: '4.8',
                detail: 'Verified purchases',
              ),
            ),
          ],
        ),
        const SectionTitle('Recent'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Text(
                      '5.0 ★',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                    Spacer(),
                    StatusChip('Verified purchase', tone: 'success'),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Good packing and clear communication. Seed agreement matched the received quantity.',
                ),
                const SizedBox(height: 7),
                Text(
                  'Verified farmer · recent purchase',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class HatcheryProfileScreen extends ConsumerStatefulWidget {
  const HatcheryProfileScreen({super.key});

  @override
  ConsumerState<HatcheryProfileScreen> createState() =>
      _HatcheryProfileScreenState();
}

class _HatcheryProfileScreenState extends ConsumerState<HatcheryProfileScreen> {
  bool signingOut = false;

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out of BlueTrace?'),
        content: const Text(
          'Your hatchery profile, availability and purchase history will stay saved. Sign in again with the same credentials to see them.',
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
      ref.invalidate(appRepositoryProvider);
      ref.invalidate(seedRepositoryProvider);
      ref.invalidate(seedAgreementsProvider);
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
  Widget build(BuildContext context) => AquaPage(
    title: 'Business profile',
    eyebrow: 'Hatchery',
    bottomNavigationBar: const RoleNav(role: 'hatchery', index: 4),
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
                  'Hatchery profile',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  'Business contact, location, verification and marketplace reputation.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 14),
                const _HatchRow('Marketplace contact', 'Business number only'),
                const _HatchRow('Verification', 'Managed by platform review'),
                const _HatchRow(
                  'Reviews',
                  'Confirmed-purchase only',
                  last: true,
                ),
              ],
            ),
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
