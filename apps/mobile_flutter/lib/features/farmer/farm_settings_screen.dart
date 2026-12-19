import '../../core/data/farm_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme.dart';
import '../../core/data/app_repository.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/data/pond_cycle_history_repository.dart';
import '../../core/data/pond_organization_repository.dart';
import '../../core/data/pond_sharing_repository.dart';
import '../../core/data/quick_input_repository.dart';
import '../../core/data/reports_repository.dart';
import '../../core/data/seed_repository.dart';
import '../../core/data/store_pl_repository.dart';
import '../../core/data/local_feed_products_repository.dart';
import '../../core/data/local_treatment_products_repository.dart';
import '../../core/data/local_store_brands_repository.dart';
import '../../core/data/local_hatcheries_repository.dart';
import '../../core/data/local_crops_repository.dart';
import '../../core/widgets/session_draft.dart';
import '../../core/widgets/form_control_design.dart';
import '../../core/widgets/page_navigation.dart';

class FarmSettingsScreen extends ConsumerStatefulWidget {
  const FarmSettingsScreen({super.key});
  @override
  ConsumerState<FarmSettingsScreen> createState() => _FarmSettingsState();
}

class _FarmSettingsState extends ConsumerState<FarmSettingsScreen> {
  List<FarmChoice> farms = [];
  FarmChoice? selected;
  FarmResetPreview? preview;
  final confirmation = TextEditingController();
  String request = const Uuid().v4();
  String? error;
  bool loading = true, busy = false, confirming = false;
  int loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    confirmation.dispose();
    super.dispose();
  }

  String _errorMessage(Object failure, {bool resetting = false}) {
    if (failure is FormatException) return failure.message;
    if (failure is PostgrestException) {
      if ({'PGRST202', '42883'}.contains(failure.code)) {
        return 'Farm reset needs the latest database update. Please contact support.';
      }
      return failure.message;
    }
    return resetting
        ? 'Could not confirm the reset. Keep this farm selected and tap Reset farm data to retry safely.'
        : 'Could not load the farm details. Check your connection and try again.';
  }

  Future<void> _load() async {
    final generation = ++loadGeneration;
    setState(() {
      loading = true;
      error = null;
      preview = null;
    });
    try {
      final values = (await ref.read(
        currentFarmChoicesProvider.future,
      )).where((farm) => farm.isOwner).toList();
      final farm =
          values.where((f) => f.id == selected?.id).firstOrNull ??
          values.firstOrNull;
      if (!mounted || generation != loadGeneration) return;
      setState(() {
        if (selected?.id != farm?.id) {
          confirmation.clear();
          request = const Uuid().v4();
        }
        farms = values;
        selected = farm;
      });
      final info = farm == null
          ? null
          : await ref.read(farmResetRepositoryProvider).preview(farm);
      if (mounted && generation == loadGeneration) {
        setState(() => preview = info);
      }
    } catch (e) {
      if (mounted && generation == loadGeneration) {
        setState(() => error = _errorMessage(e));
      }
    } finally {
      if (mounted && generation == loadGeneration) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> _reset() async {
    final farm = selected;
    final selectionVersion = ref
        .read(activeFarmProvider.notifier)
        .selectionVersion;
    if (farm == null ||
        preview == null ||
        confirmation.text != farm.name ||
        loading ||
        busy ||
        confirming) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => confirming = true);
    final agreed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text('Reset ${farm.name}?'),
        scrollable: true,
        content: const Text(
          'All data for this farm will be permanently deleted: ponds, stock, purchases, cycles, records, team access and invitations.\n\n'
          'Shared cycle links will stop working. Your login and other farms stay. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep farm data'),
          ),
          FilledButton(
            key: const ValueKey('confirm-reset-farm'),
            style: FilledButton.styleFrom(backgroundColor: AquaColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset farm data'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    setState(() => confirming = false);
    if (agreed != true) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final replacement = await ref
          .read(farmResetRepositoryProvider)
          .reset(farm: farm, confirmation: confirmation.text, request: request);
      if (!mounted) return;
      // Discard stale drafts, then create an active store for the fresh farm.
      ref.read(sessionDraftStoreProvider).expire();
      ref.invalidate(sessionDraftStoreProvider);
      ref.invalidate(appRepositoryProvider);
      ref.invalidate(seedRepositoryProvider);
      ref.invalidate(seedFarmsProvider);
      await ref.read(seedFarmsProvider.future);
      await ref.read(activeFarmProvider.future);
      if (ref.read(activeFarmProvider.notifier).selectionVersion ==
          selectionVersion) {
        await ref.read(activeFarmProvider.notifier).select(replacement);
      }
      if (!mounted) return;
      ref.invalidate(seedPurchasesProvider);
      ref.invalidate(seedStocksProvider);
      ref.invalidate(quickInputRepositoryProvider);
      ref.invalidate(pondOrganizationProvider);
      ref.invalidate(pondCycleHistoryRepositoryProvider);
      ref.invalidate(pondSharingRepositoryProvider);
      ref.invalidate(reportsRepositoryProvider);
      ref.invalidate(inventoryRepositoryProvider);
      ref.invalidate(storePlRepositoryProvider);
      ref.invalidate(localFeedProductsProvider);
      ref.invalidate(localTreatmentProductsProvider);
      ref.invalidate(localStoreBrandsProvider);
      ref.invalidate(localHatcheriesProvider);
      ref.invalidate(localCropsProvider);
      ref.invalidate(farmFeedProductsProvider);
      ref.invalidate(farmTreatmentProductsProvider);
      ref.invalidate(farmStoreBrandsProvider);
      ref.invalidate(farmHatcheriesProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Farm reset complete. Add a pond to start again.'),
        ),
      );
      context.go('/farmer/home');
    } catch (e) {
      if (mounted) setState(() => error = _errorMessage(e, resetting: true));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final farm = selected;
    final info = preview;
    final matches = farm != null && confirmation.text == farm.name;
    final canReset =
        matches && info != null && !loading && !busy && !confirming;
    final text = Theme.of(context).textTheme;
    String count(String key, String noun) {
      final value = info!.count(key);
      return '$value $noun${value == 1 ? '' : 's'}';
    }

    return PopScope(
      canPop: !busy,
      child: Scaffold(
        backgroundColor: AquaColors.surface,
        appBar: AppBar(
          leading: pageBackButton(context),
          backgroundColor: AquaColors.surface,
          title: const Text('Reset farm data'),
          titleTextStyle: text.titleMedium?.copyWith(color: AquaColors.ink),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (farms.length > 1)
                        DropdownButtonFormField<String>(
                          key: ValueKey('reset-farm-selector-${farm?.id}'),
                          initialValue: farm?.id,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Farm'),
                          items: [
                            for (final f in farms)
                              DropdownMenuItem(
                                value: f.id,
                                child: Text(
                                  f.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: busy || loading || confirming
                              ? null
                              : (id) {
                                  if (id == null || id == selected?.id) return;
                                  setState(() {
                                    selected = farms.firstWhere(
                                      (f) => f.id == id,
                                    );
                                    confirmation.clear();
                                    request = const Uuid().v4();
                                  });
                                  _load();
                                },
                        )
                      else if (farm != null)
                        Text(farm.name, style: text.titleLarge),
                      if (info != null && !loading) ...[
                        const SizedBox(height: 5),
                        Text(count('ponds', 'pond'), style: text.bodySmall),
                      ],
                      if (loading) ...[
                        const SizedBox(height: 24),
                        const LinearProgressIndicator(),
                        const SizedBox(height: 12),
                        const Text('Checking farm data…'),
                      ],
                      if (error != null) ...[
                        const SizedBox(height: 20),
                        Semantics(
                          liveRegion: true,
                          child: Column(
                            key: const ValueKey('reset-farm-error'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                error!,
                                style: text.bodyMedium?.copyWith(
                                  color: AquaColors.danger,
                                ),
                              ),
                              if (info == null)
                                TextButton(
                                  onPressed: busy ? null : _load,
                                  child: const Text('Try again'),
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (!loading && info == null && error == null) ...[
                        Text(
                          'Only a farm owner can reset data',
                          style: text.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'No owned farm is available for this account.',
                        ),
                      ],
                      if (!loading && info != null && farm != null) ...[
                        const SizedBox(height: 28),
                        const _ResetSummary(
                          label: 'Cleared',
                          detail:
                              'All ponds, stock, purchases, cycles, records, team access and invitations.',
                        ),
                        const SizedBox(height: 20),
                        const _ResetSummary(
                          label: 'Kept',
                          detail:
                              'Only the farm name, your account and subscription. Other farms stay unchanged.',
                        ),
                        const SizedBox(height: 24),
                        const Divider(height: 1),
                        Theme(
                          data: Theme.of(
                            context,
                          ).copyWith(dividerColor: Colors.transparent),
                          child: ExpansionTile(
                            key: const ValueKey('reset-farm-details'),
                            tilePadding: EdgeInsets.zero,
                            childrenPadding: const EdgeInsets.only(bottom: 20),
                            minTileHeight: 48,
                            dense: true,
                            enabled: !busy,
                            title: Text(
                              'Reset details',
                              style: text.bodySmall?.copyWith(
                                color: AquaColors.muted,
                              ),
                            ),
                            iconColor: AquaColors.muted,
                            collapsedIconColor: AquaColors.muted,
                            backgroundColor: Colors.transparent,
                            collapsedBackgroundColor: Colors.transparent,
                            children: [
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '${count('cycles', 'cycle')}, ${count('products', 'pack option')}, '
                                  '${count('purchases', 'purchase')} and ${count('pl_purchases', 'PL purchase')}.\n\n'
                                  'Pond setup, boundaries, feed, treatments, observations, expenses, harvests and saved reports are deleted.\n\n'
                                  'Buyer and hatchery transactions for this farm are deleted. '
                                  'Team access, pending invitations, pond stars and this farm’s block assignments are removed. '
                                  'Old shared cycle links stop working.\n\n'
                                  'The farm starts empty, with no copied ponds or archived farm records. '
                                  'Your login, subscription and other farms stay unchanged.',
                                  style: text.bodySmall?.copyWith(
                                    color: AquaColors.muted,
                                    height: 1.6,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          'Enter the farm name to confirm.',
                          style: text.bodyMedium?.copyWith(
                            color: AquaColors.ink,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          style: FormControlDesign.value,
                          key: const ValueKey('reset-farm-name'),
                          controller: confirmation,
                          enabled: !busy && !confirming,
                          autocorrect: false,
                          enableSuggestions: false,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: 'Farm name',
                            hintText: farm.name,
                            errorText: confirmation.text.isNotEmpty && !matches
                                ? 'The farm name does not match.'
                                : null,
                            suffixIcon: matches
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 20,
                                    color: AquaColors.success,
                                    semanticLabel: 'Farm name matches',
                                  )
                                : null,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(
                                color: AquaColors.inputLine,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(
                                color: AquaColors.brand,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          key: const ValueKey('reset-farm-data'),
                          style: FilledButton.styleFrom(
                            backgroundColor: AquaColors.danger,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 16,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: canReset ? _reset : null,
                          child: busy
                              ? const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                    SizedBox(width: 10),
                                    Flexible(
                                      child: Text(
                                        'Resetting farm…',
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  ],
                                )
                              : const Text(
                                  'Reset farm data',
                                  textAlign: TextAlign.center,
                                ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          busy
                              ? 'Keep this screen open while your farm resets.'
                              : 'This action cannot be undone in the app.',
                          textAlign: TextAlign.center,
                          style: text.bodySmall,
                        ),
                      ],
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
}

class _ResetSummary extends StatelessWidget {
  const _ResetSummary({required this.label, required this.detail});
  final String label, detail;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final title = Text(
      label,
      style: text.bodyMedium?.copyWith(
        color: AquaColors.ink,
        fontWeight: FontWeight.w600,
      ),
    );
    final description = Text(detail, style: text.bodyMedium);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 300 ||
            MediaQuery.textScalerOf(context).scale(14) > 18) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [title, const SizedBox(height: 6), description],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 76, child: title),
            Expanded(child: description),
          ],
        );
      },
    );
  }
}
