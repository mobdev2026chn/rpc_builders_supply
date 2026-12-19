import 'package:flutter/material.dart';

import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import 'designation_scope.dart';
import 'role_permissions.dart';

// Light wrappers over the User / Role / ActivityLog documents returned by
// /users, /roles and /activity-logs, read the way the live web page does.

final _objectId = RegExp(r'^[0-9a-fA-F]{24}$');

/// "Super Admin" / "super_admin" / "SuperAdministrator" → true.
bool isSuperAdminName(String raw) {
  final clean = raw.toLowerCase().replaceAll(RegExp(r'[\s_-]'), '');
  return clean == 'superadmin' || clean == 'superadministrator';
}

/// Module / submodule / page keys the web checks on this page.
class UserRoleKeys {
  UserRoleKeys._();
  static const module = 'user-role-management';
  static const manage = 'user-roles-manage';
  static const dashboard = 'user-roles-dashboard';
  static const usersTab = 'users-tab';
  static const rolesTab = 'roles-tab';
}

/// A staff login (User Management never lists customers).
class StaffUser {
  StaffUser(this.raw);

  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get fullName => str(raw, const ['fullName', 'name', 'email'], 'User');

  /// Name column of the users table: `fullName || 'Unnamed User'`.
  String get displayName => str(raw, const ['fullName'], 'Unnamed User');
  String get email => str(raw, const ['email']);
  String get phone => str(raw, const ['phone']);
  String get location => str(raw, const ['location']);
  String get employeeId => str(raw, const ['employeeId']);
  bool get isActive => raw['isActive'] != false;
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
  DateTime? get updatedAt => dateOrNull(raw, const ['updatedAt']);

  Json get roleJson => raw['role'] is Map ? asJson(raw['role']) : const {};

  String get roleId {
    final role = raw['role'];
    if (role is Map) return idOf(role);
    return role is String ? role : '';
  }

  /// Role name (`at`): role object name, a bare role id resolved against
  /// [roles] (else the string itself), then `roleName`, else "Unassigned".
  String roleName([List<RoleRecord> roles = const []]) {
    final fromRole = str(roleJson, const ['name']);
    if (fromRole.isNotEmpty) return fromRole;
    final role = raw['role'];
    if (role is String && role.isNotEmpty) {
      for (final r in roles) {
        if (r.id == role) return r.name;
      }
      return role;
    }
    return str(raw, const ['roleName'], 'Unassigned');
  }

  /// `designation || role.designation`.
  String get designation {
    final own = str(raw, const ['designation']);
    return own.isNotEmpty ? own : str(roleJson, const ['designation']);
  }

  /// `rt`: the role (object name, string or `roleName`) is SuperAdmin, or
  /// the role is the system role.
  bool get isSuperAdmin {
    final role = raw['role'];
    final rawName = role is Map
        ? str(asJson(role), const ['name'])
        : role is String
        ? role
        : str(raw, const ['roleName']);
    return isSuperAdminName(rawName) || roleJson['isSystem'] == true;
  }

  bool get isCustomer {
    final role = raw['role'];
    final name = role is Map
        ? str(asJson(role), const ['name'])
        : (role is String ? role : str(raw, const ['roleName']));
    return name.toLowerCase().trim() == 'customer';
  }

  String get userType {
    final t = str(raw, const ['userType']);
    if (t.isNotEmpty) return t;
    if (vendorRef.isNotEmpty || designation == 'Vendor') return 'vendor';
    if (agentRef.isNotEmpty || designation == 'Agent') return 'agent';
    return 'custom';
  }

  Json get vendorJson => raw['vendorId'] is Map ? asJson(raw['vendorId']) : const {};
  Json get agentJson => raw['agentId'] is Map ? asJson(raw['agentId']) : const {};
  String get vendorRef => idOf(raw['vendorId']);
  String get agentRef => idOf(raw['agentId']);

  bool get _vendorLogin =>
      str(raw, const ['userType']) == 'vendor' || vendorRef.isNotEmpty || str(raw, const ['designation']) == 'Vendor';
  bool get _agentLogin =>
      str(raw, const ['userType']) == 'agent' || agentRef.isNotEmpty || str(raw, const ['designation']) == 'Agent';

  /// ID shown in the Emp ID column (`$$`): staff → Employee ID, vendor login →
  /// Vendor ID, agent login → Agent ID.
  ({String id, String kind}) get refId {
    final name = str(roleJson, const ['name']).isNotEmpty
        ? str(roleJson, const ['name'])
        : str(raw, const ['roleName']);
    if (isSuperAdminName(name) || str(raw, const ['designation']) == 'SuperAdmin') {
      return (id: employeeId, kind: 'super');
    }
    if (_vendorLogin) return (id: str(vendorJson, const ['vendorCode']), kind: 'vendor');
    if (_agentLogin) return (id: str(agentJson, const ['agentId']), kind: 'agent');
    return (id: employeeId, kind: 'emp');
  }

  /// Label for [refId] shown on the user detail screen.
  String get refLabel => switch (refId.kind) {
    'vendor' => 'Vendor ID',
    'agent' => 'Agent ID',
    _ => 'Employee ID',
  };

  /// User Type column: Super Admin / Vendor / Agent / Staff.
  String get userTypeLabel {
    if (refId.kind == 'super' || isSuperAdmin) return 'Super Admin';
    if (_vendorLogin) return 'Vendor';
    if (_agentLogin) return 'Agent';
    return 'Staff';
  }

  /// Designation column: "SuperAdmin" for super admins, else
  /// `designation || role.designation || '—'`.
  String get designationLabel {
    if (isSuperAdmin) return webSuperAdminDesignation;
    return designation.isEmpty ? '—' : designation;
  }

  /// True when the user's own "Assign To" field has a value (`Qe`).
  bool get hasAssignee {
    final a = raw['assignedTo'];
    if (a == null) return false;
    if (a is Map) return idOf(a).isNotEmpty || str(asJson(a), const ['fullName']).isNotEmpty;
    final s = a.toString().trim();
    return s.isNotEmpty && s != 'null' && s != 'undefined';
  }

  /// Name of the "Assign To" user (`ot`).
  String assigneeName(List<StaffUser> all) {
    final a = raw['assignedTo'];
    if (a == null) return '';
    if (a is Map) {
      final name = str(asJson(a), const ['fullName', 'name', 'email']);
      if (name.isNotEmpty) return name;
    }
    final rawId = idOf(a).trim();
    if (rawId.isEmpty) return '';
    for (final u in all) {
      if (u.id == rawId) return str(u.raw, const ['fullName', 'name', 'email']);
    }
    if (a is String && !_objectId.hasMatch(rawId)) return rawId;
    return '';
  }

  List<String> get otherAccessIds =>
      (raw['otherAccessUsers'] is List ? raw['otherAccessUsers'] as List : const [])
          .map(idOf)
          .where((id) => id.isNotEmpty)
          .toList();

  /// Populated "Other Access" users (`{fullName, email, designation}`).
  List<Json> get otherAccessUsers => asJsonList(raw['otherAccessUsers']);

  /// Users search: `fullName || name`, email, phone and the Emp / Vendor / Agent ID.
  bool matches(String query) {
    final q = query.toLowerCase().trim();
    if (q.isEmpty) return true;
    return [str(raw, const ['fullName', 'name']), email, phone, refId.id].any((v) => v.toLowerCase().contains(q));
  }
}

class RoleRecord {
  RoleRecord(this.raw);

  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get name => str(raw, const ['name'], 'Role');
  String get designation => str(raw, const ['designation']);
  String get description => str(raw, const ['description']);
  bool get isActive => raw['isActive'] != false;

  /// `it`: named SuperAdmin or flagged as the system role.
  bool get isSystem => isSuperAdminName(str(raw, const ['name'])) || raw['isSystem'] == true;
  int get userCount => numOr(raw, const ['userCount']).toInt();
  List<Json> get permissions => asJsonList(raw['permissions']);
  int get grantedModuleCount =>
      PermissionMatrix.fromSaved(permissions).modules.where((m) => PermissionMatrix.hasAccess(m)).length;
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
  DateTime? get updatedAt => dateOrNull(raw, const ['updatedAt', 'createdAt']);

  /// Designation column: "SuperAdmin" for system roles, else
  /// `designation || 'Unassigned'`.
  String get designationLabel =>
      isSystem ? webSuperAdminDesignation : (designation.isEmpty ? 'Unassigned' : designation);
}

/// One row of GET /activity-logs.
class ActivityLog {
  ActivityLog(this.raw);

  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get action => str(raw, const ['action'], 'other');
  String get module => str(raw, const ['module']);
  String get description => str(raw, const ['description']);
  String get userId => idOf(raw['user']);
  String get userName => str(raw, const ['userName']);
  String get userEmail => str(raw, const ['userEmail']);
  String get userRole => str(raw, const ['userRole']);
  String get designation => str(raw, const ['designation']);
  String get entityName => str(raw, const ['entityName']);
  bool get success => raw['success'] != false;
  String get errorMessage => str(raw, const ['errorMessage']);
  String get userAgent => str(raw, const ['userAgent']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);

  /// "Chrome on Windows" (the web's `V$`).
  String get device {
    final ua = userAgent;
    if (ua.isEmpty) return '—';
    final browser = ua.contains('Edg/')
        ? 'Edge'
        : ua.contains('OPR/')
        ? 'Opera'
        : ua.contains('Chrome/')
        ? 'Chrome'
        : ua.contains('Firefox/')
        ? 'Firefox'
        : ua.contains('Safari/')
        ? 'Safari'
        : 'Browser';
    final os = ua.contains('Windows')
        ? 'Windows'
        : ua.contains('Android')
        ? 'Android'
        : RegExp('iPhone|iPad').hasMatch(ua)
        ? 'iOS'
        : ua.contains('Mac OS X')
        ? 'macOS'
        : ua.contains('Linux')
        ? 'Linux'
        : '';
    return os.isEmpty ? browser : '$browser on $os';
  }
}

class ActivityPage {
  ActivityPage({
    required this.logs,
    required this.page,
    required this.totalPages,
    required this.total,
    required this.stats,
    required this.modules,
    required this.actions,
  });

  factory ActivityPage.fromJson(dynamic response) {
    final json = asJson(response);
    final pagination = asJson(json['pagination']);
    final filters = asJson(json['filters']);
    List<String> strings(dynamic v) =>
        v is List ? v.map((e) => '$e').where((e) => e.isNotEmpty).toList() : const [];
    return ActivityPage(
      logs: listFrom(json, const ['logs']).map(ActivityLog.new).toList(),
      page: numOr(pagination, const ['page'], 1).toInt(),
      totalPages: numOr(pagination, const ['totalPages'], 1).toInt(),
      total: numOr(pagination, const ['total']).toInt(),
      stats: asJson(json['stats']),
      modules: strings(filters['modules']),
      actions: strings(filters['actions']),
    );
  }

  final List<ActivityLog> logs;
  final int page;
  final int totalPages;
  final int total;
  final Json stats;
  final List<String> modules;
  final List<String> actions;

  int stat(String key) => numOr(stats, [key]).toInt();
}

/// Labels / tones of the activity actions (the web's `B$`).
class ActivityActions {
  ActivityActions._();

  static const all = [
    'login',
    'logout',
    'create',
    'update',
    'delete',
    'status_change',
    'assign',
    'approve',
    'reject',
    'import',
    'export',
    'upload',
    'password_change',
    'other',
  ];

  static String label(String action) => switch (action) {
    'login' => 'Login',
    'logout' => 'Logout',
    'create' => 'Create',
    'update' => 'Update',
    'delete' => 'Delete',
    'status_change' => 'Status Change',
    'assign' => 'Assign',
    'approve' => 'Approve',
    'reject' => 'Reject',
    'import' => 'Import',
    'export' => 'Export',
    'upload' => 'Upload',
    'password_change' => 'Password Change',
    'other' => 'Other',
    _ => action,
  };

  static Tone tone(String action) => switch (action) {
    'login' || 'approve' => Tone.emerald,
    'create' => Tone.blue,
    'update' || 'reject' => Tone.orange,
    'delete' => Tone.rose,
    'status_change' => Tone.amber,
    'assign' => Tone.cyan,
    'import' || 'export' => Tone.indigo,
    'upload' || 'password_change' => Tone.purple,
    _ => Tone.slate,
  };

  static IconData icon(String action) => switch (action) {
    'login' => Icons.login_rounded,
    'logout' => Icons.logout_rounded,
    'create' => Icons.add_circle_outline_rounded,
    'update' => Icons.edit_outlined,
    'delete' => Icons.delete_outline_rounded,
    'status_change' => Icons.swap_horiz_rounded,
    'assign' => Icons.switch_account_outlined,
    'approve' => Icons.check_circle_outline_rounded,
    'reject' => Icons.cancel_outlined,
    'import' => Icons.download_rounded,
    'export' => Icons.upload_rounded,
    'upload' => Icons.cloud_upload_outlined,
    'password_change' => Icons.key_outlined,
    _ => Icons.bolt_rounded,
  };
}

/// Fixed designations (`FIXED_DESIGNATIONS`) and the designation card colours /
/// descriptions of the web page (`Q$`; anything else uses its "Other" entry).
class Designations {
  Designations._();

  static const fixed = webFixedDesignations;

  /// Colour of a designation tag (`DESIGNATION_COLORS`).
  static Color tagColor(String designation) => webDesignationColor(designation);

  static Color color(String designation) => switch (designation) {
    'Sales and Purchase' => const Color(0xFFEA580C),
    'Agent' => const Color(0xFF0284C7),
    'Vendor' => const Color(0xFF7C3AED),
    'Dispatch' => const Color(0xFF0891B2),
    'Accounts' => const Color(0xFF059669),
    'Lab' => const Color(0xFFDC2626),
    'Website' => const Color(0xFF4F46E5),
    'Reports' => const Color(0xFF0284C7),
    'Planning' => const Color(0xFF9333EA),
    'HR' => const Color(0xFFEC4899),
    'SuperAdmin' => const Color(0xFFDB2777),
    _ => const Color(0xFF64748B),
  };

  static String description(String designation) => switch (designation) {
    'Sales and Purchase' => 'Procurement, vendor quotes & sales orders',
    'Agent' => 'Agent directory, customer referrals & CRM sales',
    'Vendor' => 'Supplier directory & vendor interactions',
    'Dispatch' => 'Shipment scheduling, logistics & delivery',
    'Accounts' => 'Billing, invoicing, payments & ledgers',
    'Lab' => 'Quality assurance, mix tests & reports',
    'Website' => 'CMS, blogs, gallery & website settings',
    'Reports' => 'Operational analytics & export reports',
    'Planning' => 'Production forecast & resource planning',
    'HR' => 'Staff directory, payroll & attendance',
    'SuperAdmin' => 'Root access & core system administration',
    _ => 'Uncategorized or custom staff accounts',
  };
}
