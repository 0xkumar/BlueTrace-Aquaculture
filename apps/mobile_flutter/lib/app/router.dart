import 'package:go_router/go_router.dart';
import '../core/config/app_config.dart';
import '../core/widgets/page_navigation.dart';
import '../features/farmer/chart_calculator_screen.dart';
import '../core/models/models.dart';
import '../features/auth/auth_screens.dart';
import '../features/farmer/farmer_screens.dart';
import '../features/farmer/seed_screens.dart';
import '../features/buyer/harvest_opportunities_screen.dart';
import '../features/farmer/harvest_contact.dart';
import '../features/hatchery/hatchery_screens.dart';

final appRouter = GoRouter(
  initialLocation: '/login',
  redirect: (context, state) {
    // Supabase Flutter receives this link through its own app-links listener
    // and exchanges the code for a session.  If Flutter forwards the same
    // native link to GoRouter too, keep the router on a valid app page while
    // the auth listener finishes that exchange.
    if (state.uri.scheme == AppConfig.authCallbackScheme &&
        state.uri.host == AppConfig.authCallbackHost) {
      return '/login';
    }

    final path = state.uri.path;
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
              path: '/farmer/harvest-support',
              builder: (c, s) => const HarvestContactScreen(),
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
              path: '/farmer/home',
              builder: (c, s) => const FarmerHomeScreen(),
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
              builder: (c, s) =>
                  DailyRecordsScreen(pondId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/farmer/pond/:id/history',
              builder: (c, s) =>
                  PondHistoryScreen(pondId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/farmer/pond/:id/insights',
              builder: (c, s) =>
                  PondInsightsScreen(pondId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/farmer/market',
              builder: (c, s) => const FarmerMarketScreen(),
            ),
            GoRoute(
              path: '/farmer/calculator',
              builder: (c, s) => FarmerCalculatorScreen(
                initialSpecies: s.uri.queryParameters['species'] == 'tiger'
                    ? Species.tiger
                    : Species.vannamei,
              ),
            ),
            for (final tool in CalculatorTool.values)
              GoRoute(
                path: '/farmer/calculator/${tool.name}',
                builder: (c, s) => ChartCalculatorDetailScreen(
                  tool: tool,
                  species: s.uri.queryParameters['species'] == 'tiger'
                      ? Species.tiger
                      : Species.vannamei,
                ),
              ),
            GoRoute(
              path: '/farmer/activity',
              builder: (c, s) => const FarmerActivityScreen(),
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
              builder: (context, state) => PageNavigation(
                path: state.uri.path,
                child: route.builder!(context, state),
              ),
            ),
          )
          .toList(),
);
