import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Serializes remembered choices with reset so delayed writes cannot revive them.
class FarmLocalData {
  static Future<void>? _pending;
  static const resetFarmsKey = 'bluetrace.local-reset-farms.v1';
  static const resetPondsKey = 'bluetrace.local-reset-ponds.v1';
  static const pendingResetPrefix = 'bluetrace.pending-farm-reset.v1:';
  static const suggestionPrefixes = [
    'aqualedger.feed-products.local.v1',
    'aqualedger.treatment-products.local.v1',
    'aqualedger.store-brands.local.v1',
    'aqualedger.hatcheries.local.v1',
    'aqualedger.crops.local.v1',
  ];

  static Future<T> serialized<T>(Future<T> Function() action) async {
    final previous = _pending;
    final gate = Completer<void>();
    _pending = gate.future;
    try {
      await previous;
      return await action();
    } finally {
      gate.complete();
      if (identical(_pending, gate.future)) _pending = null;
    }
  }

  static void assertActive(SharedPreferences prefs, String? farm) {
    if (farm != null &&
        (prefs.getStringList(resetFarmsKey) ?? []).contains(farm)) {
      throw const FormatException(
        'This farm was reset. Refresh your farm list.',
      );
    }
  }

  static Future<T> _storage<T>(
    Future<T> Function(SharedPreferences) action,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      return await action(prefs);
    } catch (_) {
      // SharedPreferences mutates its cache before the disk acknowledges writes.
      // Reload on failure so a retry also retries the failed disk operation.
      try {
        await prefs.reload();
      } catch (_) {}
      rethrow;
    }
  }

  static Future<void> forgetPending(String key) => serialized(
    () => _storage((prefs) async {
      if (!await prefs.remove(key)) {
        throw const FormatException(
          'Could not finish local farm cleanup. Retry the reset.',
        );
      }
    }),
  );

  static Future<void> beginReset({
    required String account,
    required String request,
    required String farm,
    required String confirmation,
  }) => serialized(
    () => _storage((prefs) async {
      if (!await prefs.setString(
        '$pendingResetPrefix$account:$request',
        jsonEncode({
          'request': request,
          'farm': farm,
          'confirmation': confirmation,
        }),
      )) {
        throw const FormatException(
          'Could not prepare the farm reset. Try again.',
        );
      }
    }),
  );

  static Future<String> finishReset({
    required Map result,
    required Set<String> accounts,
    String? pendingKey,
  }) async {
    final replacement = result['farm_id'] as String;
    await clear(
      farms: Set<String>.from(result['previous_farm_ids'] as List),
      replacement: replacement,
      ponds: Set<String>.from(result['pond_ids'] as List),
      accounts: accounts,
    );
    if (pendingKey != null) await forgetPending(pendingKey);
    return replacement;
  }

  static Future<void> recoverPending(SupabaseClient client) async {
    final account = client.auth.currentUser?.id;
    if (account == null) return;
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().where(
      (key) => key.startsWith('$pendingResetPrefix$account:'),
    )) {
      final pending = jsonDecode(prefs.getString(key)!) as Map;
      final result = await client
          .rpc(
            'get_farm_reset_cleanup',
            params: {
              'p_request': pending['request'],
              'p_farm': pending['farm'],
              'p_confirmation': pending['confirmation'],
            },
          )
          .timeout(const Duration(seconds: 30));
      // This read-only RPC never initiates a new destructive request.
      if (result != null) {
        await finishReset(
          result: result as Map,
          accounts: {account},
          pendingKey: key,
        );
      }
    }
  }

  static Future<void> clear({
    required Set<String> farms,
    required String replacement,
    required Set<String> accounts,
    Set<String> ponds = const {},
  }) => serialized(
    () => _storage((prefs) async {
      if (replacement.isEmpty || farms.contains(replacement)) {
        throw const FormatException(
          'Invalid farm reset response. Retry the reset.',
        );
      }
      // Persist the fence before deleting anything. Retrying cleanup is safe.
      if (!await prefs.setStringList(
        resetFarmsKey,
        {...prefs.getStringList(resetFarmsKey) ?? [], ...farms}.toList(),
      )) {
        throw const FormatException(
          'Could not finish local farm cleanup. Retry the reset.',
        );
      }
      if (!await prefs.setStringList(
        resetPondsKey,
        {...prefs.getStringList(resetPondsKey) ?? [], ...ponds}.toList(),
      )) {
        throw const FormatException(
          'Could not finish local farm cleanup. Retry the reset.',
        );
      }
      for (final key in prefs.getKeys()) {
        if (key.startsWith('bluetrace.active-farm.v1:') &&
            accounts.any(
              (account) => key == 'bluetrace.active-farm.v1:$account',
            ) &&
            farms.contains(prefs.getString(key))) {
          if (!await prefs.setString(key, replacement)) {
            throw const FormatException(
              'Could not select the reset farm. Retry the reset.',
            );
          }
        }
        final suggestion = suggestionPrefixes.any(
          (prefix) =>
              key.startsWith('$prefix:') &&
              farms.any((farm) => key.endsWith(':farm:$farm')),
        );
        final report =
            key.startsWith('bluetrace.reports.v1:') &&
            farms.any(
              (farm) => key.endsWith(':$farm') || key.endsWith(':$farm:editor'),
            );
        final legacy = suggestionPrefixes.any(
          (prefix) => accounts.any((account) => key == '$prefix:$account'),
        );
        if ((suggestion || report || legacy) && !await prefs.remove(key)) {
          throw const FormatException(
            'Could not finish local farm cleanup. Retry the reset.',
          );
        }
      }
      final pending = prefs.getStringList('aqualedger.pending.commands.v1');
      if (pending != null) {
        final retained = pending.where((raw) {
          final row = jsonDecode(raw) as Map;
          final payload = row['payload'] as Map?;
          return !ponds.contains(payload?['pondId'] ?? payload?['pond_id']) &&
              !farms.contains(payload?['farmId'] ?? payload?['farm_id']);
        }).toList();
        if (!await prefs.setStringList(
          'aqualedger.pending.commands.v1',
          retained,
        )) {
          throw const FormatException(
            'Could not finish local farm cleanup. Retry the reset.',
          );
        }
      }
    }),
  );
}
