import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_records_widgets.dart' show CrmKpi;
import '../widgets/chart_kit.dart';
import '../widgets/date_preset_filter.dart';
import '../widgets/staff_widgets.dart';
import 'users_models.dart';
import 'users_repository.dart';

// User & Role Management Dashboard — the web's `cG`
// (/admin/erp/user-roles/dashboard, and "User Management" in the dashboard
// picker). Users and roles created / updated in the picked date range
// (default Today), four KPI cards, three charts, the first six accounts and
// two shortcut cards.

const _navy = Color(0xFF163B8A);
const _orange = Color(0xFFEA580C);

/// Bar colours of the Role Distribution chart (`sG`).
const _roleBarColors = [_navy, _orange, Color(0xFFF59E0B), Color(0xFF2563EB), Color(0xFF0284C7)];

final _superAdminRole = RegExp(r'^super\s*admin$', caseSensitive: false);

/// Role name of a user as the web reads `role` here: the role object's name,
/// else the role string (no `roleName` fallback).
String _roleNameOf(StaffUser u) {
  final role = u.raw['role'];
  if (role is Map) return str(asJson(role), const ['name']);
  return role is String ? role : '';
}

/// The figures of the dashboard, for the users and roles in the date range.
class UsersDashboardStats {
  UsersDashboardStats({
    required List<StaffUser> allUsers,
    required List<RoleRecord> allRoles,
    required bool Function(DateTime? at) inRange,
  }) : users = allUsers.where((u) {
         final role = u.raw['role'] is Map || u.raw['role'] is String ? _roleNameOf(u) : str(u.raw, const ['roleName']);
         return role.toLowerCase() != 'customer' && inRange(u.createdAt ?? u.updatedAt);
       }).toList(),
       roles = allRoles.where((r) {
         final at = dateOrNull(r.raw, const ['createdAt']) ?? dateOrNull(r.raw, const ['updatedAt']);
         return !RegExp(r'^customer$', caseSensitive: false).hasMatch(r.name) && inRange(at);
       }).toList();

  final List<StaffUser> users;
  final List<RoleRecord> roles;

  int get total => users.length;
  int get active => users.where((u) => u.isActive).length;
  int get inactive => total - active;
  int get roleCount => roles.length;
  int get systemRoles => roles.where((r) => _superAdminRole.hasMatch(r.name)).length;
  int get customRoles => roleCount - systemRoles;

  /// Role Distribution: users holding each role, by id or by name.
  List<(String, int)> get roleDistribution => [
    for (final r in roles)
      (
        r.name,
        users.where((u) {
          final name = _roleNameOf(u);
          return u.roleId == r.id || (name.isNotEmpty && name.toLowerCase() == r.name.toLowerCase());
        }).length,
      ),
  ];

  /// Role Permissions & Users: permission entries and users (by role name).
  List<(String, int, int)> get rolePermissions => [
    for (final r in roles)
      (
        r.name,
        r.permissions.length,
        users.where((u) => _roleNameOf(u).toLowerCase() == r.name.toLowerCase()).length,
      ),
  ];

  /// Role column of Admin User Accounts.
  String roleLabel(StaffUser u) {
    final role = u.raw['role'];
    var name = '';
    if (role is Map && str(asJson(role), const ['name']).isNotEmpty) {
      name = str(asJson(role), const ['name']);
    } else if (role is String && role.isNotEmpty) {
      RoleRecord? byId;
      RoleRecord? byName;
      for (final r in roles) {
        if (r.id == role) byId ??= r;
        if (r.name.toLowerCase() == role.toLowerCase()) byName ??= r;
      }
      name = byId?.name ?? byName?.name ?? role;
    } else {
      name = str(u.raw, const ['roleName']);
    }
    return name.isEmpty ? 'Staff' : name;
  }
}

class UsersDashboardScreen extends StatefulWidget {
  const UsersDashboardScreen({super.key});

  static const title = 'User & Role Management Dashboard';

  @override
  State<UsersDashboardScreen> createState() => _UsersDashboardScreenState();
}

class _UsersDashboardScreenState extends State<UsersDashboardScreen> {
  late final UsersRepository _repo = UsersRepository.of(context);
  DatePresetValue _range = DatePresetValue.today;
  List<StaffUser>? _users;
  List<RoleRecord>? _roles;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _error = null);
    // Each list loads on its own, as the two web queries do.
    await Future.wait([
      _repo
          .users(managed: false)
          .then((v) {
            if (mounted) setState(() => _users = v);
          })
          .catchError((Object e) {
            if (mounted) setState(() => _error ??= e);
          }),
      _repo
          .roles()
          .then((v) {
            if (mounted) setState(() => _roles = v);
          })
          .catchError((Object e) {
            if (mounted) setState(() => _roles ??= const []);
          }),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: UserRoleKeys.module,
      title: UsersDashboardScreen.title,
      child: Scaffold(
        appBar: EmbeddedDashboard.of(context)
            ? null
            : AppBar(title: const LiveTitle(Text(UsersDashboardScreen.title)), flexibleSpace: const AppBarSkyline()),
        body: _users == null && _error != null
            ? MessageView.error(_error!, onRetry: _load)
            : RefreshIndicator(onRefresh: _load, child: _body(context)),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final c = context.panel;
    final stats = UsersDashboardStats(
      allUsers: _users ?? const [],
      allRoles: _roles ?? const [],
      inRange: _range.contains,
    );
    final usersLoading = _users == null;
    final rolesLoading = _roles == null;
    void openUsers() => context.push('/staff/users');
    void openRoles() => context.push('/staff/users?tab=roles');
    Widget pair(Widget a, Widget b) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: a),
        const SizedBox(width: 10),
        Expanded(child: b),
      ],
    );
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
      children: [
        Text(
          'Overview of system administrators, security roles, access permissions and active logins.',
          style: AppFonts.panel(size: 12, height: 1.4, color: c.textMuted),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: _orange,
            minimumSize: const Size.fromHeight(44),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: openUsers,
          icon: const Icon(Icons.groups_outlined),
          label: const Text('Manage Users & Roles'),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: DatePresetButton(value: _range, onChanged: (v) => setState(() => _range = v)),
        ),
        const SizedBox(height: 12),
        pair(
          CrmKpi(
            label: 'Total Admin Users',
            value: usersLoading ? '—' : '${stats.total}',
            caption: '${stats.active} active',
            icon: Icons.groups_outlined,
            color: _navy,
            onTap: openUsers,
          ),
          CrmKpi(
            label: 'Active Users',
            value: usersLoading ? '—' : '${stats.active}',
            caption: '+12% · Operational',
            icon: Icons.check_circle_outline_rounded,
            color: c.success,
            onTap: openUsers,
          ),
        ),
        const SizedBox(height: 10),
        pair(
          CrmKpi(
            label: 'Total Security Roles',
            value: rolesLoading ? '—' : '${stats.roleCount}',
            caption: '${stats.customRoles} custom · ${stats.systemRoles} system',
            icon: Icons.verified_user_outlined,
            color: _orange,
            onTap: openRoles,
          ),
          CrmKpi(
            label: 'System Modules',
            value: '10',
            caption: 'Protected · Enterprise permissions & RBAC',
            icon: Icons.lock_outline_rounded,
            color: const Color(0xFF7C3AED),
            onTap: openRoles,
          ),
        ),
        const SizedBox(height: 12),
        _ChartCard(
          title: 'User Status Distribution',
          subtitle: 'Active vs Inactive users',
          badge: '${stats.active} Active',
          badgeColor: _navy,
          child: _StatusDonut(active: stats.active, inactive: stats.inactive),
        ),
        const SizedBox(height: 12),
        _ChartCard(
          title: 'Role Distribution',
          subtitle: 'Users per role',
          badge: '${stats.roleCount} Roles',
          badgeColor: _orange,
          child: _RoleBars(stats.roleDistribution),
        ),
        const SizedBox(height: 12),
        _ChartCard(
          title: 'Role Permissions & Users',
          subtitle: 'Module access permissions per role',
          child: _PermissionBars(stats.rolePermissions),
        ),
        const SizedBox(height: 12),
        _AccountsCard(stats: stats, loading: usersLoading, onViewAll: openUsers),
        const SizedBox(height: 12),
        _ShortcutCard(
          icon: Icons.person_add_alt_1_outlined,
          color: _orange,
          title: 'Add New User',
          subtitle: 'Create user login and assign role permissions',
          onTap: openUsers,
        ),
        const SizedBox(height: 10),
        _ShortcutCard(
          icon: Icons.verified_user_outlined,
          color: _navy,
          title: 'Define Custom Role',
          subtitle: 'Set custom access restrictions per ERP module',
          onTap: () => context.push('/staff/users/roles/new'),
        ),
      ],
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.title,
    required this.subtitle,
    required this.child,
    this.badge,
    this.badgeColor,
  });

  final String title;
  final String subtitle;
  final String? badge;
  final Color? badgeColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
                    Text(subtitle, style: AppFonts.panel(size: 11, color: c.textMuted)),
                  ],
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: badgeColor, borderRadius: BorderRadius.circular(99)),
                  child: Text(
                    badge!,
                    style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: Colors.white),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

/// Active / Inactive donut with the web's "name: value" labels and each
/// share. Tapping or hovering a slice, or tapping its legend row, lifts it and
/// shows its count, name and share in the middle (the web's hover tooltip).
class _StatusDonut extends StatefulWidget {
  const _StatusDonut({required this.active, required this.inactive});
  final int active;
  final int inactive;

  @override
  State<_StatusDonut> createState() => _StatusDonutState();
}

class _StatusDonutState extends State<_StatusDonut> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final slices = [('Active', widget.active, _navy), ('Inactive', widget.inactive, _orange)];
    final total = widget.active + widget.inactive;
    return Row(
      children: [
        SizedBox(
          width: 130,
          height: 130,
          child: InteractiveDonut(
            size: 130,
            thickness: 24,
            slices: [for (final (name, value, color) in slices) ChartSlice(name, value, color)],
            track: c.bgMuted,
            selected: _picked,
            onSelected: (i) => setState(() => _picked = i),
          ),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, (name, value, color)) in slices.indexed)
                InkWell(
                  onTap: value > 0 ? () => setState(() => _picked = i) : null,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$name: $value',
                            style: AppFonts.panel(
                              size: 12.5,
                              weight: _picked == i ? FontWeight.w700 : FontWeight.w400,
                              color: _picked == i ? c.textPrimary : c.textSecondary,
                            ),
                          ),
                        ),
                        if (total > 0)
                          Text(
                            '${(value / total * 100).round()}%',
                            style: AppFonts.panel(size: 11.5, color: c.textMuted),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Users per role as horizontal bars, coloured in turn.
class _RoleBars extends StatelessWidget {
  const _RoleBars(this.rows);
  final List<(String, int)> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text('No data', textAlign: TextAlign.center, style: AppFonts.panel(size: 12, color: c.textMuted)),
      );
    }
    final max = rows.fold<int>(0, (m, e) => math.max(m, e.$2));
    return Column(
      children: [
        for (var i = 0; i < rows.length; i++)
          // The web's bar tooltip: the role over "N Users".
          ChartTip(
            title: rows[i].$1,
            rows: [ChartTipRow('${rows[i].$2}', name: 'Users', color: _roleBarColors[i % _roleBarColors.length])],
            child: _Bar(
              label: rows[i].$1,
              value: rows[i].$2,
              max: max,
              color: _roleBarColors[i % _roleBarColors.length],
            ),
          ),
      ],
    );
  }
}

/// Permissions and Users per role: the web's grouped columns, Permissions
/// (#ea580c) and Users (#163b8a), on one count axis (the web gives each its
/// own axis, but both are counts), the role names slanted under them as on
/// the web's phone layout, a legend, and a tooltip with the role over both
/// counts.
class _PermissionBars extends StatelessWidget {
  const _PermissionBars(this.rows);
  final List<(String, int, int)> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text('No data', textAlign: TextAlign.center, style: AppFonts.panel(size: 12, color: c.textMuted)),
      );
    }
    return CartesianChart(
      height: 260,
      labels: [for (final r in rows) r.$1],
      series: [
        ChartSeries('Permissions', [for (final r in rows) r.$2], _orange),
        ChartSeries('Users', [for (final r in rows) r.$3], _navy),
      ],
      labelAngle: -25,
    );
  }
}

/// A thin bar with its value at the end.
class _Track extends StatelessWidget {
  const _Track({required this.value, required this.max, required this.color});
  final int value;
  final int max;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final fraction = max == 0 ? 0.0 : value / max;
    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (_, box) => Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: value == 0 ? 2 : (box.maxWidth * fraction).clamp(4, box.maxWidth),
                height: 8,
                decoration: BoxDecoration(
                  color: value == 0 ? c.border : color,
                  borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 34,
          child: Text(
            '$value',
            textAlign: TextAlign.right,
            style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textPrimary),
          ),
        ),
      ],
    );
  }
}

/// One labelled horizontal bar.
class _Bar extends StatelessWidget {
  const _Bar({required this.label, required this.value, required this.max, required this.color});
  final String label;
  final int value;
  final int max;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
          ),
          const SizedBox(height: 4),
          _Track(value: value, max: max, color: color),
        ],
      ),
    );
  }
}

/// Admin User Accounts: the first six users in range with their role and
/// status.
class _AccountsCard extends StatelessWidget {
  const _AccountsCard({required this.stats, required this.loading, required this.onViewAll});
  final UsersDashboardStats stats;
  final bool loading;
  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final rows = stats.users.take(6).toList();
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Admin User Accounts',
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(
                      'Active admin credentials and their designated roles',
                      style: AppFonts.panel(size: 11, color: c.textSubtle),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: onViewAll,
                style: TextButton.styleFrom(foregroundColor: _orange, visualDensity: VisualDensity.compact),
                child: const Text('View Full ›'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (loading)
            const Padding(padding: EdgeInsets.symmetric(vertical: 20), child: LoadingView())
          else if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text('No data', textAlign: TextAlign.center, style: AppFonts.panel(size: 12, color: c.textMuted)),
            )
          else
            for (final u in rows) ...[
              Divider(height: 1, color: c.borderSubtle),
              _AccountRow(user: u, role: stats.roleLabel(u)),
            ],
        ],
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({required this.user, required this.role});
  final StaffUser user;
  final String role;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final roleColor = _superAdminRole.hasMatch(role)
        ? const Color(0xFF8B5CF6)
        : RegExp('admin', caseSensitive: false).hasMatch(role)
        ? _orange
        : RegExp('customer', caseSensitive: false).hasMatch(role)
        ? _navy
        : const Color(0xFF0284C7);
    final email = str(user.raw, const ['email', 'username']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  str(user.raw, const ['fullName', 'name', 'username'], 'User'),
                  style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                ),
                if (email.isNotEmpty)
                  Text(
                    email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 11.5, color: c.textMuted),
                  ),
                const SizedBox(height: 4),
                Pill(role, color: roleColor, dense: true),
              ],
            ),
          ),
          Pill(user.isActive ? 'Active' : 'Inactive', color: user.isActive ? c.success : c.danger, dense: true),
        ],
      ),
    );
  }
}

class _ShortcutCard extends StatelessWidget {
  const _ShortcutCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: c.isDark ? 0.18 : 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 19, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary)),
                const SizedBox(height: 2),
                Text(subtitle, style: AppFonts.panel(size: 11.5, height: 1.3, color: c.textMuted)),
              ],
            ),
          ),
          Icon(Icons.arrow_forward_rounded, size: 16, color: c.textSubtle),
        ],
      ),
    );
  }
}
