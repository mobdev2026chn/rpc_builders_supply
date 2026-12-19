import 'package:go_router/go_router.dart';

import 'integration_screen.dart';
import 'settings_screen.dart';

/// Routes under /staff owned by this module.
///
/// `/staff/settings?tab=integrations|configurations|invoice` opens a tab (the
/// CRM lead-rules page links to `?tab=integrations`); the web's path-style
/// tabs (`settings/integrations`, `settings/configurations`, `settings/invoice`)
/// work too, and `settings/integrations/:platform` opens IndiaMART / WhatsApp.
final List<RouteBase> settingsRoutes = [
  GoRoute(
    path: 'settings',
    builder: (_, state) => SettingsScreen(initialTab: state.uri.queryParameters['tab']),
    routes: [
      GoRoute(
        path: 'integrations',
        builder: (_, _) => const SettingsScreen(initialTab: 'integrations'),
        routes: [
          GoRoute(
            path: ':platform',
            builder: (_, state) =>
                IntegrationScreen(platform: state.pathParameters['platform']!.toLowerCase()),
          ),
        ],
      ),
      GoRoute(
        path: 'configurations',
        builder: (_, _) => const SettingsScreen(initialTab: 'configurations'),
      ),
      GoRoute(
        path: 'invoice',
        builder: (_, _) => const SettingsScreen(initialTab: 'invoice'),
      ),
    ],
  ),
];
