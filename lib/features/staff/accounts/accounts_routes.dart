import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'account_companies_screen.dart';
import 'accounts_dashboard_screen.dart';
import 'accounts_manage_screen.dart';

/// Routes under /staff owned by the Account Management module.
/// `/staff/accounts/manage?tab=purchase|sales|expense|payments|approvals`,
/// `/staff/accounts/company`.
final List<RouteBase> accountsRoutes = [
  GoRoute(
    path: 'accounts',
    builder: (_, _) => const AccountsDashboardScreen(),
    routes: [
      GoRoute(
        path: 'manage',
        // Keyed by tab so a push with a different `?tab=` opens on that tab.
        builder: (_, state) {
          final tab = state.uri.queryParameters['tab'];
          return AccountsManageScreen(key: ValueKey('accounts-manage-$tab'), initialTab: tab);
        },
      ),
      GoRoute(path: 'company', builder: (_, _) => const AccountCompaniesScreen()),
    ],
  ),
];
