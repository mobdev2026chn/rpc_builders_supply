import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../widgets/staff_widgets.dart';
import 'users_models.dart';

/// Whether [u] is a SuperAdmin root node in the User Hierarchy tree
/// (mirrors Web `isSuperAdminAccount`).
bool isHierarchySuperAdmin(StaffUser u) => u.isSuperAdmin || u.designation == 'SuperAdmin';

/// Two-letter initials for a hierarchy avatar (mirrors Web `getInitials`).
String hierarchyInitials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return 'U';
  if (parts.length == 1) {
    final w = parts[0];
    return (w.length >= 2 ? w.substring(0, 2) : w).toUpperCase();
  }
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
}

/// Tree structure and filter logic of the `User Hierarchy` tab
/// (`Frontend/src/pages/panel/usermanagement/UserHierarchyPanel.jsx`).
class UserHierarchyTree {
  UserHierarchyTree._({
    required this.roles,
    required this.superAdmins,
    required this.topLevelUsers,
    required this.userById,
    required this.allExpandableUserIds,
    required this.roleOptions,
    required this.totalSubordinateCount,
  });

  factory UserHierarchyTree.build(List<StaffUser> users, List<RoleRecord> roles) {
    final nonCustomer = users
        .where((u) => !u.isCustomer && u.roleName(roles).toLowerCase().trim() != 'customer')
        .toList();

    final map = <String, StaffUser>{};
    final supers = <StaffUser>[];
    final nonSupers = <StaffUser>[];
    final roleSet = <String>{};

    for (final u in nonCustomer) {
      if (u.id.isNotEmpty) map[u.id] = u;
      if (isHierarchySuperAdmin(u)) {
        supers.add(u);
      } else {
        nonSupers.add(u);
        final rName = u.roleName(roles);
        if (rName.isNotEmpty) roleSet.add(rName);
      }
    }

    final childIdSet = <String>{};
    final expandableIds = <String>[];

    for (final u in nonSupers) {
      final rawChildren = _rawOtherAccessUsers(u);
      final pendingEmps = pendingEmployeesOf(u);
      if (rawChildren.isNotEmpty || pendingEmps.isNotEmpty) {
        if (u.id.isNotEmpty) expandableIds.add(u.id);
      }
      for (final c in rawChildren) {
        final cid = idOf(c);
        if (cid.isNotEmpty && cid != u.id) childIdSet.add(cid);
      }
    }

    var roots = nonSupers.where((u) => !childIdSet.contains(u.id)).toList();
    if (roots.isEmpty && nonSupers.isNotEmpty) {
      roots = [...nonSupers];
    }

    roots.sort((a, b) {
      final aCount = _rawOtherAccessUsers(a).length + pendingEmployeesOf(a).length;
      final bCount = _rawOtherAccessUsers(b).length + pendingEmployeesOf(b).length;
      if (bCount != aCount) return bCount.compareTo(aCount);
      final aName = str(a.raw, const ['fullName', 'name'], a.displayName).toLowerCase();
      final bName = str(b.raw, const ['fullName', 'name'], b.displayName).toLowerCase();
      return aName.compareTo(bName);
    });

    final sortedRoles = roleSet.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    return UserHierarchyTree._(
      roles: roles,
      superAdmins: supers,
      topLevelUsers: roots,
      userById: map,
      allExpandableUserIds: expandableIds,
      roleOptions: sortedRoles,
      totalSubordinateCount: nonSupers.length,
    );
  }

  final List<RoleRecord> roles;
  final List<StaffUser> superAdmins;
  final List<StaffUser> topLevelUsers;
  final Map<String, StaffUser> userById;
  final List<String> allExpandableUserIds;
  final List<String> roleOptions;
  final int totalSubordinateCount;

  static List<dynamic> _rawOtherAccessUsers(StaffUser u) {
    final v = u.raw['otherAccessUsers'];
    return v is List ? v : const [];
  }

  static List<Json> pendingEmployeesOf(StaffUser u) => asJsonList(u.raw['otherAccessEmployees']);

  List<StaffUser> resolvedChildren(StaffUser u) {
    final out = <StaffUser>[];
    for (final rawChild in _rawOtherAccessUsers(u)) {
      final cid = idOf(rawChild);
      if (cid.isEmpty) continue;
      final cached = userById[cid];
      if (cached != null) {
        out.add(cached);
      } else if (rawChild is Map) {
        out.add(StaffUser(asJson(rawChild)));
      }
    }
    return out;
  }

  bool matchesSingleUser(StaffUser u, {String search = '', String? roleFilter}) {
    final rName = u.roleName(roles);
    if (roleFilter != null && roleFilter.isNotEmpty && rName != roleFilter) return false;
    final q = search.trim().toLowerCase();
    if (q.isEmpty) return true;
    final name = str(u.raw, const ['fullName', 'name'], u.displayName).toLowerCase();
    return name.contains(q) || rName.toLowerCase().contains(q);
  }

  bool subtreeHasMatch(
    StaffUser u, {
    String search = '',
    String? roleFilter,
    Set<String> visited = const {},
  }) {
    final uid = u.id;
    if (uid.isEmpty || visited.contains(uid)) return false;
    if (matchesSingleUser(u, search: search, roleFilter: roleFilter)) return true;
    final nextVisited = {...visited, uid};
    return resolvedChildren(u).any(
      (child) => subtreeHasMatch(child, search: search, roleFilter: roleFilter, visited: nextVisited),
    );
  }

  List<StaffUser> visibleTopLevelUsers({String search = '', String? roleFilter}) {
    if (search.trim().isEmpty && (roleFilter == null || roleFilter.isEmpty)) return topLevelUsers;
    return topLevelUsers
        .where((u) => subtreeHasMatch(u, search: search, roleFilter: roleFilter))
        .toList();
  }
}

/// The `User Hierarchy` tab inside `UserManagementScreen`.
class UserHierarchyTab extends StatefulWidget {
  const UserHierarchyTab({
    super.key,
    required this.kpis,
    required this.users,
    required this.roles,
    required this.error,
    required this.loading,
    required this.onReload,
  });

  final Widget kpis;
  final List<StaffUser>? users;
  final List<RoleRecord> roles;
  final Object? error;
  final bool loading;
  final Future<void> Function() onReload;

  @override
  State<UserHierarchyTab> createState() => _UserHierarchyTabState();
}

class _UserHierarchyTabState extends State<UserHierarchyTab> with AutomaticKeepAliveClientMixin {
  String _search = '';
  int _searchGen = 0;
  String? _roleFilter;
  bool _superAdminOpen = true;
  final Set<String> _collapsedUserIds = {};

  @override
  bool get wantKeepAlive => true;

  bool get _hasActiveFilters => _search.trim().isNotEmpty || (_roleFilter != null && _roleFilter!.isNotEmpty);

  void _resetFilters() {
    setState(() {
      _search = '';
      _searchGen++;
      _roleFilter = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final users = widget.users;
    if (users == null) {
      return widget.error != null ? MessageView.error(widget.error!, onRetry: widget.onReload) : const LoadingView();
    }

    final c = context.panel;
    final tree = UserHierarchyTree.build(users, widget.roles);
    final visibleTop = tree.visibleTopLevelUsers(search: _search, roleFilter: _roleFilter);
    final isAllExpanded =
        _superAdminOpen && tree.allExpandableUserIds.every((uid) => !_collapsedUserIds.contains(uid));
    final rootOpen = _hasActiveFilters || _superAdminOpen;

    return RefreshIndicator(
      onRefresh: widget.onReload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
        children: [
          widget.kpis,
          if (widget.loading) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(minHeight: 2),
          ],
          const SizedBox(height: 12),
          _HierarchyToolbar(
            searchKey: ValueKey('hierarchy-search-$_searchGen'),
            roleOptions: tree.roleOptions,
            roleFilter: _roleFilter,
            hasActiveFilters: _hasActiveFilters,
            isAllExpanded: isAllExpanded,
            canToggleExpand: tree.topLevelUsers.isNotEmpty,
            onSearchChanged: (v) => setState(() => _search = v),
            onRoleChanged: (v) => setState(() => _roleFilter = v),
            onClearFilters: _resetFilters,
            onToggleExpandAll: () {
              setState(() {
                if (isAllExpanded) {
                  _superAdminOpen = false;
                  _collapsedUserIds
                    ..clear()
                    ..addAll(tree.allExpandableUserIds);
                } else {
                  _superAdminOpen = true;
                  _collapsedUserIds.clear();
                }
              });
            },
          ),
          const SizedBox(height: 12),
          PanelCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  borderRadius: rootOpen
                      ? const BorderRadius.vertical(top: Radius.circular(14))
                      : BorderRadius.circular(14),
                  onTap: _hasActiveFilters ? null : () => setState(() => _superAdminOpen = !_superAdminOpen),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    decoration: BoxDecoration(
                      color: c.isDark ? c.bgMuted.withValues(alpha: 0.45) : const Color(0xFFF8FAFC),
                      borderRadius: rootOpen
                          ? const BorderRadius.vertical(top: Radius.circular(14))
                          : BorderRadius.circular(14),
                      border: rootOpen ? Border(bottom: BorderSide(color: c.borderSubtle)) : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            AnimatedRotation(
                              turns: rootOpen ? 0.25 : 0,
                              duration: const Duration(milliseconds: 160),
                              child: const Icon(
                                Icons.arrow_right_rounded,
                                size: 22,
                                color: Color(0xFFDB2777),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: const Color(0xFFDB2777).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFDB2777).withValues(alpha: 0.28)),
                              ),
                              child: const Icon(
                                Icons.workspace_premium_outlined,
                                size: 19,
                                color: Color(0xFFDB2777),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    'SuperAdmin',
                                    style: AppFonts.panel(
                                      size: 15,
                                      weight: FontWeight.w700,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                  for (final sa in tree.superAdmins)
                                    Pill(
                                      str(sa.raw, const ['fullName', 'name'], 'Super Admin'),
                                      color: const Color(0xFF7C3AED),
                                      dense: true,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.only(left: 28),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              _CountChip(
                                icon: Icons.person_outline_rounded,
                                label: '${visibleTop.length} Direct ${visibleTop.length == 1 ? 'User' : 'Users'}',
                                color: const Color(0xFFEA580C),
                              ),
                              _CountChip(
                                icon: Icons.groups_outlined,
                                label: '${tree.totalSubordinateCount} Total Staff',
                                color: const Color(0xFF1677FF),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (rootOpen)
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: visibleTop.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 28),
                            child: Column(
                              children: [
                                Icon(Icons.account_tree_outlined, size: 34, color: c.textSubtle),
                                const SizedBox(height: 10),
                                Text(
                                  _hasActiveFilters
                                      ? 'No users match your current filters'
                                      : 'No users found under SuperAdmin',
                                  textAlign: TextAlign.center,
                                  style: AppFonts.panel(
                                    size: 13.5,
                                    weight: FontWeight.w500,
                                    color: c.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < visibleTop.length; i++) ...[
                                if (i > 0) const SizedBox(height: 10),
                                _HierarchyUserNode(
                                  user: visibleTop[i],
                                  tree: tree,
                                  search: _search,
                                  roleFilter: _roleFilter,
                                  hasActiveFilters: _hasActiveFilters,
                                  collapsedUserIds: _collapsedUserIds,
                                  onToggle: (uid) => setState(() {
                                    if (_collapsedUserIds.contains(uid)) {
                                      _collapsedUserIds.remove(uid);
                                    } else {
                                      _collapsedUserIds.add(uid);
                                    }
                                  }),
                                ),
                              ],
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
}

class _HierarchyToolbar extends StatelessWidget {
  const _HierarchyToolbar({
    required this.searchKey,
    required this.roleOptions,
    required this.roleFilter,
    required this.hasActiveFilters,
    required this.isAllExpanded,
    required this.canToggleExpand,
    required this.onSearchChanged,
    required this.onRoleChanged,
    required this.onClearFilters,
    required this.onToggleExpandAll,
  });

  final Key searchKey;
  final List<String> roleOptions;
  final String? roleFilter;
  final bool hasActiveFilters;
  final bool isAllExpanded;
  final bool canToggleExpand;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String?> onRoleChanged;
  final VoidCallback onClearFilters;
  final VoidCallback onToggleExpandAll;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelSearchField(
            key: searchKey,
            hint: 'Search by name or role...',
            onChanged: onSearchChanged,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _RoleFilterMenu(
                options: roleOptions,
                value: roleFilter,
                onChanged: onRoleChanged,
              ),
              if (hasActiveFilters)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: onClearFilters,
                  icon: const Icon(Icons.layers_clear_outlined, size: 16),
                  label: const Text('Clear'),
                ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  foregroundColor: c.textPrimary,
                ),
                onPressed: canToggleExpand ? onToggleExpandAll : null,
                icon: const Icon(Icons.account_tree_outlined, size: 16),
                label: Text(isAllExpanded ? 'Collapse All' : 'Expand All'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoleFilterMenu extends StatelessWidget {
  const _RoleFilterMenu({
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<String> options;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final active = value != null && value!.isNotEmpty;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PopupMenuButton<String?>(
          tooltip: 'Filter by Role',
          enabled: options.isNotEmpty || active,
          onSelected: (v) => onChanged(v == '' ? null : v),
          itemBuilder: (_) => [
            const PopupMenuItem<String?>(
              value: '',
              child: Text('All Roles'),
            ),
            for (final role in options)
              PopupMenuItem<String?>(
                value: role,
                child: Row(
                  children: [
                    Icon(
                      value == role ? Icons.check_rounded : Icons.verified_user_outlined,
                      size: 16,
                      color: value == role ? c.action : c.textMuted,
                    ),
                    const SizedBox(width: 8),
                    Flexible(child: Text(role, overflow: TextOverflow.ellipsis)),
                  ],
                ),
              ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: active ? c.action.withValues(alpha: 0.08) : c.bgCard,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: active ? c.action.withValues(alpha: 0.45) : c.borderSubtle),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  active ? value! : 'Filter by Role',
                  style: AppFonts.panel(
                    size: 12.5,
                    weight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active ? c.action : c.textMuted,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.keyboard_arrow_down_rounded, size: 17, color: active ? c.action : c.textMuted),
              ],
            ),
          ),
        ),
        if (active) ...[
          const SizedBox(width: 2),
          IconButton(
            tooltip: 'Clear role filter',
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            onPressed: () => onChanged(null),
            icon: Icon(Icons.close_rounded, color: c.textMuted),
          ),
        ],
      ],
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({required this.icon, required this.label, required this.color});
  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: c.isDark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppFonts.panel(size: 11, weight: FontWeight.w600, color: color),
          ),
        ],
      ),
    );
  }
}

class _HierarchyUserNode extends StatelessWidget {
  const _HierarchyUserNode({
    required this.user,
    required this.tree,
    required this.search,
    required this.roleFilter,
    required this.hasActiveFilters,
    required this.collapsedUserIds,
    required this.onToggle,
    this.visited = const {},
  });

  final StaffUser user;
  final UserHierarchyTree tree;
  final String search;
  final String? roleFilter;
  final bool hasActiveFilters;
  final Set<String> collapsedUserIds;
  final ValueChanged<String> onToggle;
  final Set<String> visited;

  @override
  Widget build(BuildContext context) {
    final uid = user.id;
    if (uid.isEmpty || visited.contains(uid)) return const SizedBox.shrink();
    final fullUser = tree.userById[uid] ?? user;
    if (hasActiveFilters && !tree.subtreeHasMatch(fullUser, search: search, roleFilter: roleFilter, visited: visited)) {
      return const SizedBox.shrink();
    }

    final nextVisited = {...visited, uid};
    final allRawChildren = tree.resolvedChildren(fullUser);
    final pendingEmps = UserHierarchyTree.pendingEmployeesOf(fullUser);
    final hasChildren = allRawChildren.isNotEmpty || pendingEmps.isNotEmpty;

    final visibleChildren = allRawChildren.where((c) {
      if (c.id.isEmpty || nextVisited.contains(c.id)) return false;
      if (!hasActiveFilters) return true;
      return tree.subtreeHasMatch(c, search: search, roleFilter: roleFilter, visited: nextVisited);
    }).toList();

    final c = context.panel;
    final headerBg = c.isDark ? c.bgMuted.withValues(alpha: 0.35) : const Color(0xFFF8FAFC);

    if (!hasChildren) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: headerBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.borderSubtle),
        ),
        child: _UserSummaryRow(user: fullUser, roles: tree.roles),
      );
    }

    final isOpen = hasActiveFilters ? true : !collapsedUserIds.contains(uid);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: hasActiveFilters ? null : () => onToggle(uid),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: headerBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.borderSubtle),
            ),
            child: Row(
              children: [
                AnimatedRotation(
                  turns: isOpen ? 0.25 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: const Icon(Icons.arrow_right_rounded, size: 20, color: Color(0xFFEA580C)),
                ),
                const SizedBox(width: 6),
                Expanded(child: _UserSummaryRow(user: fullUser, roles: tree.roles)),
              ],
            ),
          ),
        ),
        if (isOpen)
          Padding(
            padding: const EdgeInsets.only(top: 8, left: 12),
            child: Container(
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: c.borderSubtle, width: 2)),
              ),
              child: (visibleChildren.isNotEmpty || (!hasActiveFilters && pendingEmps.isNotEmpty))
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < visibleChildren.length; i++) ...[
                          if (i > 0) const SizedBox(height: 8),
                          _HierarchyUserNode(
                            user: visibleChildren[i],
                            tree: tree,
                            search: search,
                            roleFilter: roleFilter,
                            hasActiveFilters: hasActiveFilters,
                            collapsedUserIds: collapsedUserIds,
                            onToggle: onToggle,
                            visited: nextVisited,
                          ),
                        ],
                        if (!hasActiveFilters)
                          for (var i = 0; i < pendingEmps.length; i++) ...[
                            if (visibleChildren.isNotEmpty || i > 0) const SizedBox(height: 8),
                            _PendingEmployeeRow(emp: pendingEmps[i]),
                          ],
                      ],
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'No matching users',
                        textAlign: TextAlign.center,
                        style: AppFonts.panel(size: 12, color: c.textMuted),
                      ),
                    ),
            ),
          ),
      ],
    );
  }
}

class _UserSummaryRow extends StatelessWidget {
  const _UserSummaryRow({required this.user, required this.roles});
  final StaffUser user;
  final List<RoleRecord> roles;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final name = str(user.raw, const ['fullName', 'name'], 'Unnamed User');
    final roleName = user.roleName(roles);
    final profileImage = str(user.raw, const ['profileImage']);

    return Row(
      children: [
        _UserAvatar(name: name, imageUrl: profileImage, backgroundColor: const Color(0xFFEA580C), size: 32),
        const SizedBox(width: 10),
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                name,
                style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
              ),
              if (roleName.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEA580C).withValues(alpha: c.isDark ? 0.18 : 0.10),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFEA580C).withValues(alpha: 0.28)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.verified_user_outlined, size: 11, color: Color(0xFFEA580C)),
                      const SizedBox(width: 4),
                      Text(
                        roleName,
                        style: AppFonts.panel(
                          size: 11,
                          weight: FontWeight.w600,
                          color: const Color(0xFFEA580C),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PendingEmployeeRow extends StatelessWidget {
  const _PendingEmployeeRow({required this.emp});
  final Json emp;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final first = str(emp, const ['firstName']);
    final last = str(emp, const ['lastName']);
    final joined = [first, last].where((s) => s.isNotEmpty).join(' ');
    final fullName = str(emp, const ['name'], joined.isEmpty ? 'Employee' : joined);
    final designation = str(emp, const ['designation']);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.isDark ? c.bgMuted.withValues(alpha: 0.35) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Row(
        children: [
          _UserAvatar(name: fullName, imageUrl: '', backgroundColor: const Color(0xFF64748B), size: 32),
          const SizedBox(width: 10),
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  fullName,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                ),
                if (designation.isNotEmpty) Pill(designation, color: const Color(0xFF64748B), dense: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UserAvatar extends StatelessWidget {
  const _UserAvatar({
    required this.name,
    required this.imageUrl,
    required this.backgroundColor,
    required this.size,
  });

  final String name;
  final String imageUrl;
  final Color backgroundColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = hierarchyInitials(name);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: backgroundColor,
      ),
      child: imageUrl.isNotEmpty
          ? AppNetworkImage(imageUrl)
          : Center(
              child: Text(
                initials,
                style: AppFonts.panel(size: size * 0.36, weight: FontWeight.w700, color: Colors.white),
              ),
            ),
    );
  }
}
