import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme.dart';
import '../../core/data/farm_workspace.dart';
import '../../core/data/seed_repository.dart';
import '../../core/widgets/page_navigation.dart';

String farmWorkspaceError(Object error) {
  if (error is FormatException) return error.message;
  if (error is PostgrestException) {
    if ({'PGRST202', '42883', '42703'}.contains(error.code)) {
      return 'Multiple farms needs the latest database update. Please contact support.';
    }
    return error.message;
  }
  return 'Could not update your farm. Check your connection and try again.';
}

class FarmWorkspaceScreen extends ConsumerStatefulWidget {
  const FarmWorkspaceScreen({super.key});
  @override
  ConsumerState<FarmWorkspaceScreen> createState() => _FarmWorkspaceState();
}

class _FarmWorkspaceState extends ConsumerState<FarmWorkspaceScreen> {
  bool busy = false;
  String? error;

  Future<void> select(FarmChoice farm) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref.read(activeFarmProvider.notifier).select(farm.id);
      if (!mounted) return;
      context.go('/farmer/home');
    } catch (failure) {
      if (mounted) setState(() => error = farmWorkspaceError(failure));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final farms = ref.watch(seedFarmsProvider);
    final selected = ref.watch(activeFarmProvider);
    final current = selected.asData?.value;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        backgroundColor: AquaColors.surface,
        appBar: AppBar(
          leading: pageBackButton(context),
          title: const Text('Farm Settings'),
          actions: [
            IconButton(
              tooltip: 'Refresh farms',
              icon: const Icon(Icons.refresh),
              onPressed: busy ? null : () => ref.invalidate(seedFarmsProvider),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (current != null) ...[
                Text(
                  current.name,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  'Current farm · ${current.role.toLowerCase()}',
                  style: const TextStyle(color: AquaColors.muted),
                ),
                if (current.location.isNotEmpty) Text(current.location),
              ],
              const SizedBox(height: 24),
              Text(
                'Switch Farm',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              const Text(
                'Each farm has its own ponds, Store, records and team. Switching clears unfinished forms.',
              ),
              const SizedBox(height: 12),
              if (farms.isLoading || selected.isLoading || busy)
                const LinearProgressIndicator(),
              if (farms.hasError || selected.hasError)
                TextButton.icon(
                  onPressed: busy
                      ? null
                      : () {
                          ref.invalidate(seedFarmsProvider);
                          ref.invalidate(activeFarmProvider);
                        },
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry loading farms'),
                ),
              for (final farm in farms.asData?.value ?? <FarmChoice>[])
                ListTile(
                  key: ValueKey('switch-farm-${farm.id}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(farm.name),
                  subtitle: Text(farm.role.toLowerCase()),
                  selected: current?.id == farm.id,
                  leading: Icon(
                    current?.id == farm.id
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  trailing: current?.id == farm.id
                      ? const Text('Current')
                      : null,
                  enabled: !busy && !selected.isLoading,
                  onTap: current?.id == farm.id ? null : () => select(farm),
                ),
              if (farms.hasValue && (farms.value?.isEmpty ?? false))
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'Create a farm or join one using an invitation code.',
                  ),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      error!,
                      style: const TextStyle(color: AquaColors.danger),
                    ),
                  ),
                ),
              const Divider(height: 32),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.add),
                title: const Text('Create Farm'),
                trailing: const Icon(Icons.chevron_right),
                enabled: !busy,
                onTap: () => context.push('/farmer/create-farm'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.group_add_outlined),
                title: const Text('Join a farm'),
                trailing: const Icon(Icons.chevron_right),
                enabled: !busy,
                onTap: () => context.push('/join-farm'),
              ),
              if (current != null) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.people_outline),
                  title: const Text('Team & permissions'),
                  subtitle: Text(current.name),
                  trailing: const Icon(Icons.chevron_right),
                  enabled: !busy,
                  onTap: () => context.push('/farmer/team'),
                ),
                if (current.isOwner)
                  ListTile(
                    key: const ValueKey('open-reset-farm'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.restart_alt,
                      color: AquaColors.danger,
                    ),
                    title: const Text(
                      'Reset farm data',
                      style: TextStyle(color: AquaColors.danger),
                    ),
                    subtitle: Text('Permanently clear ${current.name}'),
                    trailing: const Icon(Icons.chevron_right),
                    enabled: !busy,
                    onTap: () => context.push('/farmer/reset-farm-data'),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class FarmCreateScreen extends ConsumerStatefulWidget {
  const FarmCreateScreen({super.key});
  @override
  ConsumerState<FarmCreateScreen> createState() => _FarmCreateState();
}

class _FarmCreateState extends ConsumerState<FarmCreateScreen> {
  final name = TextEditingController(), location = TextEditingController();
  final request = const Uuid().v4();
  String? error, createdId;
  bool busy = false;
  @override
  void dispose() {
    name.dispose();
    location.dispose();
    super.dispose();
  }

  Future<void> create() async {
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      createdId ??= await ref
          .read(farmWorkspaceRepositoryProvider)
          .create(name: name.text, location: location.text, request: request);
      ref.invalidate(seedFarmsProvider);
      await ref.read(seedFarmsProvider.future);
      await ref.read(activeFarmProvider.future);
      await ref.read(activeFarmProvider.notifier).select(createdId!);
      if (mounted) context.go('/farmer/home');
    } catch (failure) {
      if (mounted) setState(() => error = farmWorkspaceError(failure));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        leading: pageBackButton(context),
        title: const Text('Create Farm'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Your new farm starts empty. Add its ponds and invite its team after creation.',
            ),
            const SizedBox(height: 24),
            const Text('Farm name'),
            const SizedBox(height: 6),
            TextField(
              key: const ValueKey('new-farm-name'),
              controller: name,
              enabled: !busy && createdId == null,
              maxLength: 120,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(hintText: 'Enter farm name'),
            ),
            const SizedBox(height: 16),
            const Text('Farm location'),
            const SizedBox(height: 6),
            TextField(
              key: const ValueKey('new-farm-location'),
              controller: location,
              enabled: !busy && createdId == null,
              maxLength: 240,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                hintText: 'Enter farm location',
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: const TextStyle(color: AquaColors.danger),
                  ),
                ),
              ),
            const SizedBox(height: 20),
            FilledButton(
              key: const ValueKey('create-farm'),
              onPressed: busy ? null : create,
              child: Text(
                busy
                    ? 'Creating…'
                    : createdId != null
                    ? 'Open farm'
                    : 'Create Farm',
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
