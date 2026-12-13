import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/data/session_provider.dart';
import '../core/widgets/session_draft.dart';
import '../core/widgets/keyboard_back_navigation.dart';
import 'router.dart';
import 'theme.dart';

class AquaLedgerApp extends ConsumerWidget {
  const AquaLedgerApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(authUserIdProvider, (previous, next) {
      if (previous != next) {
        routeAccessGuard.clear();
        if (previous != null) appRouter.go('/login');
      }
    });
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'BlueTrace',
      theme: AquaTheme.light,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: AquaColors.background,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: SessionDraftScope(
          store: ref.watch(sessionDraftStoreProvider),
          onSessionEnded: () => ref.invalidate(sessionDraftStoreProvider),
          child: KeyboardBackBoundary(child: child!),
        ),
      ),
      routerConfig: appRouter,
    );
  }
}
