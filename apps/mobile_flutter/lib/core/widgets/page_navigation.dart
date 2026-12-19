import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

/// A destination for directly opened pages, or tabs selected with go().
String? parentDestination(String path) {
  if (path == '/technician/questions') return null;
  if (path.startsWith('/technician/questions/')) return '/technician/questions';
  if (path.startsWith('/farmer/ask-expert/')) return '/farmer/ask-expert';
  if (path.startsWith('/farmer/blogs/')) return '/farmer/blogs';
  if (path.startsWith('/farmer/calculator/')) return '/farmer/calculator';
  if (path.startsWith('/farmer/blocks/')) return '/farmer/ponds';
  if (path == '/farmer/create-farm' || path == '/farmer/reset-farm-data') {
    return '/farmer/farm-settings';
  }
  if (path == '/farmer/farm-settings') return '/farmer/profile';
  if (path == '/farmer/edit-blocks') return '/farmer/ponds';
  if (path == '/startup' || path == '/login' || path.endsWith('/home')) {
    return null;
  }
  if (path == '/role') return '/login';
  if (path == '/join-farm' ||
      path.endsWith('/onboarding') ||
      path.endsWith('/application')) {
    return '/role';
  }
  final pond = RegExp(
    r'^/farmer/pond/([^/]+)/(records|insights|seed|history|cycles|nursery-shifting|economics)$',
  ).firstMatch(path);
  if (pond != null) return '/farmer/pond/${pond.group(1)}';
  if (path.startsWith('/farmer/seed-agreement/') ||
      path == '/farmer/seed-purchase/new') {
    return '/farmer/seed-purchases';
  }
  if (path.startsWith('/hatchery/agreement/')) return '/hatchery/agreements';
  if (path.startsWith('/hatchery/')) return '/hatchery/home';
  if (path.startsWith('/buyer/')) return '/buyer/home';
  return '/farmer/home';
}

class PageNavigation extends StatefulWidget {
  const PageNavigation({super.key, required this.path, required this.child});
  final String path;
  final Widget child;

  @override
  State<PageNavigation> createState() => _PageNavigationState();
}

class _PageNavigationState extends State<PageNavigation> {
  bool _confirming = false;
  bool _requestingPop = false;
  double _keyboardSwipeDistance = 0;

  bool get _keyboardVisible =>
      MediaQuery.viewInsetsOf(context).bottom > 0 ||
      View.of(context).viewInsets.bottom > 0;

  Future<void> _back() async {
    // A back gesture can reach Flutter before Android has hidden the IME.
    // Check here as well as in canPop so toolbar Back follows the same rule.
    if (_keyboardVisible) {
      FocusManager.instance.primaryFocus?.unfocus();
      await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      return;
    }
    if (_requestingPop) return;
    if (Navigator.of(context).canPop()) {
      _requestingPop = true;
      try {
        await Navigator.of(context).maybePop();
      } finally {
        _requestingPop = false;
      }
      return;
    }
    final parent = parentDestination(widget.path);
    if (parent != null) {
      context.go(parent);
      return;
    }
    if (_confirming ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    _confirming = true;
    final close = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Close BlueTrace?'),
        content: const Text('You can reopen the app to continue.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay in app'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Close app'),
          ),
        ],
      ),
    );
    _confirming = false;
    if (close == true && mounted) await SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final hasHistory = Navigator.of(context).canPop();
    final hasParent = parentDestination(widget.path) != null;
    final keyboardVisible = _keyboardVisible;
    final content = _NavigationScope(
      showBack: hasHistory || hasParent,
      onBack: _back,
      child: widget.child,
    );
    final showKeyboardSwipe =
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        keyboardVisible &&
        (hasHistory || hasParent);
    final sign = Directionality.of(context) == TextDirection.ltr ? 1.0 : -1.0;
    return PopScope<Object?>(
      canPop:
          !keyboardVisible &&
          (hasHistory ||
              (!hasParent &&
                  (kIsWeb || defaultTargetPlatform != TargetPlatform.android))),
      onPopInvokedWithResult: (didPop, result) {
        // A child may block Back to confirm unsaved changes. Let it handle
        // that attempt once instead of sending another pop to the same route.
        if (!didPop && (keyboardVisible || !hasHistory)) _back();
      },
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          content,
          // Cupertino's route swipe is disabled by canPop=false. Keep its
          // leading edge available to dismiss the keyboard, without claiming
          // horizontal gestures over the form or its swipeable tabs.
          if (showKeyboardSwipe)
            PositionedDirectional(
              start: 0,
              top: 0,
              bottom: 0,
              width: 24,
              child: GestureDetector(
                key: const ValueKey('keyboard-dismiss-back-edge'),
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: (_) => _keyboardSwipeDistance = 0,
                onHorizontalDragUpdate: (details) {
                  _keyboardSwipeDistance += details.delta.dx * sign;
                },
                onHorizontalDragEnd: (details) {
                  if (_keyboardSwipeDistance >= 48 ||
                      (_keyboardSwipeDistance > 0 &&
                          details.velocity.pixelsPerSecond.dx * sign >= 300)) {
                    _back();
                  }
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _NavigationScope extends InheritedWidget {
  const _NavigationScope({
    required this.showBack,
    required this.onBack,
    required super.child,
  });
  final bool showBack;
  final VoidCallback onBack;

  @override
  bool updateShouldNotify(_NavigationScope oldWidget) => true;
}

/// Also works in isolated screens and normal Navigator routes.
Widget? pageBackButton(BuildContext context) {
  final scope = context.dependOnInheritedWidgetOfExactType<_NavigationScope>();
  if (scope == null) return null;
  return scope.showBack ? BackButton(onPressed: scope.onBack) : null;
}
