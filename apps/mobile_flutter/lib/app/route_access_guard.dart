import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Keeps a temporary connection failure from resetting an active workspace.
/// Cached access is only reused for the same user after a successful check;
/// explicit access denials always take effect immediately.
class RouteAccessGuard {
  RouteAccessGuard({required this.currentUserId, required this.loadProfile});

  final String? Function() currentUserId;
  final Future<Map<String, dynamic>?> Function(String userId) loadProfile;
  String? _userId, _verifiedRole;
  int _generation = 0;

  void clear() {
    _generation++;
    _userId = null;
    _verifiedRole = null;
  }

  /// A null role means that access could not be verified for this account.
  Future<String?> activeRole() async {
    final userId = currentUserId();
    if (userId != _userId) {
      clear();
      _userId = userId;
    }
    if (userId == null) return null;
    final generation = ++_generation;

    try {
      final profile = await loadProfile(userId);
      if (generation != _generation || currentUserId() != userId) return null;
      _verifiedRole = profile?['status'] == 'ACTIVE'
          ? (profile?['user_type'] as String?)
          : null;
      return _verifiedRole;
    } catch (error) {
      if (generation != _generation || currentUserId() != userId) return null;
      if (_temporaryFailure(error)) return _verifiedRole;
      _verifiedRole = null;
      return null;
    }
  }

  bool _temporaryFailure(Object error) => switch (error) {
    TimeoutException() || http.ClientException() => true,
    AuthRetryableFetchException() => true,
    PostgrestException(:final code) => const {
      '500',
      '502',
      '503',
      '504',
      'PGRST000',
      'PGRST001',
      'PGRST002',
      'PGRST003',
    }.contains(code),
    _ => false,
  };
}
