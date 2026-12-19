import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class PendingDemoNurseryCommit extends FormatException {
  const PendingDemoNurseryCommit(super.message);
}

/// A durable intent allows an interrupted demo save to finish without applying
/// stock arithmetic twice. Each value is the complete intended final snapshot.
abstract final class DemoNurseryCommit {
  static const pendingKey = 'aqualedger.demo.nursery_pending.v1';
  static Future<void>? _applying;

  static Future<void> recover() async {
    final applying = _applying;
    if (applying != null) return applying;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(pendingKey);
    if (raw == null) return;
    await _apply(prefs, Map<String, dynamic>.from(jsonDecode(raw) as Map));
  }

  static Future<void> save(Map<String, List<String>> snapshots) async {
    await recover();
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(pendingKey, jsonEncode(snapshots))) {
      await prefs.reload();
      throw const FormatException(
        'Could not save the transfer on this device.',
      );
    }
    await _apply(prefs, snapshots);
  }

  static Future<void> _apply(
    SharedPreferences prefs,
    Map<String, dynamic> snapshots,
  ) async {
    final operation = _write(prefs, snapshots);
    _applying = operation;
    try {
      await operation;
    } finally {
      _applying = null;
    }
  }

  static Future<void> _write(
    SharedPreferences prefs,
    Map<String, dynamic> snapshots,
  ) async {
    for (final entry in snapshots.entries) {
      if (!await prefs.setStringList(
        entry.key,
        List<String>.from(entry.value as List),
      )) {
        await prefs.reload();
        throw const PendingDemoNurseryCommit(
          'Could not finish the transfer on this device. Retry to recover it.',
        );
      }
    }
    if (!await prefs.remove(pendingKey)) {
      await prefs.reload();
      throw const PendingDemoNurseryCommit(
        'Retry to finish saving the transfer.',
      );
    }
  }
}
