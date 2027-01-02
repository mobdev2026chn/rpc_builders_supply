import '../../core/utils/json.dart';
import '../../data/models/app_user.dart';

/// Faithful port of the panel's permission model:
///  * Frontend/src/utils/permissionUtils.js   (alias tables + checkPermissionExact)
///  * Frontend/src/data/designationAccess.js  (designation → module scope)
///  * Frontend/src/hooks/useAdminAuth.js      (isSuperAdmin + hasPermission)
///
/// Rules (same as the web):
///  1. Super admin bypasses every check.
///  2. Dashboard overview is viewable by every panel user.
///  3. The designation decides the maximum modules / submodules.
///  4. Role permissions decide the exact actions; VIEW never implies
///     create / update / delete.
class Permissions {
  Permissions._(this._permissions, this.designation, this.isSuperAdmin, this.isActive);

  factory Permissions.of(AppUser user) {
    final raw = user.raw;
    final role = raw['role'];
    final roleJson = role is Map ? asJson(role) : const <String, dynamic>{};

    final designation = str(raw, const ['designation']).isNotEmpty
        ? str(raw, const ['designation'])
        : str(roleJson, const ['designation']);
    final normDesignation = normalizeDesignation(designation);

    var roleName = str(roleJson, const ['name']);
    if (roleName.isEmpty) roleName = str(raw, const ['roleName']);
    if (roleName.isEmpty && role is String && !RegExp(r'^[0-9a-fA-F]{24}$').hasMatch(role)) roleName = role;
    final clean = roleName.toLowerCase().trim().replaceAll(RegExp(r'[\s_-]+'), '');

    final isSuperAdmin = normDesignation == superAdminDesignation ||
        clean == 'superadmin' ||
        clean == 'superadministrator' ||
        clean.contains('superadmin') ||
        user.email.toLowerCase().trim() == 'superadmin@rpcbuilders.com';

    // role.permissions wins over user.permissions (useAdminAuth.js).
    final rolePerms = roleJson['permissions'];
    final userPerms = raw['permissions'];
    final List<dynamic> perms = rolePerms is List && rolePerms.isNotEmpty
        ? rolePerms
        : userPerms is List
            ? userPerms
            : const [];

    final isActive = raw['isActive'] != false && (roleJson['isActive'] != false || isSuperAdmin);
    return Permissions._(perms, designation, isSuperAdmin, isActive);
  }

  final List<dynamic> _permissions;
  final String designation;
  final bool isSuperAdmin;
  final bool isActive;

  String get normalizedDesignation => normalizeDesignation(designation);

  /// `hasAccess(module)` / `hasAccess(module, submodule[, page])` → view.
  bool hasAccess(String module, [String? submodule, String? page]) =>
      hasPermission(module, submodule: submodule, page: page, action: 'view');

  bool canCreate(String module, [String? submodule, String? page]) =>
      hasPermission(module, submodule: submodule, page: page, action: 'create');

  bool canUpdate(String module, [String? submodule, String? page]) =>
      hasPermission(module, submodule: submodule, page: page, action: 'update');

  bool canDelete(String module, [String? submodule, String? page]) =>
      hasPermission(module, submodule: submodule, page: page, action: 'delete');

  bool hasPermission(String module, {String? submodule, String? page, String action = 'view'}) {
    if (isSuperAdmin) return true;
    if (!isActive || module.isEmpty) return false;
    final act = normalizeAction(action);

    final normMod = module.toLowerCase().trim();
    if (normMod == 'dashboard' || normMod == 'overview') return act == 'view';

    // HR Attendance self-service is open to every panel designation
    // (useAdminAuth.js): the HR module itself (view) and hr-attendance
    // (view / create — punch in / out, own requests).
    final normSub = (submodule ?? '').toLowerCase().trim();
    if (normMod == 'hr-management' &&
        ((normSub.isEmpty && act == 'view') || (normSub == 'hr-attendance' && (act == 'view' || act == 'create')))) {
      return true;
    }

    if (designation.isNotEmpty) {
      if (!isModuleAllowedForDesignation(designation, module)) return false;
      if (submodule != null && !isSubmoduleAllowedForDesignation(designation, module, submodule)) {
        return false;
      }
    }
    return _checkExact(module, submodule, page, act);
  }

  bool _checkExact(String moduleKey, String? submoduleKey, String? pageKey, String action) {
    if (_permissions.isEmpty) return false;

    final modPerm = _permissions.cast<dynamic>().firstWhere(
          (p) => p != null && (p is String ? moduleMatches(p, moduleKey) : p is Map && moduleMatches('${p['module'] ?? ''}', moduleKey)),
          orElse: () => null,
        );

    if (modPerm == null) {
      // Legacy: notifications used to live under Settings → settings-notifications.
      if (moduleMatches(moduleKey, 'notification-management')) {
        final settings = _permissions.whereType<Map>().firstWhere(
              (p) => moduleMatches('${p['module'] ?? ''}', 'Settings'),
              orElse: () => const {},
            );
        final legacy = _subs(settings).firstWhere(
          (s) => submoduleMatches('${s['key'] ?? ''}', 'settings-notifications'),
          orElse: () => const {},
        );
        return _act(legacy, action) || _pages(legacy).any((pg) => _act(pg, action));
      }
      return false;
    }

    if (modPerm is String) return action == 'view';
    final mod = modPerm as Map;

    if (submoduleKey != null && pageKey != null) {
      final sub = _subs(mod).firstWhere((s) => submoduleMatches('${s['key'] ?? ''}', submoduleKey), orElse: () => const {});
      if (sub.isEmpty) return false;
      final pg = _pages(sub).firstWhere((p) => pageMatches('${p['key'] ?? ''}', pageKey), orElse: () => const {});
      if (pg.isNotEmpty && pg['actions'] is Map) return _act(pg, action);
      return _act(sub, action);
    }

    if (submoduleKey != null) {
      final sub = _subs(mod).firstWhere((s) => submoduleMatches('${s['key'] ?? ''}', submoduleKey), orElse: () => const {});
      if (sub.isEmpty) return false;
      if (_act(sub, action)) return true;
      return _pages(sub).any((p) => _act(p, action));
    }

    if (_act(mod, action)) return true;
    return _subs(mod).any((s) => _act(s, action) || _pages(s).any((p) => _act(p, action)));
  }

  static List<Map> _subs(Map m) => (m['submodules'] is List ? m['submodules'] as List : const []).whereType<Map>().toList();
  static List<Map> _pages(Map m) => (m['pages'] is List ? m['pages'] as List : const []).whereType<Map>().toList();
  static bool _act(Map m, String action) => m['actions'] is Map && (m['actions'] as Map)[action] == true;
}

// ─── permissionUtils.js ───────────────────────────────────────────────────────

String normalizeKey(String? key) =>
    (key ?? '').toLowerCase().trim().replaceAll(RegExp(r'[\s_]+'), '-');

String normalizeAction(String action) {
  final act = action.toLowerCase().trim();
  const standard = {'view', 'create', 'update', 'delete', 'export'};
  if (standard.contains(act)) return act;
  if (const ['approve', 'reject', 'assign', 'status', 'cancel', 'stage', 'patch', 'edit'].contains(act)) return 'update';
  if (const ['convert', 'add', 'import', 'post'].contains(act)) return 'create';
  if (const ['remove', 'destroy'].contains(act)) return 'delete';
  if (const ['list', 'get', 'read'].contains(act)) return 'view';
  return act;
}

bool _matchWithAliases(String permKey, String targetKey, Map<String, List<String>> aliases) {
  final p = normalizeKey(permKey);
  final t = normalizeKey(targetKey);
  if (p == t) return true;
  for (final entry in aliases.entries) {
    final canonical = normalizeKey(entry.key);
    final list = entry.value.map(normalizeKey).toList();
    if (canonical == t || list.contains(t)) {
      if (canonical == p || list.contains(p)) return true;
    }
  }
  return false;
}

bool moduleMatches(String perm, String target) => _matchWithAliases(perm, target, _moduleAliases);
bool submoduleMatches(String perm, String target) => _matchWithAliases(perm, target, _submoduleAliases);
bool pageMatches(String perm, String target) => _matchWithAliases(perm, target, _pageAliases);

const Map<String, List<String>> _moduleAliases = {
  'notification-management': ['notification-management', 'notification_management', 'notifications', 'notification'],
  'user-role-management': ['user-role-management', 'user_role_management', 'user-roles', 'user_roles', 'users', 'roles'],
  'crm-sales': ['crm-sales', 'crm_sales', 'crm', 'sales'],
  'order-management': ['order-management', 'order_management', 'orders', 'order'],
  'payment-transactions': [
    'payment-transactions', 'payment_transactions', 'payment-transaction', 'payment_transaction',
    'payments', 'payment', 'payment-followups', 'payment_followups',
  ],
  'vendor-management': ['vendor-management', 'vendor_management', 'vendors', 'vendor'],
  'website-management': ['website-management', 'website_management', 'website', 'cms'],
  'hr-management': ['hr-management', 'hr_management', 'hr', 'human-resources'],
  'account-management': ['account-management', 'account_management', 'accounts', 'account', 'finance'],
  'inventory-management': ['inventory-management', 'inventory_management', 'inventory', 'stock'],
  'document-management': ['document-management', 'document_management', 'documents', 'document', 'doc-management', 'docs'],
  'planning-module': ['planning-module', 'planning_module', 'planning', 'architect', 'architect-planning-services'],
  'lab-module': ['lab-module', 'lab_module', 'lab', 'laboratory', 'laboratory-management'],
  'vehicle-management-module-1': [
    'vehicle-management-module-1', 'vehicle-management', 'vehicle_management', 'vehicle', 'vehicles', 'fleet',
  ],
  'reports': ['reports', 'report', 'analytics-reports', 'analytics_reports', 'analytics', 'management-reports'],
  'settings': ['settings', 'system-settings', 'system_settings'],
  'dashboard': ['dashboard', 'overview'],
};

const Map<String, List<String>> _submoduleAliases = {
  'notification-center': ['notification-center', 'settings-notifications'],
  'leads': ['leads', 'lead', 'leads-management', 'leads_management', 'leads_directory'],
  'customers': ['customers', 'customer', 'customers-directory', 'customers_directory'],
  'customer-rfq': ['customer-rfq', 'customer_rfq', 'rfq', 'rfqs'],
  'companies': ['companies', 'company', 'company-management', 'companies-management'],
  'contacts': ['contacts', 'contact'],
  'agents': ['agents', 'agent', 'agent-management', 'agents-management', 'agent_management'],
  'lead-rules': ['lead-rules', 'lead_rules', 'assignment-rules', 'rules'],
  'crm-dashboard': ['crm-dashboard', 'crm_dashboard'],
  'orders-list': ['orders-list', 'orders_list', 'orders', 'order', 'orders-directory', 'orders_directory'],
  'orders-flow': ['orders-flow', 'orders_flow', 'order-flow', 'flow', 'stages', 'order-stages'],
  'orders-dispatch': ['orders-dispatch', 'orders_dispatch', 'dispatch', 'packing-dispatch', 'dispatches'],
  'orders-tracking': ['orders-tracking', 'orders_tracking', 'tracking', 'order-tracking'],
  'orders-dashboard': ['orders-dashboard', 'orders_dashboard'],
  'vendors-list': ['vendors-list', 'vendors_list', 'vendors', 'vendor', 'suppliers'],
  'vendor-ratings': ['vendor-ratings', 'vendor_ratings', 'ratings', 'reviews'],
  'vendor-dashboard': ['vendor-dashboard', 'vendor_dashboard'],
  'inventory-items': ['inventory-items', 'inventory_items', 'items', 'items-list', 'items_list', 'stock'],
  'inventory-stock-reports': ['inventory-stock-reports', 'inventory_stock_reports', 'stock-reports', 'stock_reports', 'movements'],
  'inventory-dashboard': ['inventory-dashboard', 'inventory_dashboard'],
  'hr-staff': ['hr-staff', 'hr_staff', 'staff', 'employees', 'staff-list', 'staff_list'],
  'hr-interviews': ['hr-interviews', 'hr_interviews', 'interviews', 'interviews-list', 'interviews_list'],
  'hr-attendance': ['hr-attendance', 'hr_attendance', 'attendance'],
  'hr-payroll': ['hr-payroll', 'hr_payroll', 'hr-salary', 'hr_salary', 'salary', 'payroll'],
  'hr-settings': ['hr-settings', 'hr_settings', 'hr-setting', 'settings'],
  'hr-incentives': ['hr-incentives', 'hr_incentives', 'incentives'],
  'hr-dashboard': ['hr-dashboard', 'hr_dashboard'],
  'accounts-manage': [
    'accounts-manage', 'accounts_manage', 'accounts', 'accounts-all', 'accounts-sales',
    'accounts-purchase', 'accounts-expenses', 'accounts-payments',
  ],
  'accounts-sales': ['accounts-sales', 'accounts_sales', 'sales', 'sales-register'],
  'accounts-purchase': ['accounts-purchase', 'accounts_purchase', 'purchase', 'purchase-register'],
  'accounts-expenses': ['accounts-expenses', 'accounts_expenses', 'expenses'],
  'accounts-payments': ['accounts-payments', 'accounts_payments', 'payments', 'payment-vouchers'],
  'accounts-dashboard': ['accounts-dashboard', 'accounts_dashboard'],
  'website-products': ['website-products', 'website_products', 'products', 'product', 'catalog'],
  'website-stages': ['website-stages', 'website_stages', 'stage-management', 'stages-list'],
  'website-home': ['website-home', 'website_home', 'home', 'banners'],
  'website-about': ['website-about', 'website_about', 'about', 'about-us'],
  'website-services': ['website-services', 'website_services', 'services', 'service'],
  'website-deals': ['website-deals', 'website_deals', 'deals', 'promotions'],
  'website-blogs': ['website-blogs', 'website_blogs', 'blogs', 'blog', 'blog-management'],
  'website-footer': ['website-footer', 'website_footer', 'footer'],
  'website-dashboard': ['website-dashboard', 'website_dashboard'],
  'user-roles-manage': ['user-roles-manage', 'user_roles_manage', 'manage', 'users', 'roles'],
  'user-roles-dashboard': ['user-roles-dashboard', 'user_roles_dashboard'],
  'settings-notifications': ['settings-notifications', 'settings_notifications', 'notifications'],
  'settings-integrations': ['settings-integrations', 'settings_integrations', 'integrations'],
  'settings-configurations': ['settings-configurations', 'settings_configurations', 'configurations'],
};

const Map<String, List<String>> _pageAliases = {
  'leads-list': ['leads-list', 'leads_list', 'leads-directory', 'leads_directory', 'list'],
  'leads-create-edit': ['leads-create-edit', 'leads_create_edit', 'create-edit', 'new', 'edit', 'add'],
  'leads-detail': ['leads-detail', 'leads_detail', 'detail', 'view', 'profile'],
  'customers-list': ['customers-list', 'customers_list', 'list'],
  'customers-create-edit': ['customers-create-edit', 'customers_create_edit', 'new', 'create', 'edit', 'add'],
  'customers-detail': ['customers-detail', 'customers_detail', 'detail', 'profile'],
  'users-tab': ['users-tab', 'users_tab', 'users', 'user-directory'],
  'roles-tab': ['roles-tab', 'roles_tab', 'roles', 'role-matrix'],
  'orders-all': ['orders-all', 'orders_all', 'all', 'list'],
  'orders-detail': ['orders-detail', 'orders_detail', 'detail'],
  'items-list': ['items-list', 'items_list', 'list'],
  'staff-list': ['staff-list', 'staff_list', 'list'],
  'vendors-all': ['vendors-all', 'vendors_all', 'all', 'list'],
  'products-list': ['products-list', 'products_list', 'list'],
  'products-create-edit': ['products-create-edit', 'products_create_edit', 'new', 'create', 'edit'],
};

// ─── designationAccess.js ─────────────────────────────────────────────────────

const superAdminDesignation = 'SuperAdmin';

const fixedDesignations = [
  'Sales and Purchase', 'Vendor', 'Agent', 'Dispatch', 'Accounts',
  'Lab', 'Website', 'Reports', 'Planning', 'HR',
];

String normalizeDesignation(String designation) {
  final t = designation.trim();
  if (t.isEmpty) return '';
  if (RegExp(r'^super\s*admin(istrator)?$', caseSensitive: false).hasMatch(t)) return superAdminDesignation;
  if (RegExp(r'^report$', caseSensitive: false).hasMatch(t)) return 'Reports';
  if (RegExp(r'^sales\s*(and|&)\s*purchase$', caseSensitive: false).hasMatch(t)) return 'Sales and Purchase';
  if (RegExp(r'^hr$', caseSensitive: false).hasMatch(t)) return 'HR';
  for (final d in fixedDesignations) {
    if (d.toLowerCase() == t.toLowerCase()) return d;
  }
  return t;
}

const _settingsAllowList = ['settings-integrations', 'settings-configurations', 'settings-invoice'];
const _common = ['inventory-management', 'user-role-management', 'notification-management', 'Settings'];

const Map<String, List<String>> _designationModules = {
  'Sales and Purchase': [
    'crm-sales', 'order-management', 'payment-transactions', 'vendor-management', 'hr-management', ..._common,
  ],
  'Agent': ['crm-sales', 'order-management', ..._common],
  'Vendor': ['order-management', 'vendor-management', ..._common],
  'Dispatch': ['order-management', 'crm-sales', 'vendor-management', 'hr-management', ..._common],
  'Accounts': ['account-management', 'hr-management', ..._common],
  'Lab': ['lab-module', 'hr-management', ..._common],
  'Website': ['website-management', 'hr-management', ..._common],
  'Reports': ['reports', 'document-management', 'vehicle-management-module-1', 'hr-management', ..._common],
  'Planning': ['planning-module', 'vehicle-management-module-1', 'hr-management', ..._common],
  'HR': ['hr-management', ..._common],
};

/// HR pages each designation may reach (`restrictedSubmodules['hr-management']`
/// of designationAccess.js, front and back end). The HR list names
/// `hr-employees`, not the `hr-staff` key the Employees page uses — copied as
/// is, since the server rejects what this list rejects.
const _hrSelfService = ['hr-dashboard', 'hr-attendance', 'hr-request'];
const Map<String, List<String>> _designationHrSubmodules = {
  'Sales and Purchase': _hrSelfService,
  'Dispatch': _hrSelfService,
  'Accounts': _hrSelfService,
  'Lab': _hrSelfService,
  'Website': _hrSelfService,
  'Reports': _hrSelfService,
  'Planning': _hrSelfService,
  'HR': [
    'hr-dashboard',
    'hr-employees',
    'hr-interviews',
    'hr-attendance',
    'hr-payroll',
    'hr-salary',
    'hr-assets',
    'hr-settings',
  ],
};

const Map<String, List<String>> _designationModuleAliases = {
  'crm-sales': ['crm-sales', 'crm_sales', 'crm', 'sales'],
  'order-management': ['order-management', 'order_management', 'orders', 'order'],
  'payment-transactions': ['payment-transactions', 'payment_transactions', 'payment-transaction', 'payment_transaction', 'payments', 'payment'],
  'vendor-management': ['vendor-management', 'vendor_management', 'vendors', 'vendor'],
  'account-management': ['account-management', 'account_management', 'accounts', 'account', 'finance'],
  'inventory-management': ['inventory-management', 'inventory_management', 'inventory', 'inventories', 'stock', 'stocks'],
  'lab-module': ['lab-module', 'lab_module', 'lab', 'laboratory', 'laboratory-management'],
  'website-management': ['website-management', 'website_management', 'website', 'cms'],
  'reports': ['reports', 'report', 'analytics-reports', 'analytics_reports', 'analytics'],
  'document-management': ['document-management', 'document_management', 'documents', 'document', 'doc-management', 'docs'],
  'vehicle-management-module-1': ['vehicle-management-module-1', 'vehicle-management', 'vehicle_management', 'vehicle', 'vehicles', 'fleet'],
  'planning-module': ['planning-module', 'planning_module', 'planning', 'architect', 'architect-planning-services'],
  'hr-management': ['hr-management', 'hr_management', 'hr', 'human-resources'],
  'user-role-management': ['user-role-management', 'user_role_management', 'user-roles', 'user_roles', 'users', 'roles'],
  'Settings': ['settings', 'Settings', 'system-settings', 'system_settings'],
  'dashboard': ['dashboard', 'overview'],
};

const Map<String, List<String>> _designationSubAliases = {
  'inventory-items': ['inventory-items', 'inventory_items', 'items', 'items-list', 'items_list', 'catalog'],
  'inventory-stock-reports': ['inventory-stock-reports', 'inventory_stock_reports', 'stock-reports', 'stock_reports', 'movements', 'stocks'],
  'inventory-dashboard': ['inventory-dashboard', 'inventory_dashboard', 'dashboard'],
  'settings-notifications': ['settings-notifications', 'settings_notifications', 'notifications'],
  'settings-integrations': ['settings-integrations', 'settings_integrations', 'integrations'],
  'settings-configurations': ['settings-configurations', 'settings_configurations', 'configurations'],
};

String _canonical(String key, Map<String, List<String>> aliases) {
  final norm = normalizeKey(key);
  for (final e in aliases.entries) {
    if (e.key.toLowerCase() == norm || e.value.any((a) => a.toLowerCase() == norm)) return e.key;
  }
  return key;
}

bool isModuleAllowedForDesignation(String designation, String module) {
  final norm = normalizeDesignation(designation);
  if (norm == superAdminDesignation) return true;
  final canMod = _canonical(module, _designationModuleAliases);
  if (canMod == 'dashboard' || canMod == 'reports') return true;
  final allowed = _designationModules[norm] ?? const [];
  return allowed.any((m) => _canonical(m, _designationModuleAliases) == canMod);
}

bool isSubmoduleAllowedForDesignation(String designation, String module, String submodule) {
  final norm = normalizeDesignation(designation);
  if (norm == superAdminDesignation) return true;
  if (!isModuleAllowedForDesignation(norm, module)) return false;
  final canMod = _canonical(module, _designationModuleAliases);
  final canSub = _canonical(submodule, _designationSubAliases);
  if (!_designationModules.containsKey(norm)) return false; // unmapped → []
  if (canMod == 'Settings') {
    return _settingsAllowList.any((s) => _canonical(s, _designationSubAliases) == canSub);
  }
  final hr = canMod == 'hr-management' ? _designationHrSubmodules[norm] : null;
  if (hr != null) return hr.any((s) => _canonical(s, _designationSubAliases) == canSub);
  return true;
}
