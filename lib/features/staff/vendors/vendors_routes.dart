import 'package:go_router/go_router.dart';

import 'vendor_dashboard_screen.dart';
import 'vendor_detail_screen.dart';
import 'vendor_form_screen.dart';
import 'vendors_screens.dart';

/// Routes under /staff owned by this module. Static segments come before `:id`.
/// Like the web, /vendors/assignments and /vendors/applications open those
/// tabs of Vendor Management, and the old ratings / categories / types pages
/// redirect to it.
final List<RouteBase> vendorsRoutes = [
  GoRoute(
    path: 'vendors',
    builder: (_, state) => VendorsScreen(initialTab: state.uri.queryParameters['tab'] ?? 'vendors'),
    routes: [
      GoRoute(path: 'dashboard', builder: (_, _) => const VendorDashboardScreen()),
      GoRoute(
        path: 'new',
        builder: (_, state) => VendorFormScreen(district: state.uri.queryParameters['district']),
      ),
      GoRoute(path: 'assignments', builder: (_, _) => const VendorsScreen(initialTab: 'assignments')),
      GoRoute(path: 'applications', builder: (_, _) => const VendorsScreen(initialTab: 'applications')),
      for (final old in const ['ratings', 'category', 'type', 'masters'])
        GoRoute(path: old, redirect: (_, _) => '/staff/vendors'),
      GoRoute(
        path: ':id',
        builder: (_, state) => VendorDetailScreen(
          vendorId: state.pathParameters['id']!,
          initialTab: state.uri.queryParameters['tab'],
        ),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, state) => VendorFormScreen(vendorId: state.pathParameters['id']),
          ),
        ],
      ),
    ],
  ),
];
