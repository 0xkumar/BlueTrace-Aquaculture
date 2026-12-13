import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'session_provider.dart';

/// Unfinished form values for one authenticated app session, held only in RAM.
class SessionDraftStore {
  final Map<String, SessionDraftSnapshot> _drafts = {};
  final Map<String, SessionDraftSnapshot> _completed = {};
  final Map<String, int> _generations = {};
  bool _active = true;

  SessionDraftSnapshot? read(String key) => _active ? _drafts[key] : null;

  int generation(String key) => _generations[key] ?? 0;

  void write(String key, SessionDraftSnapshot value, {int? generation}) {
    if (!_active) return;
    final completed = _completed[key];
    if (generation != null &&
        generation < this.generation(key) &&
        completed != null &&
        value.sameValues(completed)) {
      return;
    }
    _drafts[key] = value;
  }

  void complete(
    String key,
    SessionDraftSnapshot submitted, {
    SessionDraftSnapshot Function(SessionDraftSnapshot)? retain,
  }) {
    if (!_active) return;
    _generations[key] = generation(key) + 1;
    _completed[key] = submitted;
    final current = _drafts[key];
    if (current != null && retain != null) {
      _drafts[key] = retain(current);
    } else if (current?.sameValues(submitted) == true) {
      _drafts.remove(key);
    }
  }

  void remove(String key) {
    if (_active) _drafts.remove(key);
  }

  void expire() {
    _active = false;
    _drafts.clear();
    _completed.clear();
    _generations.clear();
  }

  bool get active => _active;
}

/// A memento made from values, never from controllers, widgets or focus nodes.
@immutable
class SessionDraftSnapshot {
  SessionDraftSnapshot({
    required Map<String, String> text,
    required Map<String, Object?> values,
  }) : text = Map.unmodifiable(text),
       values = Map.unmodifiable(values);

  final Map<String, String> text;
  final Map<String, Object?> values;

  bool sameValues(SessionDraftSnapshot other) =>
      draftValuesEqual(text, other.text) &&
      draftValuesEqual(values, other.values);
}

final sessionDraftStoreProvider = Provider<SessionDraftStore>((ref) {
  ref.watch(authUserIdProvider);
  final store = SessionDraftStore();
  ref.onDispose(store.expire);
  return store;
});

bool draftValuesEqual(Object? first, Object? second) {
  if (identical(first, second)) return true;
  if (first is Map && second is Map) {
    return first.length == second.length &&
        first.keys.every(
          (key) =>
              second.containsKey(key) &&
              draftValuesEqual(first[key], second[key]),
        );
  }
  if (first is List && second is List) {
    return first.length == second.length &&
        List.generate(
          first.length,
          (index) => index,
        ).every((index) => draftValuesEqual(first[index], second[index]));
  }
  if (first is Set && second is Set) return setEquals(first, second);
  return first == second;
}
