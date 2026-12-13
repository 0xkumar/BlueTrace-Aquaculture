import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/crop_name.dart';
import '../domain/store_pl_purchase.dart';
import 'session_provider.dart';

final localCropsRepositoryProvider = Provider(
  (ref) => LocalCropsRepository(accountId: ref.watch(authUserIdProvider)),
);

final localCropsProvider = FutureProvider.autoDispose((ref) async {
  final repository = ref.watch(localCropsRepositoryProvider);
  final entries = await repository.entries();
  if (!ref.mounted) return entries;
  final current = repository.now();
  final day = storePlToday(now: current);
  // Refresh expiring local suggestions at app-calendar midnight.
  var next = DateTime.utc(
    day.year,
    day.month,
    day.day + 1,
  ).subtract(const Duration(hours: 5, minutes: 30));
  for (final entry in entries) {
    if (entry.expiresAt.isBefore(next)) next = entry.expiresAt;
  }
  final remaining = next.difference(current);
  final timer = Timer(
    remaining.isNegative ? Duration.zero : remaining,
    ref.invalidateSelf,
  );
  ref.onDispose(timer.cancel);
  return entries;
}, retry: (_, _) => null);

class LocalCropName {
  const LocalCropName({required this.name, required this.expiresAt});
  final String name;
  final DateTime expiresAt;
  Map<String, String> toJson() => {
    'name': name,
    'expires_at': expiresAt.toUtc().toIso8601String(),
  };
}

/// Account-specific device suggestions. Expiry never changes a saved cycle.
class LocalCropsRepository {
  LocalCropsRepository({this.accountId, DateTime Function()? now})
    : now = now ?? DateTime.now;

  final String? accountId;
  final DateTime Function() now;
  static Future<void>? _pending;

  String _key(SharedPreferences prefs) =>
      'aqualedger.crops.local.v1:${accountId ?? prefs.getString('aqualedger.demo.account-phone.v1') ?? 'demo'}';

  static DateTime sixMonthsAfter(DateTime added) {
    final target = added.isUtc ? DateTime.utc : DateTime.new;
    final lastDay = target(added.year, added.month + 7, 0).day;
    return target(
      added.year,
      added.month + 6,
      added.day > lastDay ? lastDay : added.day,
      added.hour,
      added.minute,
      added.second,
      added.millisecond,
      added.microsecond,
    );
  }

  Future<T> _serialized<T>(
    Future<T> Function(SharedPreferences prefs, String key) action,
  ) {
    // Reserve the operation before awaiting preferences, including its first load.
    final previous = _pending;
    final gate = Completer<void>();
    _pending = gate.future;
    Future<T> run() async {
      try {
        await previous;
        final prefs = await SharedPreferences.getInstance();
        return await action(prefs, _key(prefs));
      } finally {
        if (identical(_pending, gate.future)) _pending = null;
        gate.complete();
      }
    }

    return run();
  }

  List<LocalCropName> _read(SharedPreferences prefs, String key) {
    final unique = <String, LocalCropName>{};
    final current = now();
    for (final raw in prefs.getStringList(key) ?? <String>[]) {
      try {
        final row = jsonDecode(raw) as Map<String, dynamic>;
        final name = CropName.validate(row['name'] as String);
        final expires = DateTime.parse(row['expires_at'] as String);
        if (!expires.isAfter(current) || CropName.standardYear(name) != null) {
          continue;
        }
        final existing = unique[CropName.key(name)];
        if (existing == null || expires.isBefore(existing.expiresAt)) {
          unique[CropName.key(name)] = LocalCropName(
            name: name,
            expiresAt: expires,
          );
        }
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      }
    }
    return unique.values.toList()
      ..sort((a, b) => CropName.key(a.name).compareTo(CropName.key(b.name)));
  }

  Future<void> _write(
    SharedPreferences prefs,
    String key,
    List<LocalCropName> entries,
  ) async {
    final previous = prefs.getStringList(key);
    try {
      if (await prefs.setStringList(
        key,
        entries.map((e) => jsonEncode(e.toJson())).toList(),
      )) {
        return;
      }
    } catch (_) {
      // Restore the in-memory preferences cache as well as reporting the failure.
    }
    try {
      if (previous == null) {
        await prefs.remove(key);
      } else {
        await prefs.setStringList(key, previous);
      }
    } catch (_) {
      // The write still failed; keep its actionable error below.
    }
    throw const FormatException(
      'Could not remember this crop on this device. Try again.',
    );
  }

  Future<List<LocalCropName>> entries() => _serialized((prefs, key) async {
    final entries = _read(prefs, key);
    final cleaned = entries.map((e) => jsonEncode(e.toJson())).toList();
    if (jsonEncode(prefs.getStringList(key) ?? <String>[]) !=
        jsonEncode(cleaned)) {
      await _write(prefs, key, entries);
    }
    return entries;
  });

  Future<String> add(String raw) => _serialized((prefs, key) async {
    final name = CropName.validate(raw);
    if (CropName.standardYear(name) != null) {
      throw const FormatException(
        'Seasonal crop labels are no longer used. Cycles use their number and stocking date.',
      );
    }
    final entries = _read(prefs, key);
    for (final existing in entries) {
      if (CropName.key(existing.name) == CropName.key(name)) {
        return existing.name;
      }
    }
    entries.add(LocalCropName(name: name, expiresAt: sixMonthsAfter(now())));
    await _write(prefs, key, entries);
    return name;
  });
}
