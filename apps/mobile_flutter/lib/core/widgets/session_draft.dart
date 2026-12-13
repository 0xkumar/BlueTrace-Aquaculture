import 'package:flutter/material.dart';

import '../data/session_drafts.dart';
export '../data/session_drafts.dart' show sessionDraftStoreProvider;

class SessionDraftValue<V> {
  const SessionDraftValue(this.name, this.read, this.write);
  final String name;
  final V Function() read;
  final void Function(V value) write;
  Object? capture() => read();
  void restore(Object? value) => write(value as V);
}

class SessionDraftScope extends InheritedWidget {
  const SessionDraftScope({
    super.key,
    required this.store,
    this.onSessionEnded,
    required super.child,
  });
  final SessionDraftStore store;
  final VoidCallback? onSessionEnded;

  static void endSession(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<SessionDraftScope>();
    scope?.store.expire();
    scope?.onSessionEnded?.call();
  }

  static SessionDraftStore? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SessionDraftScope>()?.store;

  @override
  bool updateShouldNotify(SessionDraftScope oldWidget) =>
      store != oldWidget.store;
}

/// Bind a form's plain values to its user, record and context-specific draft.
/// Async forms call [restoreSessionDraft] after loading their current records.
mixin SessionDraftMixin<T extends StatefulWidget> on State<T> {
  String get sessionDraftKey;
  Map<String, TextEditingController> get sessionDraftControllers => const {};
  List<SessionDraftValue> get sessionDraftBindings => const [];
  Map<String, Object?> get sessionDraftValues => {
    for (final field in sessionDraftBindings) field.name: field.capture(),
  };
  void restoreSessionDraftValues(Map<String, Object?> values) {
    for (final field in sessionDraftBindings) {
      if (values.containsKey(field.name)) field.restore(values[field.name]);
    }
  }

  void onSessionDraftRestored() {}
  void restoreSessionDraftContext(Map<String, Object?> values) {}
  bool get sessionDraftReady => true;
  bool get sessionDraftPending => true;

  SessionDraftStore? _sessionDraftStore;
  String? _boundSessionDraftKey;
  SessionDraftSnapshot? _sessionDraftBaseline;
  bool _sessionDraftCleared = false;
  int _sessionDraftGeneration = 0;

  bool get hasSessionDraft =>
      _sessionDraftStore?.read(_boundSessionDraftKey ?? sessionDraftKey) !=
      null;

  void initializeSessionDraft(SessionDraftStore store) {
    if (_sessionDraftStore != null && !identical(store, _sessionDraftStore)) {
      return;
    }
    if (identical(store, _sessionDraftStore) &&
        _boundSessionDraftKey == sessionDraftKey) {
      return;
    }
    _sessionDraftStore = store;
    _boundSessionDraftKey = sessionDraftKey;
    _sessionDraftGeneration = store.generation(sessionDraftKey);
    _sessionDraftBaseline = _captureSessionDraft();
    _sessionDraftCleared = false;
    final saved = store.read(sessionDraftKey);
    if (saved != null) restoreSessionDraftContext(saved.values);
    restoreSessionDraft();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = SessionDraftScope.maybeOf(context);
    if (store != null) initializeSessionDraft(store);
  }

  SessionDraftSnapshot _captureSessionDraft() => SessionDraftSnapshot(
    text: {
      for (final field in sessionDraftControllers.entries)
        field.key: field.value.text,
    },
    values: sessionDraftValues,
  );

  void restoreSessionDraft() {
    if (!sessionDraftReady) return;
    final saved = _sessionDraftStore?.read(
      _boundSessionDraftKey ?? sessionDraftKey,
    );
    if (saved == null) {
      _sessionDraftBaseline = _captureSessionDraft();
      return;
    }
    restoreSessionDraftValues(saved.values);
    for (final field in sessionDraftControllers.entries) {
      final text = saved.text[field.key];
      if (text != null && field.value.text != text) {
        field.value.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
    }
    onSessionDraftRestored();
    _sessionDraftStore?.remove(_boundSessionDraftKey ?? sessionDraftKey);
  }

  void saveSessionDraft() {
    final store = _sessionDraftStore;
    final key = _boundSessionDraftKey;
    if (store == null ||
        key == null ||
        !store.active ||
        !sessionDraftReady ||
        !sessionDraftPending ||
        _sessionDraftCleared) {
      return;
    }
    final snapshot = _captureSessionDraft();
    final baseline = _sessionDraftBaseline;
    if (baseline != null &&
        draftValuesEqual(snapshot.text, baseline.text) &&
        draftValuesEqual(snapshot.values, baseline.values)) {
      store.remove(key);
      return;
    }
    store.write(key, snapshot, generation: _sessionDraftGeneration);
  }

  /// Completion belongs to the submitting form even if its page was closed.
  /// A later edit or a different account must never be removed by that result.
  Future<R> submitSessionDraft<R>(
    Future<R> Function() operation, {
    SessionDraftSnapshot Function(SessionDraftSnapshot)? retain,
  }) async {
    final store = _sessionDraftStore;
    final key = _boundSessionDraftKey;
    final submitted = _captureSessionDraft();
    final result = await operation();
    if (store != null && key != null) {
      store.complete(key, submitted, retain: retain);
    }
    return result;
  }

  /// Loading saved records sets the clean baseline before an unfinished draft
  /// is reapplied. It must never let a backend refresh overwrite that draft.
  void loadedSessionDraft() {
    final store = _sessionDraftStore;
    if (store != null && _boundSessionDraftKey != sessionDraftKey) {
      initializeSessionDraft(store);
      return;
    }
    _sessionDraftBaseline = _captureSessionDraft();
    restoreSessionDraft();
  }

  /// Call only after a successful save, submission, or explicit discard.
  void clearSessionDraft({bool keepOtherDrafts = false}) {
    _sessionDraftStore?.remove(_boundSessionDraftKey ?? sessionDraftKey);
    if (keepOtherDrafts) {
      _sessionDraftBaseline = null;
      _sessionDraftCleared = false;
      saveSessionDraft();
      return;
    }
    _sessionDraftCleared = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _sessionDraftBaseline = _captureSessionDraft();
      _sessionDraftCleared = false;
    });
  }

  @override
  void deactivate() {
    saveSessionDraft();
    super.deactivate();
  }
}
