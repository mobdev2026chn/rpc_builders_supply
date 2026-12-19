import 'staff_nav.dart';

/// Client demo scope — currently OFF: every module opens its own screens.
///
/// When on, only the business-flow modules are open in the staff app and every
/// other module opens a "Coming soon" page instead of its screens (nothing is
/// deleted either way).
///
/// To turn the "Coming soon" scope back on, do either of these:
///  * set [enabled] to `true` below, or
///  * build with `--dart-define=DEMO_SCOPE=true` (no code change needed).
class DemoScope {
  DemoScope._();

  /// Off by default; `--dart-define=DEMO_SCOPE=true` turns it on.
  static const bool enabled = bool.fromEnvironment('DEMO_SCOPE');

  /// Modules that stay fully usable: the business flow — lead → RFQ → order →
  /// payment → dispatch / tracking, with vendors and the website catalogue —
  /// plus notifications, whose entries open those same records.
  static const Set<String> liveModules = {
    ModuleKeys.crm,
    ModuleKeys.orders,
    ModuleKeys.payments,
    ModuleKeys.vendors,
    ModuleKeys.website,
    ModuleKeys.notifications,
  };

  static bool isLive(String moduleKey) => !enabled || liveModules.contains(moduleKey);

  static const String comingSoonPath = '/staff/coming-soon';

  static String comingSoonRoute(String moduleKey) => '$comingSoonPath/${Uri.encodeComponent(moduleKey)}';

  /// First path segment under /staff → the module that owns it
  /// (see the `*_routes.dart` file of each module under features/staff).
  static const Map<String, String> _segmentModule = {
    'users': ModuleKeys.userRoles,
    'crm': ModuleKeys.crm,
    'leads': ModuleKeys.crm,
    'customers': ModuleKeys.crm,
    'rfqs': ModuleKeys.crm,
    'companies': ModuleKeys.crm,
    'contacts': ModuleKeys.crm,
    'agents': ModuleKeys.crm,
    'orders': ModuleKeys.orders,
    'payments': ModuleKeys.payments,
    'vendors': ModuleKeys.vendors,
    'website': ModuleKeys.website,
    'hr': ModuleKeys.hr,
    'accounts': ModuleKeys.accounts,
    'inventory': ModuleKeys.inventory,
    'documents': ModuleKeys.documents,
    'planning': ModuleKeys.planning,
    'lab': ModuleKeys.lab,
    'vehicles': ModuleKeys.vehicles,
    'reports': ModuleKeys.reports,
    'notifications': ModuleKeys.notifications,
    'settings': ModuleKeys.settings,
  };

  /// The "Coming soon" route to show in place of [location], or null when
  /// [location] may open as it is. Used by the router's redirect, so every way
  /// into a closed module (menu, dashboard card, in-screen link) is covered.
  static String? redirectFor(String location) {
    if (!enabled) return null;
    final segments = Uri.parse(location).pathSegments;
    if (segments.length < 2 || segments.first != 'staff') return null;
    final module = _segmentModule[segments[1]];
    if (module == null || isLive(module)) return null;
    return comingSoonRoute(module);
  }

  /// The module a "Coming soon" route is for, or null for any other route.
  static String? moduleOfComingSoon(String route) {
    final segments = Uri.parse(route).pathSegments;
    if (segments.length == 3 && segments[0] == 'staff' && segments[1] == 'coming-soon') return segments[2];
    return null;
  }
}
