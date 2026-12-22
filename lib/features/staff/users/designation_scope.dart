import 'package:flutter/material.dart';

// Port of the designation helpers in the live web's staffScope chunk
// (FIXED_DESIGNATIONS, DESIGNATION_COLORS, DESIGNATION_MODULE_MAPPING,
// normalizeDesignation, isModuleAllowedForDesignation,
// isSubmoduleAllowedForDesignation). The shared `permissions.dart` still has
// an older mapping (no "Custom" designation, different module lists), so the
// User & Role screens use this copy to match the web exactly.

const webSuperAdminDesignation = 'SuperAdmin';
const webCustomDesignation = 'Custom';

/// `FIXED_DESIGNATIONS`, in the web's order.
const webFixedDesignations = [
  'Sales and Purchase',
  'Vendor',
  'Agent',
  'Dispatch',
  'Accounts',
  'Lab',
  'Website',
  'Reports',
  'Planning',
  'HR',
  'Custom',
];

/// `normalizeDesignation`.
String webNormalizeDesignation(String designation) {
  final t = designation.trim();
  if (t.isEmpty) return '';
  if (RegExp(r'^super\s*admin(istrator)?$', caseSensitive: false).hasMatch(t)) return webSuperAdminDesignation;
  if (RegExp(r'^custom$', caseSensitive: false).hasMatch(t)) return webCustomDesignation;
  if (RegExp(r'^report$', caseSensitive: false).hasMatch(t)) return 'Reports';
  if (RegExp(r'^sales\s*(and|&)\s*purchase$', caseSensitive: false).hasMatch(t)) return 'Sales and Purchase';
  if (RegExp(r'^hr$', caseSensitive: false).hasMatch(t)) return 'HR';
  for (final d in webFixedDesignations) {
    if (d.toLowerCase() == t.toLowerCase()) return d;
  }
  return t;
}

/// `DESIGNATION_COLORS` (designation tags in the users / roles tables).
Color webDesignationColor(String designation) => switch (designation) {
  'Sales and Purchase' => const Color(0xFFF5222D), // antd "red"
  'Vendor' => const Color(0xFF7C3AED),
  'Agent' => const Color(0xFF0284C7),
  'Dispatch' => const Color(0xFF0891B2),
  'Accounts' => const Color(0xFF059669),
  'Lab' => const Color(0xFFDC2626),
  'Website' => const Color(0xFF4F46E5),
  'Reports' || 'Report' => const Color(0xFF0284C7),
  'Planning' => const Color(0xFF9333EA),
  'HR' => const Color(0xFFEC4899),
  'Custom' => const Color(0xFFEA580C),
  'SuperAdmin' => const Color(0xFFDB2777),
  _ => const Color(0xFF64748B),
};

/// `DESIGNATION_MODULE_MAPPING` — `null` means every module (Custom).
const Map<String, List<String>?> _allowedModules = {
  'Sales and Purchase': [
    'dashboard',
    'crm-sales',
    'order-management',
    'vendor-management',
    'hr-management',
    'notification-management',
  ],
  'Vendor': ['dashboard', 'vendor-management', 'order-management', 'notification-management'],
  'Agent': ['dashboard', 'crm-sales', 'order-management', 'notification-management'],
  'Dispatch': ['dashboard', 'order-management', 'vendor-management', 'hr-management', 'notification-management'],
  'Accounts': [
    'dashboard',
    'account-management',
    'inventory-management',
    'vehicle-management-module-1',
    'hr-management',
    'notification-management',
  ],
  'Lab': ['dashboard', 'lab-module', 'hr-management', 'notification-management'],
  'Website': ['dashboard', 'website-management', 'hr-management', 'notification-management'],
  'Reports': ['document-management', 'reports', 'hr-management', 'notification-management'],
  'Planning': ['dashboard', 'planning-module', 'hr-management', 'notification-management'],
  'HR': ['hr-management', 'user-role-management', 'Settings', 'notification-management'],
  'Custom': null,
};

/// HR self-service pages every staff designation gets.
const _hrSelfService = {'hr-management': ['hr-dashboard', 'hr-attendance', 'hr-request']};

const Map<String, Map<String, List<String>>> _restrictedSubmodules = {
  'Sales and Purchase': _hrSelfService,
  'Dispatch': _hrSelfService,
  'Accounts': _hrSelfService,
  'Lab': _hrSelfService,
  'Website': _hrSelfService,
  'Reports': _hrSelfService,
  'Planning': _hrSelfService,
  'HR': {
    'hr-management': [
      'hr-dashboard',
      'hr-employees',
      'hr-interviews',
      'hr-attendance',
      'hr-payroll',
      'hr-assets',
      'hr-settings',
    ],
    'Settings': ['settings-integrations', 'settings-configurations', 'settings-invoice'],
  },
};

const Map<String, List<String>> _moduleAliases = {
  'notification-management': ['notification-management', 'notification_management', 'notifications', 'notification'],
  'crm-sales': ['crm-sales', 'crm_sales', 'crm', 'sales'],
  'order-management': ['order-management', 'order_management', 'orders', 'order'],
  'payment-transactions': [
    'payment-transactions',
    'payment_transactions',
    'payment-transaction',
    'payment_transaction',
    'payments',
    'payment',
  ],
  'vendor-management': ['vendor-management', 'vendor_management', 'vendors', 'vendor'],
  'account-management': ['account-management', 'account_management', 'accounts', 'account', 'finance'],
  'inventory-management': [
    'inventory-management',
    'inventory_management',
    'inventory',
    'inventories',
    'stock',
    'stocks',
  ],
  'lab-module': ['lab-module', 'lab_module', 'lab', 'laboratory', 'laboratory-management'],
  'website-management': ['website-management', 'website_management', 'website', 'cms'],
  'reports': ['reports', 'report', 'analytics-reports', 'analytics_reports', 'analytics'],
  'document-management': [
    'document-management',
    'document_management',
    'documents',
    'document',
    'doc-management',
    'docs',
  ],
  'vehicle-management-module-1': [
    'vehicle-management-module-1',
    'vehicle-management',
    'vehicle_management',
    'vehicle',
    'vehicles',
    'fleet',
  ],
  'planning-module': ['planning-module', 'planning_module', 'planning', 'architect', 'architect-planning-services'],
  'hr-management': ['hr-management', 'hr_management', 'hr', 'human-resources'],
  'user-role-management': ['user-role-management', 'user_role_management', 'user-roles', 'user_roles', 'users', 'roles'],
  'Settings': ['settings', 'Settings', 'system-settings', 'system_settings'],
  'dashboard': ['dashboard', 'overview'],
};

const Map<String, List<String>> _submoduleAliases = {
  'inventory-items': ['inventory-items', 'inventory_items', 'items', 'items-list', 'items_list', 'catalog'],
  'inventory-stock-reports': [
    'inventory-stock-reports',
    'inventory_stock_reports',
    'stock-reports',
    'stock_reports',
    'movements',
    'stocks',
  ],
  'inventory-dashboard': ['inventory-dashboard', 'inventory_dashboard', 'dashboard'],
  'settings-notifications': ['settings-notifications', 'settings_notifications', 'notifications'],
  'settings-integrations': ['settings-integrations', 'settings_integrations', 'integrations'],
  'settings-configurations': ['settings-configurations', 'settings_configurations', 'configurations'],
};

String _canonical(String key, Map<String, List<String>> aliases) {
  final t = key.toLowerCase().trim().replaceAll(RegExp(r'[\s_]+'), '-');
  for (final e in aliases.entries) {
    if (e.key.toLowerCase() == t || e.value.any((a) => a.toLowerCase() == t)) return e.key;
  }
  return key;
}

bool _unrestricted(String norm) => norm == webSuperAdminDesignation || norm == webCustomDesignation;

/// `getAllowedModulesForDesignation`: `null` = all modules.
List<String>? webAllowedModules(String designation) {
  final norm = webNormalizeDesignation(designation);
  if (_unrestricted(norm)) return null;
  if (!_allowedModules.containsKey(norm)) return const [];
  return _allowedModules[norm];
}

/// `isModuleAllowedForDesignation`.
bool webModuleAllowed(String designation, String module) {
  final norm = webNormalizeDesignation(designation);
  if (_unrestricted(norm)) return true;
  final allowed = webAllowedModules(norm);
  if (allowed == null) return true;
  final key = _canonical(module, _moduleAliases);
  return allowed.any((m) => _canonical(m, _moduleAliases) == key);
}

/// `isSubmoduleAllowedForDesignation`.
bool webSubmoduleAllowed(String designation, String module, String submodule) {
  if (submodule.isEmpty) return webModuleAllowed(designation, module);
  final norm = webNormalizeDesignation(designation);
  if (_unrestricted(norm)) return true;
  if (!webModuleAllowed(norm, module)) return false;
  final mod = _canonical(module, _moduleAliases);
  if (!_allowedModules.containsKey(norm)) return false;
  final restricted = (_restrictedSubmodules[norm] ?? const {})[mod];
  if (restricted == null) return true;
  final sub = _canonical(submodule, _submoduleAliases);
  return restricted.any((s) => _canonical(s, _submoduleAliases) == sub);
}
