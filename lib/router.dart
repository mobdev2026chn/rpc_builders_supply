import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'data/models/order.dart';
import 'features/auth/become_vendor_screen.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/register_screen.dart';
import 'features/auth/splash_screen.dart';
import 'features/customer/cart/bulk_quote_screen.dart';
import 'features/customer/cart/cart_screen.dart';
import 'features/customer/calculator/material_calc_screen.dart';
import 'features/customer/calculator/material_calculator_screen.dart';
import 'features/customer/cart/rfq_screen.dart';
import 'features/customer/catalog/category_screen.dart';
import 'features/customer/catalog/product_detail_screen.dart';
import 'features/customer/catalog/search_screen.dart';
import 'features/customer/catalog/shop_screen.dart';
import 'features/customer/customer_shell.dart';
import 'features/customer/home/home_screen.dart';
import 'features/customer/orders/my_orders_screen.dart';
import 'features/customer/orders/order_detail_screen.dart';
import 'features/customer/profile/customer_profile_screen.dart';
import 'features/staff/accounts/accounts_routes.dart';
import 'features/staff/coming_soon_screen.dart';
import 'features/staff/crm/crm_core_routes.dart';
import 'features/staff/crm/crm_records_routes.dart';
import 'features/staff/demo_scope.dart';
import 'features/staff/documents/documents_routes.dart';
import 'features/staff/home/staff_home_screen.dart';
import 'features/staff/hr/hr_routes.dart';
import 'features/staff/inventory/inventory_routes.dart';
import 'features/staff/lab/lab_routes.dart';
import 'features/staff/notifications/notifications_screen.dart';
import 'features/staff/orders/orders_routes.dart';
import 'features/staff/planning/planning_routes.dart';
import 'features/staff/profile/staff_profile_screen.dart';
import 'features/staff/reports/reports_routes.dart';
import 'features/staff/settings/settings_routes.dart';
import 'features/staff/users/users_routes.dart';
import 'features/staff/vehicles/vehicles_routes.dart';
import 'features/staff/vendors/vendors_routes.dart';
import 'features/staff/website/website_routes.dart';
import 'state/auth_controller.dart';

/// Routes are split by who signed in:
///  * customers → `/home`, `/shop`, `/cart`, `/orders`, `/account` (website)
///  * staff     → everything under `/staff` (ERP workspace)
GoRouter buildRouter(AuthController auth) {
  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: auth,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      // Signed-out pages: sign in, customer sign-up and the vendor application.
      final isAuthRoute = loc == '/login' || loc == '/register' || loc == '/become-vendor';

      switch (auth.status) {
        case AuthStatus.unknown:
          return loc == '/splash' ? null : '/splash';
        case AuthStatus.unauthenticated:
          return isAuthRoute ? null : '/login';
        case AuthStatus.authenticated:
          final home = auth.isStaff ? '/staff' : '/home';
          if (isAuthRoute || loc == '/splash') return home;
          final inStaff = loc == '/staff' || loc.startsWith('/staff/');
          if (auth.isStaff && !inStaff) return '/staff';
          if (auth.isCustomer && inStaff) return '/home';
          // TEMPORARY demo scope: modules outside the business flow open a
          // "Coming soon" page. See features/staff/demo_scope.dart.
          return DemoScope.redirectFor(loc);
      }
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(
        path: '/register',
        builder: (_, state) => RegisterScreen(prefill: state.extra is String ? state.extra as String : null),
      ),
      GoRoute(path: '/become-vendor', builder: (_, _) => const BecomeVendorScreen()),

      // ── Customer (website) ────────────────────────────────────────────────
      StatefulShellRoute(
        builder: (context, state, shell) => CustomerShell(navigationShell: shell),
        navigatorContainerBuilder: (context, navigationShell, children) => CustomerBranchContainer(
          currentIndex: navigationShell.currentIndex,
          children: children,
        ),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: '/home', builder: (_, _) => const HomeScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/shop',
              builder: (_, _) => const ShopScreen(),
              routes: [
                GoRoute(
                  path: 'search',
                  builder: (_, state) => SearchScreen(
                    initialQuery: state.uri.queryParameters['q'] ?? '',
                    dealsOnly: state.uri.queryParameters['deals'] == 'true',
                  ),
                ),
                GoRoute(
                  path: 'category/:slug',
                  builder: (_, state) => CategoryScreen(
                    slug: state.pathParameters['slug']!,
                    initialSub: state.uri.queryParameters['sub'],
                  ),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/cart',
              builder: (_, _) => const CartScreen(),
              routes: [GoRoute(path: 'checkout', builder: (_, _) => const RfqScreen())],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/orders',
              builder: (_, _) => const MyOrdersScreen(),
              routes: [
                GoRoute(
                  path: ':id',
                  builder: (_, state) => OrderDetailScreen(
                    orderId: state.pathParameters['id']!,
                    initial: state.extra is Order ? state.extra as Order : null,
                  ),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/account', builder: (_, _) => const CustomerProfileScreen()),
          ]),
        ],
      ),
      GoRoute(path: '/product/:id', builder: (_, state) => ProductDetailScreen(productId: state.pathParameters['id']!)),
      GoRoute(path: '/bulk-quote', builder: (_, _) => const BulkQuoteScreen()),
      // The website's material calculator paths, for links that use them
      // (in-app buttons open it through openMaterialCalculator).
      GoRoute(
        path: materialCalculatorRoute,
        builder: (_, _) => const MaterialCalculatorScreen(),
        routes: [
          GoRoute(
            path: 'calc',
            builder: (_, state) => MaterialCalcScreen(
              category: state.uri.queryParameters['category'],
              productId: state.uri.queryParameters['productId'],
            ),
          ),
        ],
      ),

      // ── Staff (ERP workspace) ─────────────────────────────────────────────
      GoRoute(
        path: '/staff',
        builder: (_, _) => const StaffHomeScreen(),
        routes: [
          // Each module owns its routes (see features/staff/<module>/*_routes.dart).
          ...crmCoreRoutes,
          ...crmRecordsRoutes,
          ...ordersRoutes,
          ...vendorsRoutes,
          ...inventoryRoutes,
          ...hrRoutes,
          ...accountsRoutes,
          ...websiteRoutes,
          ...documentsRoutes,
          ...vehiclesRoutes,
          ...planningRoutes,
          ...labRoutes,
          ...reportsRoutes,
          ...usersRoutes,
          ...settingsRoutes,
          GoRoute(path: 'notifications', builder: (_, _) => const NotificationsScreen()),
          GoRoute(path: 'profile', builder: (_, _) => const StaffProfileScreen()),
          GoRoute(
            path: 'coming-soon/:module',
            builder: (_, state) => ComingSoonScreen(moduleKey: state.pathParameters['module']!),
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(),
      body: Center(child: Text('Page not found: ${state.uri.path}')),
    ),
  );
}
