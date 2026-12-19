import 'package:go_router/go_router.dart';

import 'attendance_screen.dart';
import 'hr_dashboard_screen.dart';
import 'hr_models.dart';
import 'incentives_screens.dart';
import 'payroll_screens.dart';
import 'staff_screens.dart';

T? _extra<T>(GoRouterState state) => state.extra is T ? state.extra as T : null;

/// Routes under /staff owned by the HR Management module.
/// Static segments (`new`, `claims`, `rules`) come before `:id`.
final List<RouteBase> hrRoutes = [
  GoRoute(
    path: 'hr',
    builder: (_, _) => const HrDashboardScreen(),
    routes: [
      GoRoute(
        path: 'staff',
        builder: (_, _) => const StaffListScreen(),
        routes: [
          GoRoute(path: 'new', builder: (_, _) => const StaffFormScreen()),
          GoRoute(
            path: ':id/edit',
            builder: (_, state) =>
                StaffFormScreen(employeeId: state.pathParameters['id'], initial: _extra<Employee>(state)),
          ),
        ],
      ),
      GoRoute(
        path: 'attendance',
        builder: (_, _) => const AttendanceScreen(),
        routes: [
          GoRoute(
            path: 'new',
            builder: (_, state) => AttendanceFormScreen(date: state.uri.queryParameters['date']),
          ),
          GoRoute(
            path: ':id/edit',
            builder: (_, state) {
              final entry = _extra<AttendanceEntry>(state);
              return AttendanceFormScreen(initial: entry, missingRecord: entry == null);
            },
          ),
        ],
      ),
      GoRoute(
        path: 'payroll',
        builder: (_, _) => const PayrollScreen(),
        routes: [
          GoRoute(
            path: 'new',
            builder: (_, state) => PayrollFormScreen(month: state.uri.queryParameters['month']),
          ),
          GoRoute(
            path: ':id/edit',
            builder: (_, state) {
              final entry = _extra<PayrollEntry>(state);
              return PayrollFormScreen(initial: entry, missingRecord: entry == null);
            },
          ),
        ],
      ),
      GoRoute(
        path: 'incentives',
        builder: (_, state) => IncentivesScreen(initialTab: state.uri.queryParameters['tab']),
        routes: [
          GoRoute(
            path: 'claims/new',
            builder: (_, state) => IncentiveClaimFormScreen(month: state.uri.queryParameters['month']),
          ),
          GoRoute(
            path: 'claims/:id/edit',
            builder: (_, state) {
              final claim = _extra<IncentiveClaim>(state);
              return IncentiveClaimFormScreen(initial: claim, missingRecord: claim == null);
            },
          ),
          GoRoute(path: 'rules/new', builder: (_, _) => const IncentiveRuleFormScreen()),
          GoRoute(
            path: 'rules/:id/edit',
            builder: (_, state) {
              final rule = _extra<IncentiveRule>(state);
              return IncentiveRuleFormScreen(initial: rule, missingRecord: rule == null);
            },
          ),
        ],
      ),
    ],
  ),
];
