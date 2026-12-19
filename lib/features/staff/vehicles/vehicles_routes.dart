import 'package:go_router/go_router.dart';

import 'expense_form_screen.dart';
import 'vehicle_dashboard_screen.dart';
import 'vehicle_detail_screen.dart';
import 'vehicle_form_screen.dart';
import 'vehicle_models.dart';
import 'vehicles_screen.dart';

/// Routes under /staff owned by this module.
final List<RouteBase> vehiclesRoutes = [
  GoRoute(
    path: 'vehicles',
    builder: (_, state) => VehiclesScreen(initialTab: state.uri.queryParameters['tab']),
    routes: [
      GoRoute(path: 'dashboard', builder: (_, _) => const VehicleDashboardScreen()),
      GoRoute(path: 'new', builder: (_, _) => const VehicleFormScreen()),
      GoRoute(
        path: 'expenses/new',
        builder: (_, state) => ExpenseFormScreen(
          vehicleId: state.uri.queryParameters['vehicleId'],
          expenseType: state.uri.queryParameters['type'],
        ),
      ),
      GoRoute(
        path: 'expenses/:id/edit',
        builder: (_, state) => ExpenseEditLoader(
          id: state.pathParameters['id']!,
          initial: state.extra is VehicleExpense ? state.extra as VehicleExpense : null,
        ),
      ),
      GoRoute(
        path: ':id',
        builder: (_, state) => VehicleDetailScreen(vehicleId: state.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, state) => VehicleEditLoader(
              id: state.pathParameters['id']!,
              initial: state.extra is Vehicle ? state.extra as Vehicle : null,
            ),
          ),
        ],
      ),
    ],
  ),
];
