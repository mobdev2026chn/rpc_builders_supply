import 'package:go_router/go_router.dart';

import 'inventory_dashboard_screen.dart';
import 'inventory_form_screen.dart';
import 'inventory_item_screen.dart';
import 'inventory_screens.dart';
import 'movement_form_screen.dart';

/// Routes under /staff owned by this module. Static segments come before `:id`.
final List<RouteBase> inventoryRoutes = [
  GoRoute(
    path: 'inventory',
    builder: (_, state) => InventoryScreen(initialTab: state.uri.queryParameters['tab'] == 'stocks' ? 1 : 0),
    routes: [
      GoRoute(path: 'dashboard', builder: (_, _) => const InventoryDashboardScreen()),
      GoRoute(path: 'new', builder: (_, _) => const InventoryFormScreen()),
      GoRoute(
        path: 'movements',
        builder: (_, _) => const InventoryScreen(initialTab: 1),
        routes: [
          GoRoute(
            path: 'new',
            builder: (_, state) => MovementFormScreen(
              itemId: state.uri.queryParameters['item'],
              type: state.uri.queryParameters['type'],
            ),
          ),
        ],
      ),
      GoRoute(
        path: ':id',
        builder: (_, state) => InventoryItemScreen(itemId: state.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, state) => InventoryFormScreen(itemId: state.pathParameters['id']),
          ),
        ],
      ),
    ],
  ),
];
