import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class PendingCommand {
  PendingCommand({
    required this.id,
    required this.type,
    required this.payload,
    required this.createdAt,
  });
  final String id, type;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type,
    'payload': payload,
    'createdAt': createdAt.toIso8601String(),
  };
  factory PendingCommand.fromJson(Map<String, dynamic> j) => PendingCommand(
    id: j['id'],
    type: j['type'],
    payload: Map<String, dynamic>.from(j['payload']),
    createdAt: DateTime.parse(j['createdAt']),
  );
}

class LocalCommandQueue {
  static const _key = 'aqualedger.pending.commands.v1';
  Future<List<PendingCommand>> read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_key) ?? const [];
    return raw.map((e) => PendingCommand.fromJson(jsonDecode(e))).toList();
  }

  Future<PendingCommand> enqueue(
    String type,
    Map<String, dynamic> payload,
  ) async {
    final cmd = PendingCommand(
      id: const Uuid().v4(),
      type: type,
      payload: payload,
      createdAt: DateTime.now(),
    );
    final all = await read()
      ..add(cmd);
    await _write(all);
    return cmd;
  }

  Future<void> remove(String id) async {
    final all = await read();
    all.removeWhere((c) => c.id == id);
    await _write(all);
  }

  Future<void> _write(List<PendingCommand> all) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _key,
      all.map((c) => jsonEncode(c.toJson())).toList(),
    );
  }
}
