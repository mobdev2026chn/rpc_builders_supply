import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'activity_log_view.dart';
import 'user_hierarchy_tab.dart';
import 'users_export.dart';
import 'users_models.dart';
import 'users_repository.dart';
import 'users_widgets.dart';

// "Manage Roles & Users" — the web's User & Role Management page (`e1`,
// /admin/erp/user-roles/{users,roles,hierarchy,activity}): the Staff Users,
// Roles & Permissions, User Hierarchy and Activity Logs tabs, each with the web's
// KPI cards, filters, Table / Cards / Tree views and row actions.

/// Users KPI cards (`st`).
({int total, int active, int suspended, int superAdmins}) staffUserStats(List<StaffUser> users) {
  final active = users.where((u) => u.isActive).length;
  return (
    total: users.length,
    active: active,
    suspended: users.length - active,
    superAdmins: users.where((u) => u.isSuperAdmin).length,
  );
}

/// Roles KPI cards (`ct`).
({int total, int active, int inactive, int system}) roleStats(List<RoleRecord> roles) {
  final active = roles.where((r) => r.isActive).length;
  return (
    total: roles.length,
    active: active,
    inactive: roles.length - active,
    system: roles.where((r) => r.isSystem).length,
  );
}

/// Filters of the Staff Users tab (`lt`): search, designations, roles and
/// statuses (`ACTIVE` / `INACTIVE`).
List<StaffUser> filterStaffUsers(
  List<StaffUser> users, {
  required List<RoleRecord> roles,
  String search = '',
  Set<String> designations = const {},
  Set<String> roleIds = const {},
  Set<String> statuses = const {},
}) {
  final q = search.toLowerCase().trim();
  return users.where((u) {
    if (!u.matches(q)) return false;
    if (designations.isNotEmpty && !designations.contains(u.designation)) return false;
    if (roleIds.isNotEmpty) {
      final name = u.roleName(roles).toLowerCase();
      if (!roleIds.any((id) => id == u.roleId || id.toLowerCase() == name)) return false;
    }
    if (statuses.isNotEmpty && !statuses.contains(u.isActive ? 'ACTIVE' : 'INACTIVE')) return false;
    return true;
  }).toList();
}

/// Filters of the Roles & Permissions tab (`ut`).
List<RoleRecord> filterRoles(
  List<RoleRecord> roles, {
  String search = '',
  Set<String> designations = const {},
  Set<String> statuses = const {},
}) {
  final q = search.toLowerCase().trim();
  return roles.where((r) {
    final hit = q.isEmpty || r.name.toLowerCase().contains(q) || r.description.toLowerCase().contains(q);
    if (!hit) return false;
    if (designations.isNotEmpty && !designations.contains(r.designation)) return false;
    if (statuses.isNotEmpty && !statuses.contains(r.isActive ? 'ACTIVE' : 'INACTIVE')) return false;
    return true;
  }).toList();
}

/// The designations the Cards views group by: the picked ones, else every
/// fixed designation plus SuperAdmin.
List<String> cardDesignations(Set<String> picked) =>
    picked.isNotEmpty ? picked.toList() : [...Designations.fixed, 'SuperAdmin'];

/// Members of a designation card (`dt`): super admins under "SuperAdmin",
/// everyone else under their designation.
List<StaffUser> designationMembers(List<StaffUser> users, String designation) => users
    .where((u) => designation == 'SuperAdmin' ? u.isSuperAdmin : !u.isSuperAdmin && u.designation == designation)
    .toList();

/// Roles of a designation card: system roles under "SuperAdmin".
List<RoleRecord> designationRoles(List<RoleRecord> roles, String designation) =>
    roles.where((r) => designation == 'SuperAdmin' ? r.isSystem : r.designation == designation).toList();

// antd tag colours used by the tables.
const _purple = Color(0xFF722ED1);
const _blue = Color(0xFF1677FF);
const _gold = Color(0xFFD48806);
const _cyan = Color(0xFF08979C);
const _geekblue = Color(0xFF2F54EB);
const _orange = Color(0xFFEA580C);
const _green = Color(0xFF16A34A);
const _slate = Color(0xFF94A3B8);

class UserManagementScreen extends StatelessWidget {
  const UserManagementScreen({super.key, this.initialTab});

  /// `users`, `roles`, `hierarchy` or `activity` (from `?tab=`).
  final String? initialTab;

  static const title = 'User & Role Management';

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: UserRoleKeys.module,
      title: title,
      child: _UserManagementBody(initialTab: initialTab),
    );
  }
}

class _UserManagementBody extends StatefulWidget {
  const _UserManagementBody({this.initialTab});
  final String? initialTab;

  @override
  State<_UserManagementBody> createState() => _UserManagementBodyState();
}

class _UserManagementBodyState extends State<_UserManagementBody> with TickerProviderStateMixin {
  late final UsersRepository _repo = UsersRepository.of(context);
  final _activityKey = GlobalKey<ActivityLogViewState>();

  List<StaffUser>? _users;
  List<RoleRecord>? _roles;
  Object? _usersError;
  Object? _rolesError;
  bool _loadingUsers = false;
  bool _loadingRoles = false;

  /// Stats of the Activity Logs KPI cards (GET /activity-logs?page=1&limit=1,
  /// polled every 30 s while that tab is open).
  ActivityPage? _activityStats;
  Timer? _statsPoll;

  TabController? _tabs;
  List<String> _tabKeys = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final perms = UserRolePerms.of(context, listen: false);
      if (perms.userView) _loadUsers();
      if (perms.roleView) _loadRoles();
    });
  }

  @override
  void dispose() {
    _statsPoll?.cancel();
    _tabs?.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    setState(() => _loadingUsers = true);
    try {
      final users = await _repo.users();
      if (mounted) {
        setState(() {
          _users = users;
          _usersError = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _usersError = e);
      if (_users != null) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _loadingUsers = false);
    }
  }

  Future<void> _loadRoles() async {
    setState(() => _loadingRoles = true);
    try {
      final roles = await _repo.roles();
      if (mounted) {
        setState(() {
          _roles = roles;
          _rolesError = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _rolesError = e);
      if (_roles != null) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _loadingRoles = false);
    }
  }

  Future<void> _loadActivityStats() async {
    try {
      final page = await _repo.activityLogs(page: 1, limit: 1);
      if (mounted) setState(() => _activityStats = page);
    } catch (_) {
      // The KPI cards keep their last figures.
    }
  }

  String get _currentTab => _tabKeys.isEmpty || _tabs == null ? '' : _tabKeys[_tabs!.index];

  void _onTabChanged() {
    if (_tabs == null || _tabs!.indexIsChanging) return;
    final onActivity = _currentTab == 'activity';
    if (onActivity && _statsPoll == null) {
      _loadActivityStats();
      _statsPoll = Timer.periodic(const Duration(seconds: 30), (_) => _loadActivityStats());
    } else if (!onActivity) {
      _statsPoll?.cancel();
      _statsPoll = null;
    }
    setState(() {});
  }

  /// (Re)creates the tab controller when the visible tabs change.
  void _syncTabs(List<String> keys) {
    if (keys.join(',') == _tabKeys.join(',')) return;
    final current = _tabKeys.isEmpty ? widget.initialTab : _currentTab;
    final old = _tabs;
    final index = keys.indexOf(current ?? '');
    _tabKeys = keys;
    _tabs = TabController(length: keys.length, vsync: this, initialIndex: index < 0 ? 0 : index)
      ..addListener(_onTabChanged);
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onTabChanged();
    });
  }

  Future<void> _export(bool csv) async {
    switch (_currentTab) {
      case 'users':
        await _exportUsers(csv);
      case 'roles':
        await _exportRoles(csv);
      default:
        await _activityKey.currentState?.exportLogs(csv);
    }
  }

  List<StaffUser> _filteredUsers = const [];
  List<RoleRecord> _filteredRoles = const [];

  Future<void> _exportUsers(bool csv) async {
    final rows = _filteredUsers;
    if (rows.isEmpty) {
      showSnack(context, 'No data to export');
      return;
    }
    final roles = _roles ?? const <RoleRecord>[];
    final saved = await saveTableExport<StaffUser>(
      csv: csv,
      fileBase: 'RPC_Staff_Users_${exportStamp()}',
      columns: [
        ('Name', (u) => str(u.raw, const ['fullName', 'name'])),
        ('Email', (u) => u.email),
        ('Phone', (u) => u.phone),
        ('Designation', (u) => str(u.raw, const ['designation'])),
        ('Role', (u) => u.roleName(roles)),
        ('Location', (u) => u.location),
        ('Status', (u) => u.isActive ? 'Active' : 'Suspended'),
      ],
      rows: rows,
    );
    if (saved && mounted) showSnack(context, 'Users exported as ${csv ? 'CSV' : 'Excel'}');
  }

  Future<void> _exportRoles(bool csv) async {
    final rows = _filteredRoles;
    if (rows.isEmpty) {
      showSnack(context, 'No data to export');
      return;
    }
    final saved = await saveTableExport<RoleRecord>(
      csv: csv,
      fileBase: 'RPC_Dynamic_Roles_${exportStamp()}',
      columns: [
        ('Role Name', (r) => str(r.raw, const ['name'])),
        ('Description', (r) => r.description),
        ('Designation', (r) => r.designation),
        ('Assigned Users', (r) => '${r.userCount}'),
        ('Status', (r) => r.isActive ? 'Active' : 'Inactive'),
      ],
      rows: rows,
    );
    if (saved && mounted) showSnack(context, 'Roles exported as ${csv ? 'CSV' : 'Excel'}');
  }

  /// "View Activity Log" (`qe`): the loaded user, else one built from the log.
  void _openActivity(String userId, {ActivityLog? log}) {
    if (userId.isEmpty) return;
    StaffUser? user;
    for (final u in _users ?? const <StaffUser>[]) {
      if (u.id == userId) user = u;
    }
    user ??= StaffUser({
      '_id': userId,
      'fullName': (log?.userName ?? '').isEmpty ? 'User' : log!.userName,
      'email': log?.userEmail ?? '',
      'roleName': log?.userRole ?? '',
      'designation': log?.designation ?? '',
    });
    context.push('/staff/users/$userId/activity', extra: user);
  }

  Future<void> _newUser([String? designation]) async {
    final perms = UserRolePerms.of(context, listen: false);
    if (!perms.userCreate) {
      showSnack(context, 'You do not have permission to create users.');
      return;
    }
    final query = designation == null ? '' : '?designation=${Uri.encodeComponent(designation)}';
    final created = await context.push<bool>('/staff/users/new$query');
    if (created == true) _loadUsers();
  }

  Future<void> _newRole([String? designation]) async {
    final perms = UserRolePerms.of(context, listen: false);
    if (!perms.roleCreate) {
      showSnack(context, 'You do not have permission to create roles.');
      return;
    }
    final query = designation == null ? '' : '?designation=${Uri.encodeComponent(designation)}';
    final created = await context.push<bool>('/staff/users/roles/new$query');
    if (created == true) _loadRoles();
  }

  Future<void> _userAction(UserAction action, StaffUser user, {bool fromCard = false}) async {
    if (action == UserAction.activity) {
      _openActivity(user.id);
      return;
    }
    final changed = await runUserAction(
      context,
      action,
      user,
      repo: _repo,
      perms: UserRolePerms.of(context, listen: false),
      allUsers: _users ?? const [],
      fromCard: fromCard,
    );
    if (changed && mounted) _loadUsers();
  }

  Future<void> _roleAction(RoleAction action, RoleRecord role) async {
    final perms = UserRolePerms.of(context, listen: false);
    final changed = await runRoleAction(context, action, role, repo: _repo, perms: perms);
    if (changed && mounted) _loadRoles();
  }

  @override
  Widget build(BuildContext context) {
    final perms = UserRolePerms.of(context);
    final keys = [
      if (perms.userView) 'users',
      if (perms.roleView) 'roles',
      if (perms.userView) 'hierarchy',
      if (perms.userView) 'activity',
    ];
    if (keys.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const LiveTitle(Text(UserManagementScreen.title)), flexibleSpace: const AppBarSkyline()),
        body: const MessageView(
          icon: Icons.lock_outline_rounded,
          title: 'You do not have permission to view Users or Roles.',
        ),
      );
    }
    _syncTabs(keys);
    final c = context.panel;
    final tab = _currentTab;
    final users = _users ?? const <StaffUser>[];
    final roles = _roles ?? const <RoleRecord>[];
    String label(String key) => switch (key) {
      'users' => 'Staff Users  ${users.length}',
      'roles' => 'Roles & Permissions  ${roles.length}',
      'hierarchy' => 'User Hierarchy',
      _ => 'Activity Logs',
    };
    return Scaffold(
      appBar: AppBar(
        title: const LiveTitle(Text(UserManagementScreen.title)),
        flexibleSpace: const AppBarSkyline(),
        actions: [
          if (tab == 'hierarchy')
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loadingUsers
                  ? null
                  : () {
                      _loadUsers();
                      if (perms.roleView) _loadRoles();
                    },
              icon: const Icon(Icons.refresh_rounded),
            )
          else
            ExportMenuButton(onExport: _export),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: c.action,
          indicatorColor: c.action,
          unselectedLabelColor: c.textMuted,
          tabs: [
            for (final k in keys)
              Tab(
                icon: Icon(
                  switch (k) {
                    'users' => Icons.person_outline_rounded,
                    'roles' => Icons.verified_user_outlined,
                    'hierarchy' => Icons.account_tree_outlined,
                    _ => Icons.history_rounded,
                  },
                  size: 19,
                ),
                iconMargin: EdgeInsets.zero,
                text: label(k),
              ),
          ],
        ),
      ),
      floatingActionButton: switch (tab) {
        ('users' || 'hierarchy') when perms.userCreate => FloatingActionButton.extended(
          heroTag: 'new-user',
          backgroundColor: c.action,
          foregroundColor: Colors.white,
          onPressed: _newUser,
          icon: const Icon(Icons.add_rounded),
          label: const Text('New User'),
        ),
        'roles' when perms.roleCreate => FloatingActionButton.extended(
          heroTag: 'new-role',
          backgroundColor: c.action,
          foregroundColor: Colors.white,
          onPressed: _newRole,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Create Role'),
        ),
        _ => null,
      },
      body: TabBarView(
        controller: _tabs,
        children: [
          for (final k in keys)
            switch (k) {
              'users' => _UsersTab(
                users: _users,
                roles: roles,
                error: _usersError,
                loading: _loadingUsers,
                onReload: _loadUsers,
                onFiltered: (rows) => _filteredUsers = rows,
                onAction: _userAction,
                onCardDelete: (u) => _userAction(UserAction.delete, u, fromCard: true),
                onAdd: _newUser,
              ),
              'roles' => _RolesTab(
                roles: _roles,
                users: users,
                error: _rolesError,
                loading: _loadingRoles,
                onReload: _loadRoles,
                onFiltered: (rows) => _filteredRoles = rows,
                onAction: _roleAction,
                onAdd: _newRole,
              ),
              'hierarchy' => UserHierarchyTab(
                kpis: _staffUserKpis(c, users),
                users: _users,
                roles: roles,
                error: _usersError,
                loading: _loadingUsers,
                onReload: () async {
                  await Future.wait([
                    _loadUsers(),
                    if (perms.roleView) _loadRoles(),
                  ]);
                },
              ),
              _ => _ActivityTab(
                stats: _activityStats,
                viewKey: _activityKey,
                onUserTap: (log) => _openActivity(log.userId, log: log),
              ),
            },
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Shared bits
// ═══════════════════════════════════════════════════════════════════════════

Widget _staffUserKpis(PanelColors c, List<StaffUser> users) {
  final stats = staffUserStats(users);
  return _KpiCards([
    ('Total Staff Users', '${stats.total}', 'Accounts', Icons.person_outline_rounded, _blue),
    ('Active Users', '${stats.active}', 'Enabled', Icons.check_circle_outline_rounded, _green),
    ('Suspended', '${stats.suspended}', 'Disabled', Icons.block_rounded, c.danger),
    ('SuperAdmins', '${stats.superAdmins}', 'System', Icons.verified_user_outlined, _purple),
  ]);
}

/// The four / six `rpc-kpi-card`s above a tab, two to a row.
class _KpiCards extends StatelessWidget {
  const _KpiCards(this.items);

  /// (title, value, subtitle, icon, colour).
  final List<(String, String, String, IconData, Color)> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < items.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 8),
          Row(
            children: [
              for (var j = i; j < i + 2; j++) ...[
                if (j > i) const SizedBox(width: 8),
                Expanded(
                  child: j < items.length
                      ? Reveal(
                          index: j,
                          child: UsersKpi(
                            label: items[j].$1,
                            value: items[j].$2,
                            caption: items[j].$3,
                            icon: items[j].$4,
                            color: items[j].$5,
                          ),
                        )
                      : const SizedBox(),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

/// Search box, Filters button (with count), Reset, "Showing x of y" and the
/// Table / Cards switch.
class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.hint,
    required this.searchKey,
    required this.onSearch,
    required this.filterCount,
    required this.onFilters,
    required this.canReset,
    required this.onReset,
    required this.showing,
    required this.cards,
    required this.onCards,
  });

  final String hint;
  final Key searchKey;
  final ValueChanged<String> onSearch;
  final int filterCount;
  final VoidCallback onFilters;
  final bool canReset;
  final VoidCallback onReset;
  final String showing;
  final bool cards;
  final ValueChanged<bool> onCards;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: PanelSearchField(key: searchKey, hint: hint, onChanged: onSearch)),
            const SizedBox(width: 8),
            Badge(
              isLabelVisible: filterCount > 0,
              label: Text('$filterCount'),
              backgroundColor: c.action,
              child: IconButton.filledTonal(
                tooltip: 'Filters',
                onPressed: onFilters,
                icon: const Icon(Icons.tune_rounded),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Text(showing, style: AppFonts.panel(size: 12, color: c.textMuted)),
            ),
            TextButton.icon(
              onPressed: canReset ? onReset : null,
              icon: const Icon(Icons.restart_alt_rounded, size: 17),
              label: const Text('Reset'),
            ),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: false, icon: Icon(Icons.table_rows_outlined, size: 18), tooltip: 'Table'),
                ButtonSegment(value: true, icon: Icon(Icons.grid_view_rounded, size: 18), tooltip: 'Cards'),
              ],
              selected: {cards},
              onSelectionChanged: (s) => onCards(s.first),
            ),
          ],
        ),
      ],
    );
  }
}

/// The empty state of a table (`locale.emptyText`).
class _TableEmpty extends StatelessWidget {
  const _TableEmpty({required this.icon, required this.title, required this.message});
  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Icon(icon, size: 36, color: c.textSubtle),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppFonts.panel(size: 14, weight: FontWeight.w500, color: c.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(message, textAlign: TextAlign.center, style: AppFonts.panel(size: 12, color: c.textMuted)),
        ],
      ),
    );
  }
}

/// Status switch with its "Active" / "Suspended" (or "Inactive") label.
class _StatusSwitch extends StatelessWidget {
  const _StatusSwitch({required this.active, required this.onChanged, this.inactiveLabel = 'Suspended'});
  final bool active;
  final VoidCallback? onChanged;
  final String inactiveLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Transform.scale(
          scale: 0.75,
          child: Switch(
            value: active,
            activeThumbColor: Colors.white,
            activeTrackColor: _green,
            onChanged: onChanged == null ? null : (_) => onChanged!(),
          ),
        ),
        Text(
          active ? 'Active' : inactiveLabel,
          style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: active ? _green : _slate),
        ),
      ],
    );
  }
}

/// A rounded initial box (`fullName.charAt(0)`).
class _Initial extends StatelessWidget {
  const _Initial(this.text);
  final String text;

  static const color = _orange;
  static const double size = 36;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withValues(alpha: 0.22)),
    ),
    child: Text(
      text,
      style: AppFonts.panel(size: size * 0.38, weight: FontWeight.w700, color: color),
    ),
  );
}

// ═══════════════════════════════════════════════════════════════════════════
// Staff Users tab
// ═══════════════════════════════════════════════════════════════════════════

class _UsersTab extends StatefulWidget {
  const _UsersTab({
    required this.users,
    required this.roles,
    required this.error,
    required this.loading,
    required this.onReload,
    required this.onFiltered,
    required this.onAction,
    required this.onCardDelete,
    required this.onAdd,
  });

  final List<StaffUser>? users;
  final List<RoleRecord> roles;
  final Object? error;
  final bool loading;
  final Future<void> Function() onReload;
  final ValueChanged<List<StaffUser>> onFiltered;
  final void Function(UserAction action, StaffUser user) onAction;
  final ValueChanged<StaffUser> onCardDelete;
  final void Function([String? designation]) onAdd;

  @override
  State<_UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<_UsersTab> with AutomaticKeepAliveClientMixin {
  String _search = '';
  int _searchGen = 0;
  Set<String> _designations = {};
  Set<String> _roleIds = {};
  Set<String> _statuses = {};
  bool _cards = false;
  int _page = 1;
  int _pageSize = 10;

  @override
  bool get wantKeepAlive => true;

  bool get _filtered => _search.trim().isNotEmpty || _designations.isNotEmpty || _roleIds.isNotEmpty || _statuses.isNotEmpty;

  void _reset() => setState(() {
    _search = '';
    _searchGen++;
    _designations = {};
    _roleIds = {};
    _statuses = {};
    _page = 1;
  });

  Future<void> _openFilters() async {
    final result = await showPanelSheet<(Set<String>, Set<String>, Set<String>)>(
      context,
      title: 'Filter users',
      builder: (_) => _UserFilterSheet(
        roles: widget.roles,
        designations: _designations,
        roleIds: _roleIds,
        statuses: _statuses,
      ),
    );
    if (result == null) return;
    setState(() {
      _designations = result.$1;
      _roleIds = result.$2;
      _statuses = result.$3;
      _page = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final users = widget.users;
    if (users == null) {
      return widget.error != null ? MessageView.error(widget.error!, onRetry: widget.onReload) : const LoadingView();
    }
    final perms = UserRolePerms.of(context);
    final list = filterStaffUsers(
      users,
      roles: widget.roles,
      search: _search,
      designations: _designations,
      roleIds: _roleIds,
      statuses: _statuses,
    );
    widget.onFiltered(list);
    final pages = list.isEmpty ? 1 : (list.length + _pageSize - 1) ~/ _pageSize;
    final page = _page.clamp(1, pages);
    final shown = list.skip((page - 1) * _pageSize).take(_pageSize).toList();
    final c = context.panel;
    return RefreshIndicator(
      onRefresh: widget.onReload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
        children: [
          _staffUserKpis(c, users),
          const SizedBox(height: 12),
          _Toolbar(
            hint: 'Search users by name, email, or phone...',
            searchKey: ValueKey('user-search-$_searchGen'),
            onSearch: (v) => setState(() {
              _search = v;
              _page = 1;
            }),
            filterCount: _designations.length + _roleIds.length + _statuses.length,
            onFilters: _openFilters,
            canReset: _filtered,
            onReset: _reset,
            showing: 'Showing ${list.length} of ${users.length}',
            cards: _cards,
            onCards: (v) => setState(() => _cards = v),
          ),
          if (widget.loading) const LinearProgressIndicator(minHeight: 2),
          const SizedBox(height: 6),
          if (_cards)
            for (final d in cardDesignations(_designations))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _UserDesignationCard(
                  designation: d,
                  members: designationMembers(list, d),
                  roles: designationRoles(widget.roles, d),
                  allRoles: widget.roles,
                  perms: perms,
                  onAction: widget.onAction,
                  onDelete: widget.onCardDelete,
                  onAdd: () => widget.onAdd(d),
                ),
              )
          else if (list.isEmpty)
            const _TableEmpty(
              icon: Icons.person_outline_rounded,
              title: 'No users found matching your filters',
              message: 'Adjust filters above or add a new user.',
            )
          else ...[
            for (final u in shown)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _UserRow(
                  user: u,
                  roles: widget.roles,
                  rules: UserActionRules(u, perms),
                  onAction: (a) => widget.onAction(a, u),
                ),
              ),
            UsersPager(
              total: list.length,
              page: page,
              pageSize: _pageSize,
              sizes: const [10, 25, 50, 100],
              onPage: (p) => setState(() => _page = p),
              onPageSize: (s) => setState(() {
                _pageSize = s;
                _page = 1;
              }),
            ),
          ],
        ],
      ),
    );
  }
}

/// One row of the users table: Emp ID, User (You / SuperAdmin tags, email),
/// User Type, Designation, Role, Contact (phone, location), Status and the
/// actions menu. Tapping the user opens their activity log, as the web's name.
class _UserRow extends StatelessWidget {
  const _UserRow({required this.user, required this.roles, required this.rules, required this.onAction});

  final StaffUser user;
  final List<RoleRecord> roles;
  final UserActionRules rules;
  final ValueChanged<UserAction> onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final ref = user.refId;
    final isSuper = user.isSuperAdmin;
    final refColor = switch (ref.kind) {
      'super' => const Color(0xFF7C3AED),
      'emp' => _orange,
      _ => const Color(0xFF64748B),
    };
    final type = user.userTypeLabel;
    final typeColor = switch (type) {
      'Super Admin' => _gold,
      'Vendor' => _purple,
      'Agent' => _cyan,
      _ => _blue,
    };
    final designation = user.designationLabel;
    final name = str(user.raw, const ['fullName']);
    return PanelCard(
      onTap: () => onAction(UserAction.activity),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Initial(name.isEmpty ? 'U' : name[0].toUpperCase()),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          user.displayName,
                          style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                        ),
                        if (rules.isSelf) const Pill('You', color: _blue, dense: true),
                        if (isSuper) const Pill('SuperAdmin', color: _purple, dense: true),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      user.email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 11.5, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              UserActionsMenu(rules: rules, onSelected: onAction),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (ref.id.isEmpty)
                  Text('—', style: AppFonts.panel(size: 12.5, color: _slate))
                else
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: ref.id,
                          style: AppFonts.mono(size: 12.5, weight: FontWeight.w700, color: refColor),
                        ),
                        if (ref.kind == 'vendor' || ref.kind == 'agent')
                          TextSpan(
                            text: ref.kind == 'vendor' ? '  Vendor ID' : '  Agent ID',
                            style: AppFonts.panel(size: 10.5, color: _slate),
                          ),
                      ],
                    ),
                  ),
                Pill(type, color: typeColor, dense: true),
                Pill(
                  designation,
                  color: isSuper ? _purple : (designation == '—' ? c.textMuted : Designations.tagColor(designation)),
                  dense: true,
                ),
                Pill(user.roleName(roles), color: isSuper ? _purple : _blue, dense: true),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.phone.isEmpty ? '—' : user.phone,
                      style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                    ),
                    Text(
                      user.location.isEmpty ? 'Not Specified' : user.location,
                      style: AppFonts.panel(size: 11, color: _slate),
                    ),
                  ],
                ),
              ),
              _StatusSwitch(
                active: user.isActive,
                // Disabled for a SuperAdmin, yourself or without update permission.
                onChanged: isSuper || rules.isSelf || !rules.perms.userUpdate
                    ? null
                    : () => onAction(UserAction.toggle),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ],
      ),
    );
  }
}

/// A designation card of the users Cards view (`dt`).
class _UserDesignationCard extends StatelessWidget {
  const _UserDesignationCard({
    required this.designation,
    required this.members,
    required this.roles,
    required this.allRoles,
    required this.perms,
    required this.onAction,
    required this.onDelete,
    required this.onAdd,
  });

  final String designation;
  final List<StaffUser> members;
  final List<RoleRecord> roles;
  final List<RoleRecord> allRoles;
  final UserRolePerms perms;
  final void Function(UserAction action, StaffUser user) onAction;
  final ValueChanged<StaffUser> onDelete;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final color = Designations.color(designation);
    final active = members.where((u) => u.isActive).length;
    final canAdd = perms.userCreate && designation != 'SuperAdmin';
    return PanelCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [color.withValues(alpha: 0.08), Colors.transparent]),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        designation,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      Text(
                        '${members.length} ${members.length == 1 ? 'member' : 'members'} · $active active · '
                        '${roles.length} roles',
                        style: AppFonts.panel(size: 11, color: c.textMuted),
                      ),
                    ],
                  ),
                ),
                if (canAdd)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: color,
                      side: BorderSide(color: color.withValues(alpha: 0.4)),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: onAdd,
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Add'),
                  ),
              ],
            ),
          ),
          if (members.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
              child: Column(
                children: [
                  Icon(Icons.person_outline_rounded, size: 24, color: _slate),
                  const SizedBox(height: 6),
                  Text(
                    'No staff assigned in $designation',
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 12, weight: FontWeight.w500, color: c.textMuted),
                  ),
                  if (canAdd)
                    TextButton(
                      onPressed: onAdd,
                      child: Text('+ Assign first user', style: AppFonts.panel(size: 11.5, color: color)),
                    ),
                ],
              ),
            )
          else
            for (final u in members) _member(context, u, color),
          Divider(height: 1, color: c.borderSubtle),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Row(
              children: [
                Text(
                  '${roles.length} ${roles.length == 1 ? 'Role' : 'Roles'} available',
                  style: AppFonts.panel(size: 11.5, color: c.textMuted),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final r in roles.take(2)) Pill(r.name, color: c.textMuted, dense: true),
                      if (roles.length > 2)
                        Text(
                          '+${roles.length - 2} more',
                          style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: color),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _member(BuildContext context, StaffUser u, Color color) {
    final c = context.panel;
    final rules = UserActionRules(u, perms);
    final isSuper = u.isSuperAdmin;
    final active = u.isActive;
    final initials = str(u.raw, const ['fullName', 'name'], 'U')
        .split(' ')
        .where((w) => w.isNotEmpty)
        .map((w) => w[0])
        .take(2)
        .join()
        .toUpperCase();
    final canDelete = !active && rules.deleteEnabled;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: isSuper ? const Color(0xFFDB2777) : color,
                child: Text(
                  initials,
                  style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: Colors.white),
                ),
              ),
              Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: active ? _green : const Color(0xFFEF4444),
                    shape: BoxShape.circle,
                    border: Border.all(color: c.bgCard, width: 1.5),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        str(u.raw, const ['fullName', 'name']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                      ),
                    ),
                    if (isSuper) ...[const SizedBox(width: 6), const Pill('ROOT', color: _purple, dense: true)],
                  ],
                ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: 4,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Pill(u.roleName(allRoles), color: isSuper ? _purple : _orange, dense: true),
                    if (u.email.isNotEmpty)
                      Text(u.email, style: AppFonts.panel(size: 11, color: _slate)),
                  ],
                ),
              ],
            ),
          ),
          Transform.scale(
            scale: 0.7,
            child: Switch(
              value: active,
              activeThumbColor: Colors.white,
              activeTrackColor: _green,
              onChanged: !perms.userUpdate || isSuper || rules.isSelf
                  ? null
                  : (_) => onAction(UserAction.toggle, u),
            ),
          ),
          IconButton(
            tooltip: active ? 'View activity log' : 'Not available for suspended users',
            visualDensity: VisualDensity.compact,
            iconSize: 17,
            onPressed: active ? () => onAction(UserAction.activity, u) : null,
            icon: const Icon(Icons.history_rounded),
          ),
          IconButton(
            tooltip: active ? 'Edit user' : 'Not available for suspended users',
            visualDensity: VisualDensity.compact,
            iconSize: 17,
            onPressed: active && perms.userUpdate ? () => onAction(UserAction.edit, u) : null,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: canDelete
                ? 'Delete suspended user'
                : (!active ? 'You cannot delete this user' : 'Suspend the user first to delete'),
            visualDensity: VisualDensity.compact,
            iconSize: 17,
            color: c.danger,
            onPressed: canDelete ? () => onDelete(u) : null,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
    );
  }
}

/// Designations / Roles / Statuses filters of the users table.
class _UserFilterSheet extends StatefulWidget {
  const _UserFilterSheet({
    required this.roles,
    required this.designations,
    required this.roleIds,
    required this.statuses,
  });

  final List<RoleRecord> roles;
  final Set<String> designations;
  final Set<String> roleIds;
  final Set<String> statuses;

  @override
  State<_UserFilterSheet> createState() => _UserFilterSheetState();
}

class _UserFilterSheetState extends State<_UserFilterSheet> {
  late Set<String> _designations = {...widget.designations};
  late Set<String> _roleIds = {...widget.roleIds};
  late Set<String> _statuses = {...widget.statuses};

  /// Role options (`Re`): the roles of the picked designations, else all.
  List<RoleRecord> get _roleOptions => _designations.isEmpty
      ? widget.roles
      : widget.roles.where((r) => _designations.contains(r.designation)).toList();

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final names = {for (final r in widget.roles) r.id: r.name};
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Text(t, style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textSecondary)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        label('All Designations'),
        MultiChoiceChips(
          options: Designations.fixed,
          selected: _designations,
          onChanged: (v) => setState(() {
            _designations = v;
            // Picking designations drops roles outside them.
            if (v.isNotEmpty) {
              final keep = {
                for (final r in widget.roles)
                  if (v.contains(r.designation)) r.id,
              };
              _roleIds = _roleIds.where(keep.contains).toSet();
            }
          }),
        ),
        const SizedBox(height: 6),
        label('All Roles'),
        if (_roleOptions.isEmpty)
          Text('—', style: AppFonts.panel(size: 12, color: c.textMuted))
        else
          MultiChoiceChips(
            options: [for (final r in _roleOptions) r.id],
            selected: _roleIds,
            labelOf: (id) => names[id] ?? id,
            onChanged: (v) => setState(() => _roleIds = v),
          ),
        const SizedBox(height: 6),
        label('All Statuses'),
        MultiChoiceChips(
          options: const ['ACTIVE', 'INACTIVE'],
          selected: _statuses,
          labelOf: (s) => s == 'ACTIVE' ? 'Active' : 'Suspended',
          onChanged: (v) => setState(() => _statuses = v),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context, (<String>{}, <String>{}, <String>{})),
                child: const Text('Reset'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: c.action),
                onPressed: () => Navigator.pop(context, (_designations, _roleIds, _statuses)),
                child: const Text('Apply'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Roles & Permissions tab
// ═══════════════════════════════════════════════════════════════════════════

enum RoleAction { open, toggle, delete }

/// Runs a role action with the web's checks and messages (`At`, `Mt`, `Nt`).
/// Returns true when the roles should reload.
Future<bool> runRoleAction(
  BuildContext context,
  RoleAction action,
  RoleRecord role, {
  required UsersRepository repo,
  required UserRolePerms perms,
}) async {
  switch (action) {
    case RoleAction.open:
      if (!perms.roleUpdate) {
        showSnack(context, 'You do not have permission to edit roles.');
        return false;
      }
      return await context.push<bool>('/staff/users/roles/${role.id}/edit') == true;
    case RoleAction.toggle:
      if (!perms.roleUpdate) {
        showSnack(context, 'You do not have permission to change role status.');
        return false;
      }
      if (role.isSystem) {
        showSnack(context, 'System SuperAdmin role cannot be deactivated.');
        return false;
      }
      final activate = !role.isActive;
      try {
        await repo.setRoleStatus(role.id, activate);
        if (context.mounted) {
          showSnack(context, 'Role "${role.name}" ${activate ? 'activated' : 'deactivated'} successfully.');
        }
        return true;
      } catch (e) {
        if (context.mounted) {
          showSnack(context, e is ApiException && e.message.isNotEmpty ? e.message : 'Failed to update role status.');
        }
        return false;
      }
    case RoleAction.delete:
      if (!perms.roleDelete) {
        showSnack(context, 'You do not have permission to delete roles.');
        return false;
      }
      if (role.isSystem) {
        showSnack(context, 'System SuperAdmin role cannot be deleted.');
        return false;
      }
      // What the web's ⋮ menu says when the delete entry is greyed out.
      if (role.userCount > 0) {
        showSnack(context, 'Reassign ${role.userCount} user(s) before deleting.');
        return false;
      }
      final ok = await confirmAction(
        context,
        title: 'Delete Role',
        message: 'Are you sure you want to permanently delete role "${role.name}"? This action cannot be undone.',
        confirmLabel: 'Delete Role',
        destructive: true,
      );
      if (!ok || !context.mounted) return false;
      try {
        await repo.deleteRole(role.id);
        if (context.mounted) showSnack(context, 'Role "${role.name}" deleted successfully.');
        return true;
      } catch (e) {
        if (context.mounted) {
          showSnack(context, e is ApiException && e.message.isNotEmpty ? e.message : 'Failed to delete role.');
        }
        return false;
      }
  }
}

class _RolesTab extends StatefulWidget {
  const _RolesTab({
    required this.roles,
    required this.users,
    required this.error,
    required this.loading,
    required this.onReload,
    required this.onFiltered,
    required this.onAction,
    required this.onAdd,
  });

  final List<RoleRecord>? roles;
  final List<StaffUser> users;
  final Object? error;
  final bool loading;
  final Future<void> Function() onReload;
  final ValueChanged<List<RoleRecord>> onFiltered;
  final void Function(RoleAction action, RoleRecord role) onAction;
  final void Function([String? designation]) onAdd;

  @override
  State<_RolesTab> createState() => _RolesTabState();
}

class _RolesTabState extends State<_RolesTab> with AutomaticKeepAliveClientMixin {
  String _search = '';
  int _searchGen = 0;
  Set<String> _designations = {};
  Set<String> _statuses = {};
  bool _cards = false;
  int _page = 1;
  int _pageSize = 10;

  @override
  bool get wantKeepAlive => true;

  bool get _filtered => _search.trim().isNotEmpty || _designations.isNotEmpty || _statuses.isNotEmpty;

  void _reset() => setState(() {
    _search = '';
    _searchGen++;
    _designations = {};
    _statuses = {};
    _page = 1;
  });

  Future<void> _openFilters() async {
    final result = await showPanelSheet<(Set<String>, Set<String>)>(
      context,
      title: 'Filter roles',
      builder: (_) => _RoleFilterSheet(designations: _designations, statuses: _statuses),
    );
    if (result == null) return;
    setState(() {
      _designations = result.$1;
      _statuses = result.$2;
      _page = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final roles = widget.roles;
    if (roles == null) {
      return widget.error != null ? MessageView.error(widget.error!, onRetry: widget.onReload) : const LoadingView();
    }
    final perms = UserRolePerms.of(context);
    final stats = roleStats(roles);
    final list = filterRoles(roles, search: _search, designations: _designations, statuses: _statuses);
    widget.onFiltered(list);
    final pages = list.isEmpty ? 1 : (list.length + _pageSize - 1) ~/ _pageSize;
    final page = _page.clamp(1, pages);
    final shown = list.skip((page - 1) * _pageSize).take(_pageSize).toList();
    return RefreshIndicator(
      onRefresh: widget.onReload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
        children: [
          _KpiCards([
            ('Total Dynamic Roles', '${stats.total}', 'Roles', Icons.verified_user_outlined, _purple),
            ('Active Roles', '${stats.active}', 'Enabled', Icons.check_circle_outline_rounded, _green),
            ('Inactive Roles', '${stats.inactive}', 'Disabled', Icons.block_rounded, _orange),
            ('System Roles', '${stats.system}', 'Protected', Icons.groups_outlined, _blue),
          ]),
          const SizedBox(height: 12),
          _Toolbar(
            hint: 'Search dynamic roles by name or description...',
            searchKey: ValueKey('role-search-$_searchGen'),
            onSearch: (v) => setState(() {
              _search = v;
              _page = 1;
            }),
            filterCount: _designations.length + _statuses.length,
            onFilters: _openFilters,
            canReset: _filtered,
            onReset: _reset,
            showing: 'Showing ${list.length} of ${roles.length}',
            cards: _cards,
            onCards: (v) => setState(() => _cards = v),
          ),
          if (widget.loading) const LinearProgressIndicator(minHeight: 2),
          const SizedBox(height: 6),
          if (_cards)
            for (final d in cardDesignations(_designations))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _RoleDesignationCard(
                  designation: d,
                  roles: designationRoles(list, d),
                  membersCount: widget.users
                      .where((u) => d == 'SuperAdmin' ? u.isSuperAdmin : u.designation == d)
                      .length,
                  perms: perms,
                  onAction: widget.onAction,
                  onAdd: () => widget.onAdd(d),
                ),
              )
          else if (list.isEmpty)
            const _TableEmpty(
              icon: Icons.verified_user_outlined,
              title: 'No dynamic roles found',
              message: 'Create your first dynamic role to get started.',
            )
          else ...[
            for (final r in shown)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _RoleRow(role: r, perms: perms, onAction: (a) => widget.onAction(a, r)),
              ),
            UsersPager(
              total: list.length,
              page: page,
              pageSize: _pageSize,
              sizes: const [10, 25, 50, 100],
              onPage: (p) => setState(() => _page = p),
              onPageSize: (s) => setState(() {
                _pageSize = s;
                _page = 1;
              }),
            ),
          ],
        ],
      ),
    );
  }
}

/// The ⋮ menu of a role (`Ft`).
class _RoleMenu extends StatelessWidget {
  const _RoleMenu({required this.role, required this.perms, required this.onAction});
  final RoleRecord role;
  final UserRolePerms perms;
  final ValueChanged<RoleAction> onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final system = role.isSystem;
    final deletable = perms.roleDelete && !system && role.userCount == 0;
    PopupMenuItem<RoleAction> item(RoleAction a, IconData icon, String label, Color color) => PopupMenuItem(
      value: a,
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Flexible(
            child: Text(label, style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: color)),
          ),
        ],
      ),
    );
    return PopupMenuButton<RoleAction>(
      tooltip: 'Actions',
      icon: Icon(Icons.more_vert_rounded, color: c.textMuted),
      onSelected: onAction,
      itemBuilder: (_) => [
        item(
          RoleAction.open,
          Icons.settings_outlined,
          system ? 'View Permissions' : 'Configure Permissions',
          _orange,
        ),
        if (perms.roleUpdate && !system)
          role.isActive
              ? item(RoleAction.toggle, Icons.block_rounded, 'Deactivate Role', const Color(0xFFDC2626))
              : item(RoleAction.toggle, Icons.check_circle_outline_rounded, 'Activate Role', _green),
        if (perms.roleDelete) ...[
          const PopupMenuDivider(),
          item(
            RoleAction.delete,
            Icons.delete_outline_rounded,
            deletable
                ? 'Delete Role'
                : system
                ? 'System Role (Protected)'
                : role.userCount > 0
                ? 'Assigned to ${role.userCount} users'
                : 'Delete Role',
            deletable ? const Color(0xFFEF4444) : _slate,
          ),
        ],
      ],
    );
  }
}

/// A row of the roles table: Role (System Role tag, description),
/// Designation, Assigned Users, Status and actions.
class _RoleRow extends StatelessWidget {
  const _RoleRow({required this.role, required this.perms, required this.onAction});
  final RoleRecord role;
  final UserRolePerms perms;
  final ValueChanged<RoleAction> onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final system = role.isSystem;
    final designation = role.designationLabel;
    final users = role.userCount;
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          str(role.raw, const ['name']),
                          style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                        ),
                        if (system) const Pill('System Role', color: _purple, dense: true),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      role.description.isEmpty ? 'No description provided' : role.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 11.5, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              _RoleMenu(role: role, perms: perms, onAction: onAction),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Pill(designation, color: system ? _purple : Designations.tagColor(designation), dense: true),
                    Pill(
                      '$users ${users == 1 ? 'User' : 'Users'}',
                      color: users > 0 ? _geekblue : c.textMuted,
                      dense: true,
                    ),
                  ],
                ),
              ),
              _StatusSwitch(
                active: role.isActive,
                inactiveLabel: 'Inactive',
                onChanged: system || !perms.roleUpdate ? null : () => onAction(RoleAction.toggle),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ],
      ),
    );
  }
}

/// A designation card of the roles Cards view (`ft`).
class _RoleDesignationCard extends StatelessWidget {
  const _RoleDesignationCard({
    required this.designation,
    required this.roles,
    required this.membersCount,
    required this.perms,
    required this.onAction,
    required this.onAdd,
  });

  final String designation;
  final List<RoleRecord> roles;
  final int membersCount;
  final UserRolePerms perms;
  final void Function(RoleAction action, RoleRecord role) onAction;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final color = Designations.color(designation);
    final active = roles.where((r) => r.isActive).length;
    final canAdd = perms.roleCreate && designation != 'SuperAdmin';
    return PanelCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [color.withValues(alpha: 0.08), Colors.transparent]),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        designation,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      Text(
                        '${roles.length} ${roles.length == 1 ? 'role' : 'roles'} · $membersCount staff members',
                        style: AppFonts.panel(size: 11, color: c.textMuted),
                      ),
                    ],
                  ),
                ),
                if (canAdd)
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: color, visualDensity: VisualDensity.compact),
                    onPressed: onAdd,
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Add Role'),
                  ),
              ],
            ),
          ),
          if (roles.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 10),
              child: Column(
                children: [
                  Icon(Icons.verified_user_outlined, size: 26, color: _slate.withValues(alpha: 0.6)),
                  const SizedBox(height: 8),
                  Text(
                    'No roles created for $designation',
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 12, weight: FontWeight.w500, color: _slate),
                  ),
                  if (canAdd)
                    TextButton(
                      onPressed: onAdd,
                      child: Text('+ Create first role', style: AppFonts.panel(size: 11.5, color: color)),
                    ),
                ],
              ),
            )
          else
            for (final r in roles) _roleItem(context, r, color),
          Divider(height: 1, color: c.borderSubtle),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$active of ${roles.length} Active',
                    style: AppFonts.panel(size: 11.5, color: c.textMuted),
                  ),
                ),
                Text(
                  '$membersCount ${membersCount == 1 ? 'member' : 'members'} assigned',
                  style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: color),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _roleItem(BuildContext context, RoleRecord r, Color color) {
    final c = context.panel;
    final system = r.isSystem;
    final users = r.userCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            margin: const EdgeInsets.only(top: 2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color.withValues(alpha: 0.3)),
            ),
            child: Icon(Icons.verified_user_outlined, size: 16, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      str(r.raw, const ['name']),
                      style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                    ),
                    if (system) const Pill('System', color: _purple, dense: true),
                  ],
                ),
                if (r.description.isNotEmpty)
                  Text(
                    r.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 11, color: c.textMuted),
                  ),
                const SizedBox(height: 4),
                Pill('$users ${users == 1 ? 'user' : 'users'}', color: users > 0 ? _geekblue : c.textMuted, dense: true),
              ],
            ),
          ),
          Transform.scale(
            scale: 0.7,
            child: Switch(
              value: r.isActive,
              activeThumbColor: Colors.white,
              activeTrackColor: _green,
              onChanged: system || !perms.roleUpdate ? null : (_) => onAction(RoleAction.toggle, r),
            ),
          ),
          IconButton(
            tooltip: system ? 'View Permissions' : 'Configure Permissions',
            visualDensity: VisualDensity.compact,
            iconSize: 17,
            color: _orange,
            onPressed: () => onAction(RoleAction.open, r),
            icon: const Icon(Icons.settings_outlined),
          ),
          _RoleMenu(role: r, perms: perms, onAction: (a) => onAction(a, r)),
        ],
      ),
    );
  }
}

class _RoleFilterSheet extends StatefulWidget {
  const _RoleFilterSheet({required this.designations, required this.statuses});
  final Set<String> designations;
  final Set<String> statuses;

  @override
  State<_RoleFilterSheet> createState() => _RoleFilterSheetState();
}

class _RoleFilterSheetState extends State<_RoleFilterSheet> {
  late Set<String> _designations = {...widget.designations};
  late Set<String> _statuses = {...widget.statuses};

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Text(t, style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textSecondary)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        label('All Designations'),
        MultiChoiceChips(
          options: Designations.fixed,
          selected: _designations,
          onChanged: (v) => setState(() => _designations = v),
        ),
        const SizedBox(height: 6),
        label('All Role Statuses'),
        MultiChoiceChips(
          options: const ['ACTIVE', 'INACTIVE'],
          selected: _statuses,
          labelOf: (s) => s == 'ACTIVE' ? 'Active Roles' : 'Inactive Roles',
          onChanged: (v) => setState(() => _statuses = v),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context, (<String>{}, <String>{})),
                child: const Text('Reset'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: c.action),
                onPressed: () => Navigator.pop(context, (_designations, _statuses)),
                child: const Text('Apply'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Activity Logs tab
// ═══════════════════════════════════════════════════════════════════════════

class _ActivityTab extends StatefulWidget {
  const _ActivityTab({required this.stats, required this.viewKey, required this.onUserTap});

  final ActivityPage? stats;
  final GlobalKey<ActivityLogViewState> viewKey;
  final void Function(ActivityLog log) onUserTap;

  @override
  State<_ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends State<_ActivityTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    final s = widget.stats;
    String v(String key) => '${s?.stat(key) ?? 0}';
    return ActivityLogView(
      key: widget.viewKey,
      showStats: false,
      showToolbarActions: false,
      onUserTap: widget.onUserTap,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _KpiCards([
            ('Total Activities', v('total'), 'Records', Icons.history_rounded, _blue),
            ('Today', v('today'), 'Activities', Icons.today_rounded, _purple),
            ('Logins', v('logins'), 'Sessions', Icons.login_rounded, _green),
            ('Created', v('creates'), 'Records', Icons.add_circle_outline_rounded, _blue),
            ('Updated', v('updates'), 'Changes', Icons.edit_outlined, _orange),
            ('Deleted / Failed', '${v('deletes')} / ${v('failed')}', 'Records', Icons.delete_outline_rounded, c.danger),
          ]),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
