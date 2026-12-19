import '../features/farmer/reports/reports_screen.dart';
import 'package:flutter/material.dart' show MaterialPage, MediaQuery;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../features/blogs/cultivation_blog.dart';
import '../features/blogs/cultivation_blogs_screen.dart';
import '../features/support/community_screens.dart';
import 'package:go_router/go_router.dart';
import '../core/config/app_config.dart';
import '../core/widgets/page_navigation.dart';
import '../core/widgets/farm_page_scope.dart';
import '../core/widgets/keyboard_back_navigation.dart';
import '../features/farmer/chart_calculator_screen.dart';
import '../features/farmer/today_prices_screen.dart';
import '../features/farmer/farm_activity_screen.dart';
import '../features/farmer/quick_input_screen.dart';
import '../features/farmer/quick_cycle_screen.dart';
import '../features/farmer/inventory_screen.dart';
import '../features/farmer/farmer_home_destinations.dart';
import '../features/farmer/nursery_shifting_screen.dart';
import '../features/farmer/pond_economics_screen.dart';
import '../features/farmer/pond_cycles_screen.dart';
import '../features/farmer/pond_history_browser_screen.dart';
import '../features/farmer/pond_cycle_overview_screen.dart';
import '../features/farmer/pond_sharing_screen.dart';
import '../core/models/models.dart';
import '../features/auth/auth_screens.dart';
import '../features/auth/startup_screen.dart';
import '../features/farmer/farmer_screens.dart';
import '../features/farmer/farm_settings_screen.dart';
import '../features/farmer/farm_workspace_screen.dart';
import '../features/farmer/edit_pond_blocks_screen.dart';
import '../features/farmer/pond_history_screen.dart' as redesigned_history;
import '../features/farmer/seed_screens.dart';
import '../features/buyer/harvest_opportunities_screen.dart';
import '../features/farmer/harvest_contact.dart';
import '../features/hatchery/hatchery_screens.dart';
import 'route_access_guard.dart';

final routeAccessGuard = RouteAccessGuard(
  currentUserId: () => Supabase.instance.client.auth.currentUser?.id,
  loadProfile: (userId) => Supabase.instance.client
      .from('profiles')
      .select('user_type,status')
      .eq('id', userId)
      .maybeSingle(),
);

final appRouter = GoRouter(
  observers: [KeyboardBackObserver()],
  initialLocation: '/startup',
  redirect: (context, state) async {
    // Supabase Flutter receives this link through its own app-links listener
    // and exchanges the code for a session.  If Flutter forwards the same
    // native link to GoRouter too, keep the router on a valid app page while
    // the auth listener finishes that exchange.
    if (state.uri.scheme == AppConfig.authCallbackScheme &&
        state.uri.host == AppConfig.authCallbackHost) {
      return '/login';
    }

    final path = state.uri.path;
    if (path != '/login' && path != '/startup') {
      String? role;
      if (AppConfig.hasSupabase) {
        role = await routeAccessGuard.activeRole();
        if (role == null) return '/login';
      } else {
        final prefs = await SharedPreferences.getInstance();
        final phone = prefs.getString('aqualedger.demo.account-phone.v1');
        if (phone != null) {
          role = prefs.getString(
            'aqualedger.demo.role.${phone.substring(1)}.v1',
          );
        }
      }
      if (role == 'TECHNICIAN' && !path.startsWith('/technician/questions')) {
        return '/technician/questions';
      }
      if (path.startsWith('/technician/') &&
          role != 'TECHNICIAN' &&
          role != 'ADMIN') {
        return '/role';
      }
    }

    if (path == '/farmer/market') return '/farmer/today-prices';
    if (path == '/farmer/activity') return '/farmer/farm-activity';
    if (path.startsWith('/buyer/') &&
        ![
          '/buyer/home',
          '/buyer/onboarding',
          '/buyer/application',
        ].contains(path)) {
      return '/buyer/home';
    }
    return null;
  },
  routes:
      [
            GoRoute(
              path: '/buyer/application',
              builder: (c, s) => const BuyerApplicationScreen(),
            ),
            GoRoute(
              path: '/farmer/inventory',
              builder: (c, s) => const InventoryScreen(),
            ),
            GoRoute(
              path: '/farmer/hatcheries',
              builder: (c, s) =>
                  const FarmerHomePlaceholderScreen(title: 'Hatcheries'),
            ),
            GoRoute(
              path: '/farmer/blogs',
              builder: (c, s) => CultivationBlogsScreen(
                initialCategory: BlogCategory.fromSlug(
                  s.uri.queryParameters['category'],
                ),
              ),
            ),
            GoRoute(
              path: '/farmer/blogs/:id',
              builder: (c, s) =>
                  CultivationBlogArticleScreen(id: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/farmer/news',
              builder: (c, s) => const FarmerHomePlaceholderScreen(
                title: 'News',
                message: 'News is coming soon.',
              ),
            ),
            GoRoute(
              path: '/farmer/notifications',
              builder: (c, s) => const FarmerHomePlaceholderScreen(
                title: 'Notifications',
                message: 'Notifications are coming soon.',
              ),
            ),
            GoRoute(
              path: '/farmer/farm-settings',
              builder: (c, s) => const FarmWorkspaceScreen(),
            ),
            GoRoute(
              path: '/farmer/create-farm',
              builder: (c, s) => const FarmCreateScreen(),
            ),
            GoRoute(
              path: '/farmer/reset-farm-data',
              builder: (c, s) => const FarmSettingsScreen(),
            ),
            GoRoute(
              path: '/farmer/shared-cycle/:code',
              builder: (c, s) =>
                  SharedPondScreen(code: s.pathParameters['code']!),
            ),
            GoRoute(
              path: '/farmer/harvest-support',
              builder: (c, s) => const HarvestContactScreen(),
            ),
            GoRoute(
              path: '/startup',
              builder: (c, s) => const LoginScreen(showStartup: true),
            ),
            GoRoute(path: '/login', builder: (c, s) => const LoginScreen()),
            GoRoute(path: '/role', builder: (c, s) => const RoleSelectScreen()),
            GoRoute(
              path: '/join-farm',
              builder: (c, s) => const JoinFarmScreen(),
            ),
            GoRoute(
              path: '/farmer/onboarding',
              builder: (c, s) => const FarmerOnboardingScreen(),
            ),
            GoRoute(
              path: '/buyer/onboarding',
              builder: (c, s) => const BuyerOnboardingScreen(),
            ),
            GoRoute(
              path: '/hatchery/onboarding',
              builder: (c, s) => const HatcheryOnboardingScreen(),
            ),
            GoRoute(
              path: '/hatchery/application',
              builder: (c, s) => const HatcheryApplicationScreen(),
            ),
            GoRoute(
              path: '/farmer/ponds',
              builder: (c, s) => const FarmerPondsScreen(),
            ),
            GoRoute(
              path: '/farmer/blocks/:id',
              builder: (c, s) => FarmerPondsScreen.block(
                blockId: s.pathParameters['id']!,
                blockName: s.extra as String?,
              ),
            ),
            GoRoute(
              path: '/farmer/edit-blocks',
              builder: (c, s) => const EditPondBlocksScreen(),
            ),
            GoRoute(
              path: '/farmer/reports',
              builder: (c, s) => const ReportsScreen(),
            ),
            GoRoute(
              path: '/farmer/pond-history',
              builder: (c, s) => const PondHistoryBrowserScreen(),
            ),
            GoRoute(
              path: '/farmer/pond-history/blocks/:id',
              builder: (c, s) => FarmerPondsScreen.block(
                blockId: s.pathParameters['id']!,
                blockName: s.extra as String?,
                historyOnly: true,
              ),
            ),
            GoRoute(
              path: '/farmer/pond-insights',
              builder: (c, s) => const FarmerPondsScreen(insightsOnly: true),
            ),
            GoRoute(
              path: '/farmer/today-prices',
              builder: (c, s) => const TodayPricesScreen(),
            ),
            GoRoute(
              path: '/farmer/farm-activity',
              builder: (c, s) => const FarmActivityScreen(),
            ),
            GoRoute(
              path: '/farmer/home',
              builder: (c, s) => const FarmerHomeScreen(),
            ),
            GoRoute(
              path: '/farmer/quick-input/start-cycle',
              builder: (c, s) =>
                  QuickCycleScreen(pondId: s.uri.queryParameters['pond']),
            ),
            for (final kind in QuickInputKind.values)
              GoRoute(
                path: '/farmer/quick-input/${kind.name}',
                builder: (c, s) => QuickInputScreen(
                  kind: kind,
                  initialPondId: s.uri.queryParameters['pond'],
                ),
              ),
            GoRoute(
              path: '/farmer/seed-purchases',
              builder: (c, s) => const SeedPurchasesScreen(),
            ),
            GoRoute(
              path: '/farmer/seed-purchase/new',
              builder: (c, s) => NewSeedPurchaseScreen(
                hatcheryId: s.uri.queryParameters['hatchery'],
              ),
            ),
            GoRoute(
              path: '/farmer/stock-pond',
              builder: (c, s) => StockPondScreen(
                pondId: s.uri.queryParameters['pond'],
                purchaseId: s.uri.queryParameters['purchase'],
                stockId: s.uri.queryParameters['stock'],
              ),
            ),
            GoRoute(
              path: '/farmer/pond/:id/seed',
              builder: (c, s) =>
                  PondSeedScreen(pondId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/farmer/pond/:id',
              builder: (c, s) =>
                  PondDetailScreen(pondId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/farmer/pond/:id/records',
              // Keep old links working while using the same swipeable page as
              // Quick Input > Feed. The separate Daily Records page is retired.
              builder: (c, s) => QuickInputScreen(
                kind: QuickInputKind.feed,
                initialPondId: s.pathParameters['id']!,
              ),
            ),
            GoRoute(
              path: '/farmer/pond/:id/nursery-shifting',
              builder: (c, s) =>
                  NurseryShiftingScreen(pondId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/farmer/pond/:id/cycles',
              builder: (c, s) =>
                  PondCyclesScreen(pondId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/farmer/pond/:id/cycles/:cycleId',
              builder: (c, s) => PondCycleOverviewScreen(
                pondId: s.pathParameters['id']!,
                cycleId: s.pathParameters['cycleId']!,
              ),
            ),
            GoRoute(
              path: '/farmer/pond/:id/cycles/:cycleId/records',
              builder: (c, s) => redesigned_history.PondHistoryDetailScreen(
                pondId: s.pathParameters['id']!,
                cycleId: s.pathParameters['cycleId']!,
                initialIndex:
                    (int.tryParse(s.uri.queryParameters['tab'] ?? '') ?? 0)
                        .clamp(0, 7)
                        .toInt(),
              ),
            ),
            GoRoute(
              path: '/farmer/pond/:id/history',
              builder: (c, s) => redesigned_history.PondHistoryScreen(
                pondId: s.pathParameters['id']!,
              ),
            ),
            GoRoute(
              path: '/farmer/pond/:id/insights',
              builder: (c, s) =>
                  PondInsightsScreen(pondId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/farmer/pond/:id/economics',
              builder: (c, s) =>
                  PondEconomicsScreen(pondId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/farmer/calculator',
              builder: (c, s) => const FarmerCalculatorScreen(),
            ),
            for (final tool in CalculatorTool.values)
              GoRoute(
                path: '/farmer/calculator/${tool.name}',
                builder: (c, s) => ChartCalculatorDetailScreen(
                  tool: tool,
                  species: Species.vannamei,
                ),
              ),
            GoRoute(
              path: '/farmer/ask-expert',
              builder: (c, s) => const CommunityFeedScreen(),
            ),
            GoRoute(
              path: '/farmer/ask-expert/new',
              builder: (c, s) => const CommunityComposeScreen(),
            ),
            GoRoute(
              path: '/farmer/ask-expert/:id',
              builder: (c, s) =>
                  CommunityThreadScreen(id: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/technician/questions',
              builder: (c, s) => const CommunityFeedScreen(technician: true),
            ),
            GoRoute(
              path: '/technician/questions/new',
              builder: (c, s) => const CommunityComposeScreen(technician: true),
            ),
            GoRoute(
              path: '/technician/questions/:id',
              builder: (c, s) => CommunityThreadScreen(
                id: s.pathParameters['id']!,
                technician: true,
              ),
            ),
            GoRoute(
              path: '/farmer/profile',
              builder: (c, s) => const FarmerProfileScreen(),
            ),
            GoRoute(
              path: '/farmer/add-pond',
              builder: (c, s) => const AddPondScreen(),
            ),
            GoRoute(
              path: '/farmer/team',
              builder: (c, s) => const TeamScreen(),
            ),
            GoRoute(
              path: '/farmer/deal/:buyerId',
              builder: (c, s) => const HarvestContactScreen(),
            ),
            GoRoute(
              path: '/farmer/harvest/:id',
              builder: (c, s) => const HarvestContactScreen(),
            ),
            GoRoute(
              path: '/farmer/seed-agreement/:id',
              builder: (c, s) =>
                  SeedPurchaseDetailScreen(id: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/buyer/home',
              builder: (c, s) => const BuyerOpportunitiesScreen(),
            ),
            GoRoute(
              path: '/hatchery/home',
              builder: (c, s) => const HatcheryHomeScreen(),
            ),
            GoRoute(
              path: '/hatchery/availability',
              builder: (c, s) => const HatcheryAvailabilityScreen(),
            ),
            GoRoute(
              path: '/hatchery/agreements',
              builder: (c, s) => const SeedPurchasesScreen(hatchery: true),
            ),
            GoRoute(
              path: '/hatchery/agreement/:id',
              builder: (c, s) => SeedPurchaseDetailScreen(
                id: s.pathParameters['id']!,
                hatchery: true,
              ),
            ),
            GoRoute(
              path: '/hatchery/reviews',
              builder: (c, s) => const HatcheryReviewsScreen(),
            ),
            GoRoute(
              path: '/hatchery/profile',
              builder: (c, s) => const HatcheryProfileScreen(),
            ),
          ]
          .map(
            (route) => GoRoute(
              path: route.path,
              // Use the app theme's immediate Android pages and native iOS
              // back swipes without relying on GoRouter's app type detection.
              pageBuilder: (context, state) {
                final child = PageNavigation(
                  path: state.uri.path,
                  child: FarmPageScope(
                    uri: state.uri,
                    child: route.builder!(context, state),
                  ),
                );
                if (state.extra == startupHandoff) {
                  return CustomTransitionPage<void>(
                    key: state.pageKey,
                    transitionDuration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : startupTransitionDuration,
                    transitionsBuilder: buildStartupTransition,
                    child: child,
                  );
                }
                return MaterialPage<void>(key: state.pageKey, child: child);
              },
            ),
          )
          .toList(),
);
