import 'package:go_router/go_router.dart';

import 'lab_overview_screen.dart';

/// Routes under /staff owned by this module.
final List<RouteBase> labRoutes = [GoRoute(path: 'lab', builder: (_, _) => const LabOverviewScreen())];
