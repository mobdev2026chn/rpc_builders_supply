import 'package:go_router/go_router.dart';

import 'activities_screens.dart';
import 'crm_core_models.dart';
import 'crm_dashboard_screen.dart';
import 'lead_detail_screen.dart';
import 'lead_form_screen.dart';
import 'lead_rules_screens.dart';
import 'leads_history_screens.dart';
import 'leads_import_screen.dart';
import 'leads_screens.dart';

/// CRM core: dashboard, activities, lead assignment rules and leads.
final List<RouteBase> crmCoreRoutes = [
  GoRoute(
    path: 'crm',
    builder: (_, _) => const CrmDashboardScreen(),
    routes: [
      GoRoute(
        path: 'activities',
        builder: (_, state) => ActivitiesScreen(scope: state.uri.queryParameters['scope']),
      ),
      GoRoute(
        path: 'lead-rules',
        builder: (_, state) => LeadRulesScreen(
          // Web O3: only /user-lead-allocation opens the allocation tab; the
          // assignment-rules, indiamart and whatsapp paths all show the rules.
          initialTab: state.uri.queryParameters['tab'] == 'user-lead-allocation' ? 1 : 0,
        ),
      ),
    ],
  ),
  GoRoute(
    path: 'leads',
    builder: (_, state) => LeadsListScreen(initialQuery: state.uri.queryParameters),
    routes: [
      GoRoute(path: 'new', builder: (_, _) => const LeadFormScreen()),
      GoRoute(path: 'import', builder: (_, _) => const LeadsImportScreen()),
      GoRoute(
        path: 'history',
        builder: (_, state) => LeadsHistoryScreen(initialTab: state.uri.queryParameters['tab']),
      ),
      GoRoute(path: 'performance', builder: (_, _) => const SalesPerformanceScreen()),
      GoRoute(
        path: 'converted/:customerId',
        builder: (_, state) => ConvertedLeadScreen(customerId: state.pathParameters['customerId']!),
      ),
      GoRoute(
        path: ':id',
        builder: (_, state) => LeadDetailScreen(
          leadId: state.pathParameters['id']!,
          initial: state.extra is CrmLead ? state.extra as CrmLead : null,
          initialTab: state.uri.queryParameters['tab'],
        ),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, state) => LeadFormScreen(
              leadId: state.pathParameters['id']!,
              initial: state.extra is CrmLead ? state.extra as CrmLead : null,
            ),
          ),
        ],
      ),
    ],
  ),
];
