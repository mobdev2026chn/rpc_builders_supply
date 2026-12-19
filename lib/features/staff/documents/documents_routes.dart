import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import 'document_form_screen.dart';
import 'documents_models.dart';
import 'documents_screen.dart';
import 'staff_reports_tab.dart';

/// Routes under /staff owned by this module.
final List<RouteBase> documentsRoutes = [
  GoRoute(
    path: 'documents',
    builder: (_, state) => DocumentManagementScreen(initialTab: state.uri.queryParameters['tab']),
    routes: [
      GoRoute(
        // ?category=X locks the category (category tabs); ?defaultCategory=X
        // only pre-selects it (the hub's "Upload Documents").
        path: 'upload',
        builder: (_, state) => DocumentFormScreen(
          category: state.uri.queryParameters['category'],
          defaultCategory: state.uri.queryParameters['defaultCategory'],
        ),
      ),
      GoRoute(path: 'reports/new', builder: (_, _) => const StaffReportFormScreen()),
      GoRoute(
        path: 'reports/:id/edit',
        builder: (_, state) => state.extra is StaffReport
            ? StaffReportFormScreen(existing: state.extra as StaffReport)
            : const _MissingReport(),
      ),
      GoRoute(
        path: 'reports/:id/review',
        builder: (_, state) => state.extra is StaffReport
            ? StaffReportFormScreen(existing: state.extra as StaffReport, review: true)
            : const _MissingReport(),
      ),
      GoRoute(
        path: ':id/edit',
        builder: (_, state) => DocumentEditLoader(
          id: state.pathParameters['id']!,
          initial: state.extra is DocItem ? state.extra as DocItem : null,
        ),
      ),
    ],
  ),
];

class _MissingReport extends StatelessWidget {
  const _MissingReport();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const LiveTitle(Text('Edit Staff Report')), flexibleSpace: const AppBarSkyline()),
    body: const MessageView(
      icon: Icons.assignment_late_outlined,
      title: 'Open the report from the list',
      message: 'Staff reports are edited from Documents → Staff Reports.',
    ),
  );
}
