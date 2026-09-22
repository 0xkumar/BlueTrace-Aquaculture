import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

/// A destination for directly opened pages, or tabs selected with go().
String? parentDestination(String path) {
  if (path.startsWith('/farmer/calculator/')) return '/farmer/calculator';
  if (path == '/login' || path.endsWith('/home')) return null;
  if (path == '/role') return '/login';
  if (path == '/join-farm' ||
      path.endsWith('/onboarding') ||
      path.endsWith('/application')) {
    return '/role';
  }
  final pond = RegExp(
    r'^/farmer/pond/([^/]+)/(records|insights|seed|history)$',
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

  Future<void> _back() async {
    if (Navigator.of(context).canPop()) {
      await Navigator.of(context).maybePop();
      return;
    }
    final parent = parentDestination(widget.path);
    if (parent != null) {
      final species = GoRouterState.of(context).uri.queryParameters['species'];
      context.go(
        parent == '/farmer/calculator' && species != null
            ? '$parent?species=$species'
            : parent,
      );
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
    return PopScope<Object?>(
      canPop:
          hasHistory ||
          (!hasParent &&
              (kIsWeb || defaultTargetPlatform != TargetPlatform.android)),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _back();
      },
      child: _NavigationScope(
        showBack: hasHistory || hasParent,
        onBack: _back,
        child: widget.child,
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
