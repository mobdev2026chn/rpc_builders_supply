import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'role_form_screen.dart';
import 'user_detail_screen.dart';
import 'user_form_screen.dart';
import 'user_management_screen.dart';
import 'users_dashboard_screen.dart';
import 'users_models.dart';
import 'users_widgets.dart';

/// Create / edit pages check the action permission like the web's
/// ModuleProtectedRoute `action=` guard.
class _ActionGuard extends StatelessWidget {
  const _ActionGuard({required this.allowed, required this.title, required this.child});

  final bool Function(UserRolePerms p) allowed;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (allowed(UserRolePerms.of(context))) return child;
    return ActionDenied(title: title, message: 'Your role does not allow this action.');
  }
}

/// Routes under /staff owned by this module.
final List<RouteBase> usersRoutes = [
  GoRoute(
    path: 'users',
    builder: (_, state) => UserManagementScreen(initialTab: state.uri.queryParameters['tab']),
    routes: [
      GoRoute(path: 'dashboard', builder: (_, _) => const UsersDashboardScreen()),
      GoRoute(
        path: 'new',
        builder: (_, state) => _ActionGuard(
          allowed: (p) => p.userCreate,
          title: 'Add User',
          child: UserFormScreen(initialDesignation: state.uri.queryParameters['designation']),
        ),
      ),
      GoRoute(
        path: 'hierarchy',
        builder: (_, _) => const UserManagementScreen(initialTab: 'hierarchy'),
      ),
      GoRoute(
        path: 'activity',
        builder: (_, _) => const UserManagementScreen(initialTab: 'activity'),
      ),
      GoRoute(
        path: 'roles',
        builder: (_, _) => const UserManagementScreen(initialTab: 'roles'),
        routes: [
          GoRoute(
            path: 'new',
            builder: (_, state) => _ActionGuard(
              allowed: (p) => p.roleCreate,
              title: 'Create Role',
              child: RoleFormScreen(initialDesignation: state.uri.queryParameters['designation']),
            ),
          ),
          // Opens read-only without update permission (View Permissions).
          GoRoute(
            path: ':id/edit',
            builder: (_, state) => _ActionGuard(
              allowed: (p) => p.roleView || p.roleUpdate,
              title: 'Role Permissions',
              child: RoleFormScreen(roleId: state.pathParameters['id']),
            ),
          ),
        ],
      ),
      // The web has no user detail page: a user opens their activity log.
      GoRoute(
        path: ':id',
        builder: (_, state) => UserActivityScreen(
          userId: state.pathParameters['id']!,
          user: state.extra is StaffUser ? state.extra as StaffUser : null,
        ),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, state) => _ActionGuard(
              allowed: (p) => p.userUpdate,
              title: 'Edit User',
              child: UserFormScreen(userId: state.pathParameters['id']),
            ),
          ),
          GoRoute(
            path: 'activity',
            builder: (_, state) => UserActivityScreen(
              userId: state.pathParameters['id']!,
              user: state.extra is StaffUser ? state.extra as StaffUser : null,
            ),
          ),
          GoRoute(
            path: 'other-access',
            builder: (_, state) => OtherAccessScreen(userId: state.pathParameters['id']!),
          ),
        ],
      ),
    ],
  ),
];
