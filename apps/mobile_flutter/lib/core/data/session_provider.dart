import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/app_config.dart';

final authSessionProvider = StreamProvider<AuthState>((ref) {
  if (!AppConfig.hasSupabase) return const Stream.empty();
  return Supabase.instance.client.auth.onAuthStateChange;
});

/// Repository caches belong to a user, and must be rebuilt after account changes.
/// Token refreshes for the same user leave those caches intact.
final authUserIdProvider = Provider<String?>((ref) {
  if (!AppConfig.hasSupabase) return null;
  final state = ref.watch(authSessionProvider);
  return state.hasValue
      ? state.value?.session?.user.id
      : Supabase.instance.client.auth.currentUser?.id;
});
