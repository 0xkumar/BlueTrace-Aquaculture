import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../data/farm_workspace.dart';
import '../data/seed_repository.dart';
import '../data/session_provider.dart';
import 'page_navigation.dart';

final _farmRoutePondProvider = FutureProvider.autoDispose.family<bool, String>((
  ref,
  pond,
) async {
  final farm = await ref.watch(activeFarmProvider.future);
  if (farm == null) return false;
  if (AppConfig.demoMode) {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(SeedRepository.pondsKey) ?? []).any((raw) {
      final row = jsonDecode(raw) as Map;
      return row['id'] == pond && (row['farm_id'] ?? 'demo-farm') == farm.id;
    });
  }
  return await Supabase.instance.client
          .from('ponds')
          .select('id')
          .eq('id', pond)
          .eq('farm_id', farm.id)
          .maybeSingle() !=
      null;
}, retry: (_, _) => null);

class FarmPageScope extends ConsumerWidget {
  const FarmPageScope({super.key, required this.uri, required this.child});
  final Uri uri;
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = uri.path;
    if (!path.startsWith('/farmer/') ||
        path.startsWith('/farmer/shared-cycle/') ||
        path == '/farmer/onboarding') {
      return child;
    }
    if ({
      '/farmer/farm-settings',
      '/farmer/create-farm',
      '/farmer/reset-farm-data',
    }.contains(path)) {
      return child;
    }
    final farm = ref.watch(activeFarmProvider);
    final match = RegExp(r'^/farmer/pond/([^/]+)').firstMatch(path);
    final pond = match?.group(1) ?? uri.queryParameters['pond'];
    final check = pond == null ? null : ref.watch(_farmRoutePondProvider(pond));
    if (check != null && !check.hasValue) {
      return Scaffold(
        appBar: AppBar(
          leading: pageBackButton(context),
          title: const Text('Checking farm access'),
        ),
        body: Center(
          child: check.hasError
              ? TextButton(
                  onPressed: () =>
                      ref.invalidate(_farmRoutePondProvider(pond!)),
                  child: const Text('Could not verify this pond. Try again'),
                )
              : const CircularProgressIndicator(),
        ),
      );
    }
    if (check?.value == false) {
      return Scaffold(
        appBar: AppBar(
          leading: pageBackButton(context),
          title: const Text('Pond unavailable'),
        ),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'This pond is not available in the current farm. Choose its farm in Farm Settings.',
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.go('/farmer/farm-settings'),
                child: const Text('Farm Settings'),
              ),
            ],
          ),
        ),
      );
    }
    return KeyedSubtree(
      key: ValueKey(
        '${ref.watch(authUserIdProvider)}:${farm.asData?.value?.id}',
      ),
      child: child,
    );
  }
}
