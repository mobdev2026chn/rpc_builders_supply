import 'package:go_router/go_router.dart';

import 'reports_screen.dart';

/// Routes under /staff owned by this module.
final List<RouteBase> reportsRoutes = [GoRoute(path: 'reports', builder: (_, _) => const ReportsScreen())];
