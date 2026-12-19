import 'package:go_router/go_router.dart';

import 'my_tasks_screen.dart';
import 'planning_leads_screens.dart';
import 'planning_models.dart';
import 'planning_overview_screen.dart';
import 'work_orders_screens.dart';

PlanningLead? _lead(GoRouterState state) => state.extra is PlanningLead ? state.extra as PlanningLead : null;

/// Routes under /staff owned by this module.
final List<RouteBase> planningRoutes = [
  GoRoute(
    path: 'planning',
    builder: (_, _) => const PlanningOverviewScreen(),
    routes: [
      GoRoute(
        path: 'leads',
        builder: (_, _) => const PlanningLeadsScreen(),
        routes: [
          GoRoute(path: 'new', builder: (_, _) => const PlanningLeadFormScreen()),
          // The web has no lead page; a lead link opens its edit modal.
          GoRoute(
            path: ':id',
            builder: (_, state) => PlanningLeadEditLoader(id: state.pathParameters['id']!, initial: _lead(state)),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (_, state) => PlanningLeadEditLoader(id: state.pathParameters['id']!, initial: _lead(state)),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: 'work-orders',
        builder: (_, _) => const WorkOrdersScreen(),
        routes: [
          GoRoute(path: 'new', builder: (_, state) => WorkOrderFormScreen(fromLead: _lead(state))),
          GoRoute(
            path: ':id',
            builder: (_, state) => WorkOrderDetailScreen(id: state.pathParameters['id']!),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (_, state) => WorkOrderEditLoader(
                  id: state.pathParameters['id']!,
                  initial: state.extra is WorkOrder ? state.extra as WorkOrder : null,
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: 'my-tasks',
        builder: (_, _) => const MyTasksScreen(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, state) => WorkOrderDetailScreen(id: state.pathParameters['id']!, isAdmin: false),
          ),
        ],
      ),
    ],
  ),
];
