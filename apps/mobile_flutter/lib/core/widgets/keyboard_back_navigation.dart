import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Covers router pages, imperative pages, dialogs and bottom sheets alike.
class KeyboardBackObserver extends NavigatorObserver
    with WidgetsBindingObserver {
  final _entries = <ModalRoute<dynamic>, _KeyboardPopEntry>{};
  bool _listening = false;

  bool get _keyboardVisible =>
      navigator != null && View.of(navigator!.context).viewInsets.bottom > 0;

  void _attach(Route<dynamic> route) {
    if (route is! ModalRoute<dynamic>) return;
    if (!_listening) {
      WidgetsBinding.instance.addObserver(this);
      _listening = true;
    }
    final entry = _KeyboardPopEntry(_keyboardVisible);
    _entries[route] = entry;
    route.registerPopEntry(entry);
  }

  void _detach(Route<dynamic> route) {
    if (route is! ModalRoute<dynamic>) return;
    final entry = _entries.remove(route);
    if (entry == null) return;
    route.unregisterPopEntry(entry);
    entry.canPopNotifier.dispose();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _attach(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _detach(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _detach(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) _detach(oldRoute);
    if (newRoute != null) _attach(newRoute);
  }

  @override
  void didChangeMetrics() {
    final canPop = !_keyboardVisible;
    for (final entry in _entries.values) {
      entry.canPopNotifier.value = canPop;
    }
  }

  void dispose() {
    if (_listening) WidgetsBinding.instance.removeObserver(this);
    _listening = false;
    for (final route in _entries.keys.toList()) {
      _detach(route);
    }
  }
}

class _KeyboardPopEntry extends PopEntry<Object?> {
  _KeyboardPopEntry(bool keyboardVisible)
    : canPopNotifier = ValueNotifier(!keyboardVisible);

  @override
  final ValueNotifier<bool> canPopNotifier;

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (!didPop && !canPopNotifier.value) dismissAppKeyboard();
  }
}

void dismissAppKeyboard() {
  FocusManager.instance.primaryFocus?.unfocus();
  unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.hide'));
}

/// iOS disables its native route swipe while PopEntry blocks a keyboard pop.
/// Keep the leading edge available to dismiss the keyboard on every route.
class KeyboardBackBoundary extends StatelessWidget {
  const KeyboardBackBoundary({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final visible = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS || !visible) {
      return child;
    }
    final direction = Directionality.of(context) == TextDirection.ltr
        ? 1.0
        : -1.0;
    var distance = 0.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        PositionedDirectional(
          start: 0,
          top: 0,
          bottom: 0,
          width: 24,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: (_) => distance = 0,
            onHorizontalDragUpdate: (details) =>
                distance += details.delta.dx * direction,
            onHorizontalDragEnd: (details) {
              if (distance >= 48 ||
                  (distance > 0 &&
                      details.velocity.pixelsPerSecond.dx * direction >= 300)) {
                dismissAppKeyboard();
              }
            },
          ),
        ),
      ],
    );
  }
}
