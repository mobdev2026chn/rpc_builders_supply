import 'package:go_router/go_router.dart';

import 'agents_screens.dart';
import 'companies_screens.dart';
import 'company_detail_screen.dart';
import 'company_form_screen.dart';
import 'contacts_screens.dart';
import 'crm_records_models.dart';
import 'customer_detail_screen.dart';
import 'customers_screens.dart';
import 'rfq_detail_screen.dart';
import 'rfq_form_screen.dart';
import 'rfq_list_screen.dart';

T? _extra<T>(GoRouterState state) => state.extra is T ? state.extra as T : null;

/// Routes under /staff owned by the CRM records module.
final List<RouteBase> crmRecordsRoutes = [
  GoRoute(
    path: 'customers',
    builder: (_, _) => const CustomersListScreen(),
    routes: [
      GoRoute(path: 'new', builder: (_, _) => const CustomerFormScreen()),
      GoRoute(
        path: ':id',
        builder: (_, state) => CustomerDetailScreen(
          customerId: state.pathParameters['id']!,
          initialTab: state.uri.queryParameters['tab'],
          openPayment: state.uri.queryParameters['pay'] == '1',
        ),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, state) => CustomerFormScreen(
              customerId: state.pathParameters['id']!,
              initial: _extra<CustomerRecord>(state),
            ),
          ),
        ],
      ),
    ],
  ),
  GoRoute(
    path: 'rfqs',
    builder: (_, _) => const RfqListScreen(),
    routes: [
      GoRoute(
        path: 'new',
        builder: (_, state) => RfqFormScreen(
          customerId: state.uri.queryParameters['customer'],
          companyId: state.uri.queryParameters['company'],
          leadId: state.uri.queryParameters['lead'],
        ),
      ),
      GoRoute(path: 'credit-requests', builder: (_, _) => const RfqCreditRequestsScreen()),
      GoRoute(
        path: ':id',
        builder: (_, state) =>
            RfqDetailScreen(rfqId: state.pathParameters['id']!, initial: _extra<RfqRecord>(state)),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, state) => RfqFormScreen(
              rfqId: state.pathParameters['id']!,
              initialRfq: _extra<RfqRecord>(state),
            ),
          ),
          GoRoute(
            path: 'move-to-order',
            builder: (_, state) => RfqMoveToOrderScreen(
              rfqId: state.pathParameters['id']!,
              initial: _extra<RfqRecord>(state),
              initialTab: state.uri.queryParameters['tab'],
            ),
          ),
        ],
      ),
    ],
  ),
  GoRoute(
    path: 'companies',
    builder: (_, _) => const CompaniesListScreen(),
    routes: [
      GoRoute(path: 'new', builder: (_, _) => const CompanyFormScreen()),
      GoRoute(
        path: ':id',
        builder: (_, state) => CompanyDetailScreen(
          companyId: state.pathParameters['id']!,
          initial: _extra<CompanyRecord>(state),
          initialTab: state.uri.queryParameters['tab'],
        ),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, state) => CompanyFormScreen(
              companyId: state.pathParameters['id']!,
              initial: _extra<CompanyRecord>(state),
            ),
          ),
        ],
      ),
    ],
  ),
  GoRoute(path: 'contacts', builder: (_, _) => const ContactsScreen()),
  GoRoute(
    path: 'agents',
    builder: (_, _) => const AgentsListScreen(),
    routes: [
      GoRoute(path: 'new', builder: (_, _) => const AgentFormScreen()),
      GoRoute(
        path: ':id',
        builder: (_, state) =>
            AgentDetailScreen(agentId: state.pathParameters['id']!, initial: _extra<AgentRecord>(state)),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, state) =>
                AgentFormScreen(agentId: state.pathParameters['id']!, initial: _extra<AgentRecord>(state)),
          ),
        ],
      ),
    ],
  ),
];
