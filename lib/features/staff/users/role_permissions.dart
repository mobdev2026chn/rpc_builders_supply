import '../../../core/utils/json.dart';
import 'designation_scope.dart';

// Port of the live web role editor (`u1`, /admin/erp/user-roles/create and
// /edit/:id) and its permission tree `r1` (PERMISSION_HIERARCHY): the
// Module → Submodule → Tab/Page matrix, the allowed actions per row (`re`),
// the cascading toggles, presets, the saved-permission merge (`EXe`), the
// coverage stats and the save payload.

/// Action columns, in the web's order (`l1`).
const permissionActions = ['view', 'create', 'update', 'delete', 'export'];

String permissionActionLabel(String action) => switch (action) {
  'view' => 'Read',
  'create' => 'Create',
  'update' => 'Update',
  'delete' => 'Delete',
  'export' => 'Export',
  _ => action,
};

/// Tri-state of a toggle that summarises child rows.
enum Tri { off, partial, on }

/// One node of the matrix: a module, a submodule or a page / tab.
class PermNode {
  PermNode(this.key, this.name, {this.readOnly = false, this.allowed, this.children = const []});

  final String key;
  final String name;

  /// `isReadOnly` of the web tree.
  final bool readOnly;

  /// `allowedActions` of the web tree (`null` when the node has none).
  final List<String>? allowed;
  final List<PermNode> children;
  final Map<String, bool> actions = {for (final a in permissionActions) a: false};

  bool can(String action) => actions[action] == true;

  void _fill(bool Function(String action) value) {
    for (final a in permissionActions) {
      actions[a] = value(a);
    }
  }
}

PermNode _n(String key, String name, [List<PermNode> children = const []]) =>
    PermNode(key, name, children: children);

/// `isReadOnly: true, allowedActions: ['view']`.
PermNode _v(String key, String name, [List<PermNode> children = const []]) =>
    PermNode(key, name, readOnly: true, allowed: const ['view'], children: children);

PermNode _a(String key, String name, List<String> allowed, [List<PermNode> children = const []]) =>
    PermNode(key, name, allowed: allowed, children: children);

/// `PERMISSION_HIERARCHY` (`r1`) of the live bundle.
List<PermNode> _tree() => [
  _v('dashboard', 'Dashboard', [
    _v('dashboard-overview', 'Overview', [
      _v('dashboard-metrics', 'KPI Metrics & Summary'),
      _v('dashboard-analytics', 'Analytics & Trends'),
    ]),
  ]),
  _n('user-role-management', 'User & Role Management', [
    _v('user-roles-dashboard', 'Dashboard', [
      _v('user-roles-analytics', 'User & Role Metrics'),
    ]),
    _n('user-roles-manage', 'Manage Roles & Users', [
      _n('users-tab', 'Manage Users Tab'),
      _n('roles-tab', 'Manage Roles Tab'),
      _n('activity-log-tab', 'Activity Log Tab'),
    ]),
  ]),
  _n('crm-sales', 'CRM & Sales', [
    _v('crm-dashboard', 'Dashboard', [
      _v('crm-stats', 'Pipeline Stats & Conversion'),
    ]),
    _n('leads', 'Lead Management', [
      _n('leads-list', 'Leads List'),
      _n('leads-create-edit', 'Add / Edit Lead'),
      _n('leads-detail', 'Lead Detail View'),
    ]),
    _n('lead-rules', 'Lead Assignment Rules', [
      _n('lead-rules-list', 'Assignment Rules Tab'),
      _n('user-lead-allocation', 'User Lead Allocation Tab'),
      _n('indiamart-integration', 'IndiaMART Leads Tab'),
      _n('whatsapp-integration', 'WhatsApp Leads Tab'),
    ]),
    _n('customers', 'Customer Management', [
      _n('customers-list', 'Customers List'),
      _n('customers-create-edit', 'Add / Edit Customer'),
      _n('customers-detail', 'Customer Detail View'),
    ]),
    _n('customer-rfq', 'Customer RFQ', [
      _n('rfq-list', 'RFQ List'),
      _n('rfq-create', 'Create RFQ'),
    ]),
    _n('companies', 'Company Management', [
      _n('companies-list', 'Companies List'),
      _n('companies-create-edit', 'Add / Edit Company'),
      _n('companies-detail', 'Company Detail View'),
    ]),
    _n('contacts', 'Contact Management', [
      _n('contacts-list', 'Contacts List'),
      _n('additional-contacts', 'Additional Contacts Tab'),
    ]),
    _n('activities', 'Activities & Tasks', [
      _n('activities-list', 'Activities & Tasks List'),
    ]),
    _n('agents', 'Agent Management', [
      _n('agents-list', 'Agents Directory'),
      _n('agents-create-edit', 'Add / Edit Agent'),
    ]),
  ]),
  _n('order-management', 'Order Management', [
    _v('orders-dashboard', 'Dashboard', [
      _v('orders-analytics', 'Order Metrics'),
    ]),
    _n('orders-flow', 'Order Flow Architecture', [
      _n('order-stages', 'Stages Pipeline'),
    ]),
    _n('orders-list', 'Order Management', [
      _n('orders-all', 'Orders List'),
      _n('orders-detail', 'Order Detail View'),
    ]),
    _n('orders-dispatch', 'Dispatch Manager', [
      _n('dispatch-list', 'Dispatch Queue & Manifests'),
    ]),
    _n('orders-tracking', 'Order Tracking', [
      _n('tracking-monitor', 'Live Tracking Monitor'),
    ]),
  ]),
  _n('payment-transactions', 'Payment Transactions', [
    _n('payments', 'Payments & Collections', [
      _n('payments-list', 'Transactions Ledger'),
      _n('payments-followups', 'Payment Follow-up Calls'),
    ]),
  ]),
  _n('vendor-management', 'Vendor Management', [
    _v('vendor-dashboard', 'Dashboard', [
      _v('vendor-overview', 'Vendor Stats'),
    ]),
    _n('vendors-list', 'Vendor Management', [
      _n('vendors-all', 'Vendors Directory Tab'),
      _n('vendors-create-edit', 'Add / Edit Vendor'),
      _n('vendors-detail', 'Vendor Detail View'),
      _n('vendor-assignment', 'Vendor Assignment Tab'),
      _n('vendor-registration', 'Vendor Applications'),
    ]),
    _n('vendor-ratings', 'Ratings & Reviews', [
      _n('ratings-list', 'Ratings & Reviews Tab'),
    ]),
  ]),
  _n('website-management', 'Website Management (CMS)', [
    _v('website-dashboard', 'Dashboard', [
      _v('website-stats', 'Website Catalog Analytics'),
    ]),
    _n('website-home', 'Home', [
      _n('banners-editor', 'Home Page Sections'),
    ]),
    _n('website-about', 'About Us', [
      _n('about-sections', 'About Us Sections'),
    ]),
    _n('website-services', 'Services', [
      _n('services-list', 'Services List'),
    ]),
    _n('website-products', 'Products', [
      _n('products-list', 'Products List'),
      _n('products-create-edit', 'Add / Edit Product'),
      _n('product-configurator', 'Product Configurator'),
    ]),
    _n('website-stages', 'Stage Management', [
      _n('stages-list', 'Stage Management'),
    ]),
    _n('website-deals', 'Deals of the Day', [
      _n('deals-list', 'Deals of the Day List'),
    ]),
    _n('website-blogs', 'Blogs', [
      _n('blogs-banner', 'Blog Banner Tab'),
      _n('blogs-category', 'Blog Category Tab'),
      _n('blogs-list', 'Blogs List Tab'),
      _n('blogs-create-edit', 'Add / Edit Blog'),
    ]),
    _n('website-footer', 'Footer Management', [
      _n('footer-editor', 'Footer Content & Links'),
    ]),
  ]),
  _n('hr-management', 'HR Management', [
    _v('hr-dashboard', 'Dashboard', [
      _v('hr-overview', 'HR Metrics & Headcount'),
    ]),
    _n('hr-staff', 'Employees', [
      _n('staff-list', 'Employees Directory'),
    ]),
    _n('hr-interviews', 'Interviews', [
      _n('interviews-list', 'Interview Candidates'),
    ]),
    _n('hr-attendance', 'Attendance Tracking', [
      _a('attendance-records', 'Daily Logs & Leave Approvals', const ['view', 'create', 'update', 'export']),
    ]),
    _n('hr-request', 'Request', [
      _a('hr-requests-list', 'Leave, Permission & Asset Requests', const ['view', 'create', 'update', 'delete']),
    ]),
    _n('hr-payroll', 'Salary Management', [
      _a('payroll-runs', 'Monthly Salary & Payslips', const ['view', 'create', 'update', 'export']),
    ]),
    _n('hr-assets', 'Assets', [
      _n('hr-assets-list', 'Asset Master, Requests & Returns'),
    ]),
    _n('hr-settings', 'HR Settings', [
      _a('hr-settings-config', 'Leave, Permission & Shift Settings', const ['view', 'create', 'update', 'delete']),
    ]),
  ]),
  _n('account-management', 'Account Management', [
    _v('accounts-dashboard', 'Dashboard', [
      _v('financial-summary', 'P&L Summary & Balance Sheet'),
    ]),
    _n('accounts-manage', 'Accounts', [
      _n('accounts-purchase-tab', 'Purchase Tab'),
      _n('accounts-sales-tab', 'Sales Tab'),
      _n('accounts-expense-tab', 'Expenses Tab'),
      _n('accounts-payments-tab', 'Payments Tab'),
      _n('accounts-approvals-tab', 'Payment Approvals Tab'),
    ]),
    _n('accounts-company', 'Company', [
      _n('accounts-company-list', 'Company List'),
    ]),
  ]),
  _n('inventory-management', 'Inventory Management', [
    _v('inventory-dashboard', 'Dashboard', [
      _v('stock-kpis', 'Stock Valuation & Low Stock Alerts'),
    ]),
    _n('inventory-items', 'Inventory Items Catalog', [
      _n('items-list', 'Items Directory & Stock Adjustments'),
    ]),
    _n('inventory-stock-reports', 'Stock Reports & Movement', [
      _n('stock-audit-logs', 'Stock Movement Audit Ledger'),
    ]),
  ]),
  _n('document-management', 'Document Management', [
    _n('doc-hub', 'Document Hub', [
      _n('doc-overview', 'Document Hub & Repository'),
    ]),
    _n('doc-employee', 'Employee Documents', [
      _n('employee-docs-list', 'Employee Document Vault'),
    ]),
    _n('doc-vehicle', 'Vehicle Documents', [
      _n('vehicle-docs-list', 'Vehicle Documents & Expiry'),
    ]),
    _n('doc-customer', 'Customer Documents', [
      _n('customer-docs-list', 'Customer Document Vault & Media'),
    ]),
    _n('doc-vendor', 'Vendor Documents', [
      _n('vendor-docs-list', 'Vendor Documents & Slips'),
    ]),
    _n('doc-staff-reports', 'Staff Reports', [
      _n('staff-reports-list', 'Staff Reports & Schedules'),
    ]),
    _n('doc-assets', 'Asset Management', [
      _n('asset-docs-list', 'Asset Media & Invoices'),
    ]),
  ]),
  _n('planning-module', 'Architect & Planning Services', [
    _v('planning-overview', 'Planning Overview', [
      _v('planning-metrics', 'KPI Metrics & Pipeline'),
    ]),
    _n('planning-leads', 'Planning CRM & Leads', [
      _n('leads-list', 'Leads Directory & Pipeline'),
      _n('follow-ups-tab', 'Follow-ups & Reminders'),
    ]),
    _n('planning-work-orders', 'Work Orders & Admin Hub', [
      _n('work-orders-list', 'Work Orders Directory'),
      _n('review-submissions', 'Review & Approvals Hub'),
    ]),
    _n('planning-my-tasks', 'Job Worker Portal', [
      _n('assigned-tasks', 'My Assigned Work Orders'),
      _n('upload-deliverables', 'Upload Finished Drawings'),
    ]),
  ]),
  _n('lab-module', 'Laboratory Management', [
    _n('lab-overview', 'Lab Overview', [
      _n('quality-tests', 'Batch Tests & ISO Reports'),
    ]),
  ]),
  _n('vehicle-management-module-1', 'Vehicle Management', [
    _v('vehicle-dashboard', 'Fleet Dashboard', [
      _v('fleet-metrics', 'Fleet Metrics & KPIs'),
    ]),
    _n('vehicle-list', 'Vehicle', [
      _n('vehicles-all', 'Vehicles List Tab'),
      _n('vehicles-timeline', 'Vehicle Timeline Tab'),
    ]),
    _n('vehicle-expenses', 'Vehicle Expenses', [
      _n('expenses-ledger', 'Vehicle Expenses Tab'),
    ]),
    _n('vehicle-reminders', 'Vehicle Reminders', [
      _n('reminders-alerts', 'Vehicle Reminders Tab'),
    ]),
    _n('vehicle-management-1', 'Fleet & Transport Logistics', [
      _n('fleet-monitor', 'Fleet Vehicles & Maintenance'),
    ]),
  ]),
  _a('reports', 'Analytics & Reports', const ['view', 'export'], [
    _a('reports', 'Management Reports', const ['view', 'export'], [
      _a('reports-builder', 'Data Exports & Audit Reports', const ['view', 'export']),
    ]),
  ]),
  _v('notification-management', 'Notifications', [
    _v('notification-center', 'Notification Center', [
      _v('notification-templates', 'Notifications Inbox'),
    ]),
  ]),
  _a('Settings', 'Settings', const ['view', 'create', 'update', 'delete'], [
    _a('settings-integrations', 'Integrations & APIs', const ['view', 'create', 'update', 'delete'], [
      _a('api-credentials', 'Connected Services & Webhooks', const ['view', 'create', 'update', 'delete']),
    ]),
    _a('settings-configurations', 'System Configurations', const ['view', 'create', 'update', 'delete'], [
      _a('general-config', 'General Settings & Branding', const ['view', 'create', 'update', 'delete']),
    ]),
    _a('settings-invoice', 'Invoice Settings', const ['view', 'create', 'update', 'delete'], [
      _a('invoice-template', 'Invoice Template & Rules', const ['view', 'create', 'update', 'delete']),
    ]),
  ]),
];

/// Keys of the modules in the web's permission tree, in order.
final List<String> permissionModuleKeys = [for (final m in _tree()) m.key];

/// Total number of modules in the permission tree.
int get permissionModuleCount => permissionModuleKeys.length;

/// Editable copy of a role's permissions, merged onto the full tree.
class PermissionMatrix {
  PermissionMatrix._(this.modules);

  final List<PermNode> modules;

  /// `a1()`: every action off.
  factory PermissionMatrix.blank() => PermissionMatrix._(_tree());

  /// `wXe()` + designation scope (the "Full Access" button).
  factory PermissionMatrix.full([String designation = '']) {
    final matrix = PermissionMatrix.blank();
    matrix._fillAll((mod, sub, page, a) => allowedFor(mod, sub, page).contains(a));
    matrix._presetScope(designation);
    return matrix;
  }

  /// `TXe()` + designation scope (the "Read Only" button): Read on every row.
  factory PermissionMatrix.readOnly([String designation = '']) {
    final matrix = PermissionMatrix.blank();
    matrix._fillAll((mod, sub, page, a) => a == 'view');
    matrix._presetScope(designation);
    return matrix;
  }

  /// `EXe(role.permissions)`: copies saved actions onto the tree (only the
  /// actions each row allows), migrating legacy Settings → settings-notifications
  /// entries to Notifications → notification-center.
  factory PermissionMatrix.fromSaved(List<dynamic> saved) {
    final matrix = PermissionMatrix.blank();
    if (saved.isEmpty) return matrix;
    final entries = <dynamic>[
      for (final e in saved)
        if (e is Map) {...asJson(e), 'submodules': asJsonList(e['submodules'])} else e,
    ];
    final settingsIndex = entries.indexWhere(
      (e) => e is Map && str(asJson(e), const ['module']).toLowerCase() == 'settings',
    );
    if (settingsIndex >= 0) {
      final settings = asJson(entries[settingsIndex]);
      final subs = asJsonList(settings['submodules']);
      final legacy = [
        for (final s in subs)
          if (str(s, const ['key']).toLowerCase() == 'settings-notifications')
            {...s, 'key': 'notification-center', 'name': 'Notification Center'},
      ];
      if (legacy.isNotEmpty) {
        entries[settingsIndex] = {
          ...settings,
          'submodules': [
            for (final s in subs)
              if (str(s, const ['key']).toLowerCase() != 'settings-notifications') s,
          ],
        };
        final notifIndex = entries.indexWhere(
          (e) => e is Map && str(asJson(e), const ['module']).toLowerCase() == 'notification-management',
        );
        if (notifIndex == -1) {
          entries.add({
            'module': 'notification-management',
            'name': 'Notifications',
            'actions': const <String, bool>{},
            'submodules': legacy,
          });
        } else {
          final current = asJson(entries[notifIndex]);
          final currentSubs = asJsonList(current['submodules']);
          final has = currentSubs.any((s) => str(s, const ['key']).toLowerCase() == 'notification-center');
          entries[notifIndex] = {
            ...current,
            'submodules': has ? currentSubs : [...currentSubs, ...legacy],
          };
        }
      }
    }

    final byModule = <String, Json>{};
    for (final e in entries) {
      if (e is String && e.isNotEmpty) {
        byModule[e.toLowerCase()] = {
          'module': e,
          'actions': {'view': true},
          'submodules': const <Json>[],
        };
      } else if (e is Map) {
        final m = asJson(e);
        final key = str(m, const ['module']);
        if (key.isNotEmpty) byModule[key.toLowerCase()] = m;
      }
    }

    // i1(allowed, saved, false)
    void copy(PermNode node, List<String>? allowedList, dynamic savedActions) {
      final saved = savedActions is Map ? savedActions : const {};
      node._fill((a) => (allowedList == null || allowedList.contains(a)) && saved[a] == true);
    }

    for (final mod in matrix.modules) {
      final saved = byModule[mod.key.toLowerCase()];
      if (saved == null) continue;
      final modRo = mod.readOnly || mod.key == 'dashboard' || mod.key == 'notification-management';
      final modAllowed = modRo ? const ['view'] : mod.allowed;
      copy(mod, modAllowed, saved['actions']);
      final subs = <String, Json>{
        for (final s in asJsonList(saved['submodules']))
          if (str(s, const ['key']).isNotEmpty) str(s, const ['key']).toLowerCase(): s,
      };
      for (final sub in mod.children) {
        final savedSub = subs[sub.key.toLowerCase()];
        if (savedSub == null) continue;
        final subRo = modRo || sub.readOnly;
        final subAllowed = subRo ? const ['view'] : (sub.allowed ?? modAllowed);
        copy(sub, subAllowed, savedSub['actions']);
        final pages = <String, Json>{
          for (final p in asJsonList(savedSub['pages']))
            if (str(p, const ['key']).isNotEmpty) str(p, const ['key']).toLowerCase(): p,
        };
        for (final page in sub.children) {
          final pageAllowed = subRo || page.readOnly ? const ['view'] : (page.allowed ?? subAllowed);
          final savedPage = pages[page.key.toLowerCase()];
          if (savedPage != null) copy(page, pageAllowed, savedPage['actions']);
        }
      }
    }
    return matrix;
  }

  PermNode? module(String key) {
    for (final m in modules) {
      if (m.key == key) return m;
    }
    return null;
  }

  /// `re(module, submodule, page)`: the actions a row accepts.
  static List<String> allowedFor(PermNode mod, [PermNode? sub, PermNode? page]) {
    if (mod.key == 'dashboard' ||
        mod.key == 'notification-management' ||
        mod.readOnly ||
        (sub?.readOnly ?? false) ||
        (page?.readOnly ?? false)) {
      return const ['view'];
    }
    final list = page?.allowed ?? sub?.allowed ?? mod.allowed;
    if (list != null && list.isNotEmpty) return permissionActions.where(list.contains).toList();
    if (mod.key == 'reports') return const ['view', 'export'];
    return permissionActions;
  }

  void _fillAll(bool Function(PermNode mod, PermNode? sub, PermNode? page, String action) value) {
    for (final m in modules) {
      m._fill((a) => value(m, null, null, a));
      for (final s in m.children) {
        s._fill((a) => value(m, s, null, a));
        for (final p in s.children) {
          p._fill((a) => value(m, s, p, a));
        }
      }
    }
  }

  static void _clearNode(PermNode node) {
    node._fill((_) => false);
    for (final c in node.children) {
      _clearNode(c);
    }
  }

  /// `a1()` — the "Clear All" button.
  void clear() {
    for (final m in modules) {
      _clearNode(m);
    }
  }

  void _presetScope(String designation) {
    if (designation.isNotEmpty && designation != webSuperAdminDesignation) restrictTo(designation);
  }

  // ─── Designation scope ───────────────────────────────────────────────────

  /// `handleDesignationChange`: zeroes every module / submodule the
  /// designation may not use.
  void restrictTo(String designation) {
    for (final m in modules) {
      if (!webModuleAllowed(designation, m.key)) {
        _clearNode(m);
        continue;
      }
      for (final s in m.children) {
        if (!webSubmoduleAllowed(designation, m.key, s.key)) _clearNode(s);
      }
    }
  }

  /// Modules (with their submodules) in the designation's scope; every module
  /// when [system] or no designation is chosen.
  List<(PermNode, List<PermNode>)> scoped(String designation, {bool system = false}) {
    final filter = designation.isNotEmpty && !system;
    return [
      for (final m in modules)
        if (!filter || webModuleAllowed(designation, m.key))
          (
            m,
            [
              for (final s in m.children)
                if (!filter || webSubmoduleAllowed(designation, m.key, s.key)) s,
            ],
          ),
    ];
  }

  /// The matrix rows shown (`ue`): designation scope, the access filter
  /// (`ALL` / `ACTIVE` / `INACTIVE`) and the search over module, submodule and
  /// page names / keys.
  List<(PermNode, List<PermNode>)> visible(
    String designation, {
    bool system = false,
    String filter = 'ALL',
    String search = '',
  }) {
    var list = scoped(designation, system: system);
    if (filter == 'ACTIVE') list = list.where((e) => hasAccess(e.$1, e.$2)).toList();
    if (filter == 'INACTIVE') list = list.where((e) => !hasAccess(e.$1, e.$2)).toList();
    final q = search.trim().toLowerCase();
    if (q.isEmpty) return list;
    bool hit(PermNode n) => n.name.toLowerCase().contains(q) || n.key.toLowerCase().contains(q);
    return list.where((e) => hit(e.$1) || e.$2.any((s) => hit(s) || s.children.any(hit))).toList();
  }

  /// `le`: the module, one of [subs] or one of their pages has any action.
  static bool hasAccess(PermNode mod, [List<PermNode>? subs]) {
    bool any(PermNode n) => permissionActions.any(n.can);
    return any(mod) || (subs ?? mod.children).any((s) => any(s) || s.children.any(any));
  }

  // ─── Toggles (cascade rules of the web editor) ───────────────────────────

  static void _reEvaluateModule(PermNode mod, String action) {
    if (mod.children.isEmpty) return;
    final subs = mod.children.where((s) => allowedFor(mod, s).contains(action)).toList();
    mod.actions[action] = subs.isNotEmpty && subs.every((s) => s.can(action));
  }

  /// `ie`: one action of one page.
  void togglePage(PermNode mod, PermNode sub, PermNode page, String action, bool value) {
    if (!allowedFor(mod, sub, page).contains(action)) return;
    page.actions[action] = value;
    if (sub.children.isNotEmpty) sub.actions[action] = sub.children.every((p) => p.can(action));
    _reEvaluateModule(mod, action);
  }

  /// `ae`: one action of a submodule and its pages.
  void toggleSubmodule(PermNode mod, PermNode sub, String action, bool value) {
    if (!allowedFor(mod, sub).contains(action)) return;
    sub.actions[action] = value;
    for (final p in sub.children) {
      if (allowedFor(mod, sub, p).contains(action)) p.actions[action] = value;
    }
    _reEvaluateModule(mod, action);
  }

  /// `oe`: one action column of a whole module.
  void toggleModuleColumn(PermNode mod, String action, bool value) {
    if (!allowedFor(mod).contains(action)) return;
    mod.actions[action] = value;
    for (final s in mod.children) {
      if (allowedFor(mod, s).contains(action)) s.actions[action] = value;
      for (final p in s.children) {
        if (allowedFor(mod, s, p).contains(action)) p.actions[action] = value;
      }
    }
  }

  // ─── Tri-state summaries ─────────────────────────────────────────────────

  static Tri _tri(int checked, int total) =>
      checked == 0 ? Tri.off : (checked == total ? Tri.on : Tri.partial);

  /// `F`: a submodule's action toggle.
  static Tri submoduleActionState(PermNode sub, String action) {
    if (sub.children.isEmpty) return sub.can(action) ? Tri.on : Tri.off;
    return _tri(sub.children.where((p) => p.can(action)).length, sub.children.length);
  }

  /// `ce`: a module header's action toggle, over the shown [subs].
  static Tri moduleActionState(PermNode mod, List<PermNode> subs, String action) {
    var total = 0;
    var checked = 0;
    for (final s in subs) {
      if (s.children.isEmpty) {
        if (!allowedFor(mod, s).contains(action)) continue;
        total++;
        if (s.can(action)) checked++;
      } else {
        for (final p in s.children) {
          if (!allowedFor(mod, s, p).contains(action)) continue;
          total++;
          if (p.can(action)) checked++;
        }
      }
    }
    if (total == 0) return mod.can(action) ? Tri.on : Tri.off;
    return _tri(checked, total);
  }

  /// `de`: granted / total leaf actions, modules with access and coverage %,
  /// in the designation's scope.
  ({int granted, int total, int activeModules, int totalModules, int percent}) stats(
    String designation, {
    bool system = false,
  }) {
    final list = scoped(designation == webSuperAdminDesignation ? '' : designation, system: system);
    var granted = 0;
    var total = 0;
    var active = 0;
    for (final (m, subs) in list) {
      if (hasAccess(m, subs)) active++;
      for (final s in subs) {
        if (s.children.isEmpty) {
          for (final a in allowedFor(m, s)) {
            total++;
            if (s.can(a)) granted++;
          }
        }
        for (final p in s.children) {
          for (final a in allowedFor(m, s, p)) {
            total++;
            if (p.can(a)) granted++;
          }
        }
      }
    }
    return (
      granted: granted,
      total: total,
      activeModules: active,
      totalModules: list.length,
      percent: total > 0 ? (granted / total * 100).round() : 0,
    );
  }

  // ─── Payload ─────────────────────────────────────────────────────────────

  static Json _node(PermNode n, String idKey) => {
    idKey: n.key,
    'name': n.name,
    if (n.readOnly) 'isReadOnly': true,
    if (n.allowed != null) 'allowedActions': [...n.allowed!],
    'actions': {for (final a in permissionActions) a: n.can(a)},
  };

  /// Permissions to save: the tree, limited to the modules / submodules
  /// [designation] may hold (every module for system roles and SuperAdmin).
  List<Json> toPayload(String designation, {bool system = false}) {
    final list = scoped(designation == webSuperAdminDesignation ? '' : designation, system: system);
    return [
      for (final (m, subs) in list)
        {
          ..._node(m, 'module'),
          'submodules': [
            for (final s in subs)
              {
                ..._node(s, 'key'),
                'pages': [for (final p in s.children) _node(p, 'key')],
              },
          ],
        },
    ];
  }
}
