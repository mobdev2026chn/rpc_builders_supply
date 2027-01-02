import 'package:flutter/material.dart';

import 'permissions.dart';
import '../../core/theme/rpc_icons.dart';

/// One sidebar entry — mirrors ERP_NAV_ITEMS in Frontend/src/data/erpModules.js.
class NavNode {
  const NavNode({
    required this.key,
    required this.label,
    required this.icon,
    required this.webPath,
    required this.mobileRoute,
    this.children = const [],
  });

  final String key;
  final String label;
  final IconData icon;
  /// The matching web-panel page, kept as a reference for parity.
  final String webPath;

  /// Native screen route in the app.
  final String mobileRoute;
  final List<NavNode> children;

  bool get hasChildren => children.isNotEmpty;
}

class ModuleKeys {
  ModuleKeys._();
  static const dashboard = 'dashboard';
  static const userRoles = 'user-role-management';
  static const crm = 'crm-sales';
  static const orders = 'order-management';
  static const payments = 'payment-transactions';
  static const hr = 'hr-management';
  static const accounts = 'account-management';
  static const inventory = 'inventory-management';
  static const documents = 'document-management';
  static const website = 'website-management';
  static const vendors = 'vendor-management';
  static const settings = 'Settings';
  static const planning = 'planning-module';
  static const lab = 'lab-module';
  static const vehicles = 'vehicle-management-module-1';
  static const reports = 'reports';
  static const notifications = 'notification-management';
}

const _n = NavNode.new;

final List<NavNode> erpNavItems = [
  _n(key: ModuleKeys.crm, label: 'CRM & Sales', icon: Icons.groups_outlined, webPath: '/admin/erp/crm-sales', mobileRoute: '/staff/crm', children: [
    _n(key: 'crm-dashboard', label: 'Dashboard', icon: Icons.dashboard_outlined, webPath: '/admin/erp/crm-sales', mobileRoute: '/staff/crm'),
    _n(key: 'activities', label: 'Activities', icon: Icons.event_note_outlined, webPath: '/admin/erp/crm-sales/activities', mobileRoute: '/staff/crm/activities'),
    _n(key: 'lead-rules', label: 'Lead Assignment Rules', icon: Icons.account_tree_outlined, webPath: '/admin/erp/crm-sales/lead-rules', mobileRoute: '/staff/crm/lead-rules'),
    _n(key: 'leads', label: 'Lead Management', icon: Icons.person_add_alt_outlined, webPath: '/admin/erp/crm-sales/leads', mobileRoute: '/staff/leads'),
    _n(key: 'customers', label: 'Customer Management', icon: Icons.contacts_outlined, webPath: '/admin/erp/crm-sales/customers', mobileRoute: '/staff/customers'),
    _n(key: 'customer-rfq', label: 'Customer RFQ', icon: Icons.request_quote_outlined, webPath: '/admin/erp/crm-sales/customer-rfq', mobileRoute: '/staff/rfqs'),
    _n(key: 'companies', label: 'Company Management', icon: Icons.account_balance_outlined, webPath: '/admin/erp/crm-sales/companies', mobileRoute: '/staff/companies'),
    _n(key: 'contacts', label: 'Contact Management', icon: RpcIcons.call, webPath: '/admin/erp/crm-sales/contacts', mobileRoute: '/staff/contacts'),
    _n(key: 'agents', label: 'Agent Management', icon: Icons.switch_account_outlined, webPath: '/admin/erp/crm-sales/agents', mobileRoute: '/staff/agents'),
  ]),
  _n(key: ModuleKeys.orders, label: 'Order Management', icon: Icons.checklist_rounded, webPath: '/admin/erp/orders', mobileRoute: '/staff/orders/dashboard', children: [
    _n(key: 'orders-dashboard', label: 'Dashboard', icon: Icons.dashboard_outlined, webPath: '/admin/erp/orders', mobileRoute: '/staff/orders/dashboard'),
    _n(key: 'orders-flow', label: 'Order Flow Architecture', icon: Icons.schema_outlined, webPath: '/admin/erp/orders/flow', mobileRoute: '/staff/orders/flow'),
    _n(key: 'orders-list', label: 'Order Management', icon: Icons.shopping_bag_outlined, webPath: '/admin/erp/orders/list', mobileRoute: '/staff/orders'),
    _n(key: 'orders-dispatch', label: 'Dispatch Manager', icon: Icons.local_shipping_outlined, webPath: '/admin/erp/orders/dispatch', mobileRoute: '/staff/orders/dispatch'),
    _n(key: 'orders-tracking', label: 'Order Tracking', icon: Icons.explore_outlined, webPath: '/admin/erp/orders/tracking', mobileRoute: '/staff/orders/tracking'),
  ]),
  _n(key: ModuleKeys.payments, label: 'Payment Details', icon: Icons.credit_card_outlined, webPath: '/admin/erp/payment-transactions/payments', mobileRoute: '/staff/payments'),
  _n(key: ModuleKeys.vendors, label: 'Vendor Management', icon: Icons.account_balance_outlined, webPath: '/admin/erp/vendor-dashboard', mobileRoute: '/staff/vendors/dashboard', children: [
    _n(key: 'vendor-dashboard', label: 'Dashboard', icon: Icons.dashboard_outlined, webPath: '/admin/erp/vendor-dashboard', mobileRoute: '/staff/vendors/dashboard'),
    _n(key: 'vendors-list', label: 'Vendor Management', icon: Icons.storefront_outlined, webPath: '/admin/erp/vendors', mobileRoute: '/staff/vendors'),
  ]),
  _n(key: ModuleKeys.website, label: 'Website Management', icon: Icons.image_outlined, webPath: '/admin/website-dashboard', mobileRoute: '/staff/website', children: [
    _n(key: 'website-dashboard', label: 'Dashboard', icon: Icons.dashboard_outlined, webPath: '/admin/website-dashboard', mobileRoute: '/staff/website'),
    _n(key: 'website-home', label: 'Home', icon: Icons.home_outlined, webPath: '/admin/home', mobileRoute: '/staff/website/home'),
    _n(key: 'website-about', label: 'About Us', icon: Icons.info_outline, webPath: '/admin/about', mobileRoute: '/staff/website/about'),
    _n(key: 'website-services', label: 'Services', icon: Icons.support_agent_outlined, webPath: '/admin/services', mobileRoute: '/staff/website/services'),
    _n(key: 'website-products', label: 'Products', icon: Icons.shopping_bag_outlined, webPath: '/admin/products', mobileRoute: '/staff/website/products'),
    _n(key: 'website-stages', label: 'Stage Management', icon: Icons.account_tree_outlined, webPath: '/admin/stages', mobileRoute: '/staff/website/stages'),
    _n(key: 'website-deals', label: 'Deals of the Day', icon: Icons.local_fire_department_outlined, webPath: '/admin/deals', mobileRoute: '/staff/website/deals'),
    _n(key: 'website-blogs', label: 'Blogs', icon: Icons.article_outlined, webPath: '/admin/blogs', mobileRoute: '/staff/website/blogs'),
    _n(key: 'website-footer', label: 'Footer Management', icon: Icons.description_outlined, webPath: '/admin/footer', mobileRoute: '/staff/website/footer'),
  ]),
  _n(key: ModuleKeys.inventory, label: 'Inventory Management', icon: Icons.grid_view_outlined, webPath: '/admin/erp/inventory', mobileRoute: '/staff/inventory/dashboard', children: [
    _n(key: 'inventory-dashboard', label: 'Dashboard', icon: Icons.dashboard_outlined, webPath: '/admin/erp/inventory', mobileRoute: '/staff/inventory/dashboard'),
    _n(key: 'inventory-items', label: 'Inventory', icon: Icons.inbox_outlined, webPath: '/admin/erp/inventory/items', mobileRoute: '/staff/inventory'),
  ]),
  _n(key: ModuleKeys.vehicles, label: 'Vehicle Management', icon: Icons.local_shipping_outlined, webPath: '/admin/erp/vehicle-management/dashboard', mobileRoute: '/staff/vehicles/dashboard', children: [
    _n(key: 'vehicle-dashboard', label: 'Dashboard', icon: Icons.dashboard_outlined, webPath: '/admin/erp/vehicle-management/dashboard', mobileRoute: '/staff/vehicles/dashboard'),
    _n(key: 'vehicle-list', label: 'Vehicle', icon: Icons.local_shipping_outlined, webPath: '/admin/erp/vehicle-management/vehicles', mobileRoute: '/staff/vehicles'),
  ]),
  _n(key: ModuleKeys.hr, label: 'HR Management', icon: Icons.emoji_events_outlined, webPath: '/admin/erp/hr', mobileRoute: '/staff/hr', children: [
    _n(key: 'hr-dashboard', label: 'Dashboard', icon: Icons.dashboard_outlined, webPath: '/admin/erp/hr', mobileRoute: '/staff/hr'),
    _n(key: 'hr-staff', label: 'Employees', icon: Icons.badge_outlined, webPath: '/admin/erp/hr/employees', mobileRoute: '/staff/hr/employees'),
    _n(key: 'hr-interviews', label: 'Interviews', icon: Icons.person_add_alt_outlined, webPath: '/admin/erp/hr/interviews', mobileRoute: '/staff/hr/interviews'),
    _n(key: 'hr-attendance', label: 'Attendance', icon: Icons.calendar_month_outlined, webPath: '/admin/erp/hr/attendance', mobileRoute: '/staff/hr/attendance'),
    _n(key: 'hr-request', label: 'Request', icon: Icons.description_outlined, webPath: '/admin/erp/hr/requests', mobileRoute: '/staff/hr/requests'),
    _n(key: 'hr-payroll', label: 'Salary', icon: Icons.payments_outlined, webPath: '/admin/erp/hr/salary', mobileRoute: '/staff/hr/salary'),
    _n(key: 'hr-assets', label: 'Assets', icon: Icons.laptop_outlined, webPath: '/admin/erp/hr/assets', mobileRoute: '/staff/hr/assets'),
    _n(key: 'hr-settings', label: 'HR Settings', icon: Icons.settings_outlined, webPath: '/admin/erp/hr/settings', mobileRoute: '/staff/hr/settings'),
  ]),
  _n(key: ModuleKeys.accounts, label: 'Account Management', icon: Icons.account_balance_wallet_outlined, webPath: '/admin/erp/accounts', mobileRoute: '/staff/accounts', children: [
    _n(key: 'accounts-dashboard', label: 'Dashboard', icon: Icons.dashboard_outlined, webPath: '/admin/erp/accounts', mobileRoute: '/staff/accounts'),
    _n(key: 'accounts-manage', label: 'Accounts', icon: Icons.menu_book_outlined, webPath: '/admin/erp/accounts/manage', mobileRoute: '/staff/accounts/manage'),
    _n(key: 'accounts-company', label: 'Company', icon: Icons.apartment_outlined, webPath: '/admin/erp/accounts/company', mobileRoute: '/staff/accounts/company'),
  ]),
  _n(key: ModuleKeys.documents, label: 'Documents', icon: Icons.folder_open_outlined, webPath: '/admin/erp/document-management', mobileRoute: '/staff/documents'),
  _n(key: ModuleKeys.planning, label: 'Architect & Planning', icon: Icons.architecture_outlined, webPath: '/admin/erp/planning/overview', mobileRoute: '/staff/planning', children: [
    _n(key: 'planning-overview', label: 'Planning Overview', icon: Icons.dashboard_outlined, webPath: '/admin/erp/planning/overview', mobileRoute: '/staff/planning'),
    _n(key: 'planning-leads', label: 'Planning Leads & CRM', icon: Icons.person_add_alt_outlined, webPath: '/admin/erp/planning/leads', mobileRoute: '/staff/planning/leads'),
    _n(key: 'planning-work-orders', label: 'Work Orders & Admin Hub', icon: Icons.task_outlined, webPath: '/admin/erp/planning/work-orders', mobileRoute: '/staff/planning/work-orders'),
    _n(key: 'planning-my-tasks', label: 'Job Worker Portal', icon: Icons.build_outlined, webPath: '/admin/erp/planning/my-tasks', mobileRoute: '/staff/planning/my-tasks'),
  ]),
  _n(key: ModuleKeys.lab, label: 'Lab Management', icon: Icons.science_outlined, webPath: '/admin/erp/lab', mobileRoute: '/staff/lab', children: [
    _n(key: 'lab-overview', label: 'Lab Overview', icon: Icons.science_outlined, webPath: '/admin/erp/lab', mobileRoute: '/staff/lab'),
  ]),
  _n(key: ModuleKeys.reports, label: 'OverAll Reports', icon: Icons.bar_chart_rounded, webPath: '/admin/erp/reports', mobileRoute: '/staff/reports'),
  _n(key: ModuleKeys.userRoles, label: 'User Management', icon: Icons.person_outline_rounded, webPath: '/admin/erp/user-roles/dashboard', mobileRoute: '/staff/users/dashboard', children: [
    _n(key: 'user-roles-dashboard', label: 'Dashboard', icon: Icons.dashboard_outlined, webPath: '/admin/erp/user-roles/dashboard', mobileRoute: '/staff/users/dashboard'),
    _n(key: 'user-roles-manage', label: 'Manage Roles & Users', icon: Icons.verified_user_outlined, webPath: '/admin/erp/user-roles', mobileRoute: '/staff/users'),
  ]),
  _n(key: ModuleKeys.notifications, label: 'Notifications', icon: Icons.notifications_none_rounded, webPath: '/admin/erp/notifications', mobileRoute: '/staff/notifications'),
  _n(key: ModuleKeys.settings, label: 'System Settings', icon: Icons.settings_outlined, webPath: '/admin/erp/settings', mobileRoute: '/staff/settings'),
];

/// Modules hidden for now, at the user's request: they are left out of the
/// side menu, the home dashboard's module picker and its Overview module
/// cards. Their screens and routes are kept. Empty this set to bring them
/// all back.
const Set<String> hiddenMenuModules = {
  ModuleKeys.documents,
  ModuleKeys.planning,
  ModuleKeys.lab,
  ModuleKeys.payments,
};

NavNode? findNavModule(String key) {
  for (final m in erpNavItems) {
    if (m.key == key) return m;
  }
  return null;
}

/// A titled group of sidebar entries.
class NavGroup {
  NavGroup(this.title, this.modules);
  final String title;
  final List<NavNode> modules;
}

/// A module with only the children the user may open.
NavNode _visible(NavNode m, Permissions p) {
  if (!m.hasChildren) return m;
  final kids = m.children
      // SuperAdmin manages requests inside Attendance (AdminLayout.jsx).
      .where((c) => !(p.isSuperAdmin && m.key == ModuleKeys.hr && c.key == 'hr-request'))
      .where((c) => p.isSuperAdmin || p.hasAccess(m.key, c.key))
      .toList();
  return NavNode(key: m.key, label: m.label, icon: m.icon, webPath: m.webPath, mobileRoute: m.mobileRoute, children: kids);
}

/// Grouped, permission-filtered menu — same grouping as AdminLayout.jsx.
List<NavGroup> buildNavGroups(Permissions p) {
  final visible = erpNavItems
      .where((m) => !hiddenMenuModules.contains(m.key))
      .where((m) => p.isSuperAdmin || p.hasAccess(m.key))
      .map((m) => _visible(m, p))
      // A module whose children are all hidden is hidden too.
      .where((m) => m.children.isNotEmpty || findNavModule(m.key)!.children.isEmpty)
      .toList();

  NavNode? get(String key) {
    for (final m in visible) {
      if (m.key == key) return m;
    }
    return null;
  }

  if (p.isSuperAdmin) {
    List<NavNode> pick(List<String> keys) => keys.map(get).whereType<NavNode>().toList();
    return [
      NavGroup('BUSINESS FLOW', pick([ModuleKeys.crm, ModuleKeys.orders, ModuleKeys.vendors, ModuleKeys.website])),
      NavGroup('BUSINESS CONTROL', pick([ModuleKeys.inventory, ModuleKeys.vehicles, ModuleKeys.documents, ModuleKeys.lab])),
      NavGroup('BUSINESS MONITORING', pick([ModuleKeys.hr, ModuleKeys.accounts, ModuleKeys.reports, ModuleKeys.planning])),
      NavGroup('BUSINESS ADMINISTRATION', pick([ModuleKeys.userRoles, ModuleKeys.notifications, ModuleKeys.settings])),
      NavGroup('ADDITIONAL MODULES', pick([ModuleKeys.payments])),
    ].where((g) => g.modules.isNotEmpty).toList();
  }

  // Single-page modules follow the module groups, bucketed; the buckets come in
  // the order their first module appears in the menu (the web fills a plain
  // object and lists its entries in insertion order).
  final groups = <NavGroup>[];
  final buckets = <String, List<NavNode>>{};
  for (final m in visible) {
    if (m.hasChildren) {
      groups.add(NavGroup(m.label.toUpperCase(), [m]));
      continue;
    }
    final bucket = switch (m.key) {
      ModuleKeys.reports => 'BUSINESS MONITORING',
      ModuleKeys.settings || ModuleKeys.notifications => 'BUSINESS ADMINISTRATION',
      ModuleKeys.payments => 'BUSINESS FLOW',
      _ => 'ADDITIONAL MODULES',
    };
    buckets.putIfAbsent(bucket, () => []).add(m);
  }
  for (final e in buckets.entries) {
    groups.add(NavGroup(e.key, e.value));
  }
  return groups;
}

/// Native route to open for a menu entry.
String routeFor(NavNode module, [NavNode? child]) => (child ?? module).mobileRoute;
