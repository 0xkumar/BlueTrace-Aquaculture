import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'session_provider.dart';

final pondListPreferencesProvider = Provider.autoDispose((ref) {
  return PondListPreferences(accountId: ref.watch(authUserIdProvider));
});

final pondHistoryListPreferencesProvider = Provider.autoDispose((ref) {
  return PondListPreferences.history(accountId: ref.watch(authUserIdProvider));
});

class PondListPreferences {
  PondListPreferences({this.accountId}) : _history = false;
  PondListPreferences.history({this.accountId}) : _history = true;

  static const filters = {
    'all',
    'blocks',
    'running',
    'preparation',
    'ready',
    'starred',
  };
  static const historyFilters = {
    'all',
    'blocks',
    'running',
    'preparation',
    'ready',
  };
  static const sorts = {'doc', 'pondName'};
  final String? accountId;
  final bool _history;
  Set<String> get _filters => _history ? historyFilters : filters;
  String? _resolvedAccount;
  // A page can reopen with a new repository before earlier disk writes finish.
  // Keep pending saves ordered across instances, separately for each account/page.
  static final _pendingWrites = <String, Future<void>>{};

  String _key(SharedPreferences prefs, {String kind = 'filter'}) {
    _resolvedAccount ??=
        accountId ??
        prefs.getString('aqualedger.demo.account-phone.v1') ??
        'demo';
    final page = _history ? 'pond-history' : 'your-ponds';
    // Start the revised Pond History filter on All once, then remember choices.
    final version = _history && kind == 'filter' ? 2 : 1;
    return 'aqualedger.$page.$kind.v$version:$_resolvedAccount';
  }

  Future<String?> loadFilter() async {
    final prefs = await SharedPreferences.getInstance();
    final key = _key(prefs);
    await _pendingWrites[key];
    final saved = prefs.getString(key);
    return _filters.contains(saved) ? saved : null;
  }

  Future<void> saveFilter(String value) {
    if (!_filters.contains(value)) throw ArgumentError.value(value, 'value');
    return _save(value, 'filter');
  }

  Future<String?> loadSort() async {
    final prefs = await SharedPreferences.getInstance();
    final key = _key(prefs, kind: 'sort');
    await _pendingWrites[key];
    final saved = prefs.getString(key);
    return sorts.contains(saved) ? saved : null;
  }

  Future<void> saveSort(String value) {
    if (!sorts.contains(value)) throw ArgumentError.value(value, 'value');
    return _save(value, 'sort');
  }

  Future<int?> loadTabSlot() async {
    final value = await _load('tab-slot');
    return const {'0', '1', '2'}.contains(value) ? int.parse(value!) : null;
  }

  Future<void> saveTabSlot(int value) {
    if (value < 0 || value > 2) throw ArgumentError.value(value, 'value');
    return _save('$value', 'tab-slot');
  }

  Future<String?> loadBlock() async {
    final value = await _load('selected-block');
    return value == null || value.isEmpty ? null : value;
  }

  Future<void> saveBlock(String? value) => _save(value ?? '', 'selected-block');

  static const primaryLayouts = {
    'all,running,starred',
    'all,running,preparation',
    'all,running,ready',
    'all,running,blocks',
    'running,ready,all',
    'running,preparation,all',
    'running,preparation,ready',
  };

  Future<String?> loadPrimaryLayout() async {
    final value = await _load('primary-layout');
    return primaryLayouts.contains(value) ? value : null;
  }

  Future<void> savePrimaryLayout(String value) {
    if (!primaryLayouts.contains(value)) {
      throw ArgumentError.value(value, 'value');
    }
    return _save(value, 'primary-layout');
  }

  Future<String?> _load(String kind) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _key(prefs, kind: kind);
    await _pendingWrites[key];
    return prefs.getString(key);
  }

  Future<void> _save(String value, String kind) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _key(prefs, kind: kind);
    final write = (_pendingWrites[key] ?? Future<void>.value()).then((_) async {
      if (!await prefs.setString(key, value)) {
        throw StateError('Could not remember the pond $kind');
      }
    });
    final settled = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _pendingWrites[key] = settled;
    unawaited(
      settled.then((_) {
        if (identical(_pendingWrites[key], settled)) {
          _pendingWrites.remove(key);
        }
      }),
    );
    await write;
  }
}
