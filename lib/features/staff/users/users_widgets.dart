import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../permissions.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'users_models.dart';
import 'users_repository.dart';

/// What the signed-in user may do on the User & Role pages — the checks of
/// the web page (`e1`): `user-role-management` / `user-roles-manage` /
/// `users-tab` | `roles-tab`; create / update / delete are also granted by `se`.
class UserRolePerms {
  UserRolePerms(this.p, this.selfId, {required this.isSuperRole});

  factory UserRolePerms.of(BuildContext context, {bool listen = true}) {
    final p = staffPermissions(context, listen: listen);
    final user = context.read<AuthController>().user;
    final role = user?.raw['role'];
    final systemRole = role is Map && role['isSystem'] == true;
    return UserRolePerms(p, user?.id ?? '', isSuperRole: isSuperAdminName(user?.roleName ?? '') || systemRole);
  }

  final Permissions p;
  final String selfId;

  /// `se`: the signed-in role is named SuperAdmin or is the system role.
  final bool isSuperRole;

  bool _can(String action, String page) =>
      p.hasPermission(UserRoleKeys.module, submodule: UserRoleKeys.manage, page: page, action: action);

  bool get userView => _can('view', UserRoleKeys.usersTab);
  bool get userCreate => isSuperRole || _can('create', UserRoleKeys.usersTab);
  bool get userUpdate => isSuperRole || _can('update', UserRoleKeys.usersTab);
  bool get userDelete => isSuperRole || _can('delete', UserRoleKeys.usersTab);
  bool get roleView => _can('view', UserRoleKeys.rolesTab);
  bool get roleCreate => isSuperRole || _can('create', UserRoleKeys.rolesTab);
  bool get roleUpdate => isSuperRole || _can('update', UserRoleKeys.rolesTab);
  bool get roleDelete => isSuperRole || _can('delete', UserRoleKeys.rolesTab);
}

/// Which row actions are enabled for [user] (the web's row menu): active users
/// → everything but Delete; suspended users → only Activate and Delete.
class UserActionRules {
  UserActionRules(this.user, this.perms);

  final StaffUser user;
  final UserRolePerms perms;

  bool get isSuper => user.isSuperAdmin;
  bool get isSelf => user.id.isNotEmpty && user.id == perms.selfId;
  bool get suspended => !user.isActive;

  bool get canEdit => perms.userUpdate && (!isSuper || perms.isSuperRole);
  bool get activityEnabled => !suspended;
  bool get editEnabled => !suspended && canEdit;
  bool get otherAccessVisible => perms.isSuperRole;
  bool get otherAccessEnabled => otherAccessVisible && !suspended && !isSuper;
  bool get toggleEnabled => perms.userUpdate && !isSuper && !isSelf;
  bool get deleteEnabled => suspended && perms.userDelete && !isSuper && !isSelf;

  static const suspendedHint = 'Not available for suspended users';

  String get editHint => suspended ? suspendedHint : 'No edit permission';
  String get otherAccessHint => suspended ? suspendedHint : 'SuperAdmin already sees all records';
  String get toggleHint => suspended
      ? 'No update permission'
      : isSuper
      ? 'SuperAdmin cannot be suspended'
      : isSelf
      ? 'You cannot suspend your own account'
      : 'No update permission';
  String get deleteHint => !suspended
      ? 'Suspend the user first to delete'
      : isSuper
      ? 'SuperAdmin cannot be deleted'
      : isSelf
      ? 'You cannot delete your own account'
      : 'No delete permission';

  /// Why Edit is refused (`St`), or null.
  String? get editDenied {
    if (!perms.userUpdate) return 'You do not have permission to edit users.';
    if (isSuper && !perms.isSuperRole) return 'Only a SuperAdmin can modify another SuperAdmin account.';
    if (suspended) return 'Suspended users cannot be edited. Activate the user first.';
    return null;
  }

  /// Why the status change is refused (`Tt`), or null.
  String? get toggleDenied {
    if (!perms.userUpdate) return 'You do not have permission to change user status.';
    if (isSelf) return "You cannot deactivate the account you're currently logged into.";
    if (isSuper) return 'SuperAdmin accounts cannot be deactivated.';
    return null;
  }

  /// Why Delete is refused (`Ot`), or null.
  String? get deleteDenied {
    if (!perms.userDelete) return 'You do not have permission to delete users.';
    if (isSelf) return "You cannot delete the account you're currently logged into.";
    if (!suspended) return 'Only suspended users can be deleted. Suspend the user first.';
    if (isSuper) return 'SuperAdmin accounts cannot be deleted.';
    return null;
  }
}

enum UserAction { activity, edit, otherAccess, toggle, delete }

/// Runs [action] for [user]. Returns true when the user list should reload.
Future<bool> runUserAction(
  BuildContext context,
  UserAction action,
  StaffUser user, {
  required UsersRepository repo,
  required UserRolePerms perms,
  List<StaffUser> allUsers = const [],
  bool fromCard = false,
}) async {
  final rules = UserActionRules(user, perms);
  final name = str(user.raw, const ['fullName']);
  final who = str(user.raw, const ['fullName', 'email']);
  switch (action) {
    case UserAction.activity:
      await context.push('/staff/users/${user.id}/activity', extra: user);
      return false;
    case UserAction.edit:
      final denied = rules.editDenied;
      if (denied != null) {
        showSnack(context, denied);
        return false;
      }
      return await context.push<bool>('/staff/users/${user.id}/edit') == true;
    case UserAction.otherAccess:
      return await context.push<bool>('/staff/users/${user.id}/other-access') == true;
    case UserAction.toggle:
      final denied = rules.toggleDenied;
      if (denied != null) {
        showSnack(context, denied);
        return false;
      }
      if (!user.isActive) {
        return runAction(
          context,
          () => repo.setUserStatus(user.id, true),
          success: 'User "$name" activated successfully.',
        );
      }
      final assignee = user.assigneeName(allUsers);
      final done = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => SuspendUserDialog(
          user: user,
          repo: repo,
          assigneeName: user.hasAssignee ? (assignee.isEmpty ? 'another staff member' : assignee) : null,
        ),
      );
      if (done == true && context.mounted) showSnack(context, 'User "$name" suspended successfully.');
      return done == true;
    case UserAction.delete:
      final denied = rules.deleteDenied;
      if (denied != null) {
        showSnack(context, denied);
        return false;
      }
      final ok = await confirmAction(
        context,
        title: 'Delete User Account',
        // The designation cards word the prompt differently from the ⋮ menu.
        message: fromCard
            ? 'Permanently remove suspended user "$who"? This action cannot be undone.'
            : 'Are you sure you want to permanently remove suspended user "$who"? This action cannot be undone.',
        confirmLabel: 'Delete User',
        destructive: true,
      );
      if (!ok || !context.mounted) return false;
      return runAction(
        context,
        () => repo.deleteUser(user.id),
        success: 'User "$who" deleted successfully.',
      );
  }
}

/// ⋮ menu on a user card — disabled entries show why, like the web dropdown.
class UserActionsMenu extends StatelessWidget {
  const UserActionsMenu({super.key, required this.rules, required this.onSelected});

  final UserActionRules rules;
  final ValueChanged<UserAction> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    PopupMenuItem<UserAction> item(
      UserAction a,
      IconData icon,
      String label,
      Color color,
      bool enabled,
      String hint,
    ) => PopupMenuItem(
      value: a,
      enabled: enabled,
      child: Row(
        children: [
          Icon(icon, size: 18, color: enabled ? color : c.textSubtle),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: AppFonts.panel(
                    size: 13.5,
                    weight: FontWeight.w600,
                    color: enabled ? color : c.textSubtle,
                  ),
                ),
                if (!enabled) Text(hint, style: AppFonts.panel(size: 11, color: c.textSubtle)),
              ],
            ),
          ),
        ],
      ),
    );
    final r = rules;
    return PopupMenuButton<UserAction>(
      tooltip: 'Actions',
      icon: Icon(Icons.more_vert_rounded, color: c.textMuted),
      onSelected: onSelected,
      itemBuilder: (_) => [
        item(
          UserAction.activity,
          Icons.history_rounded,
          'View Activity Log',
          c.info,
          r.activityEnabled,
          UserActionRules.suspendedHint,
        ),
        item(UserAction.edit, Icons.edit_outlined, 'Edit User', c.action, r.editEnabled, r.editHint),
        if (r.otherAccessVisible)
          item(
            UserAction.otherAccess,
            Icons.visibility_outlined,
            r.user.otherAccessIds.isEmpty ? 'Other Access' : 'Other Access (${r.user.otherAccessIds.length})',
            const Color(0xFF7C3AED),
            r.otherAccessEnabled,
            r.otherAccessHint,
          ),
        r.suspended
            ? item(
                UserAction.toggle,
                Icons.check_circle_outline_rounded,
                'Activate User',
                c.success,
                r.toggleEnabled,
                r.toggleHint,
              )
            : item(
                UserAction.toggle,
                Icons.block_rounded,
                'Suspend User',
                c.danger,
                r.toggleEnabled,
                r.toggleHint,
              ),
        const PopupMenuDivider(),
        item(
          UserAction.delete,
          Icons.delete_outline_rounded,
          'Delete User',
          c.danger,
          r.deleteEnabled,
          r.deleteHint,
        ),
      ],
    );
  }
}

/// Two-step suspend flow: a user whose own "Assign To" is set must have it
/// removed first, then the suspension is confirmed.
class SuspendUserDialog extends StatefulWidget {
  const SuspendUserDialog({super.key, required this.user, required this.repo, this.assigneeName});

  final StaffUser user;
  final UsersRepository repo;

  /// Non-null when the user has an assignee (starts on the "remove assignee" step).
  final String? assigneeName;

  @override
  State<SuspendUserDialog> createState() => _SuspendUserDialogState();
}

class _SuspendUserDialogState extends State<SuspendUserDialog> {
  late bool _assigneeStep = widget.assigneeName != null;
  late String _assignee = (widget.assigneeName ?? '').isEmpty ? 'another staff member' : widget.assigneeName!;
  bool _busy = false;
  String? _error;

  Future<void> _removeAssignee() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final msg = await widget.repo.removeAssignee(widget.user.id);
      if (!mounted) return;
      showSnack(context, msg.isEmpty ? 'Assignee removed successfully.' : msg);
      setState(() => _assigneeStep = false);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Failed to remove assignee.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _suspend() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repo.setUserStatus(widget.user.id, false);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      final data = asJson(e.data);
      if (data['code'] == 'USER_HAS_ASSIGNEE') {
        final a = asJson(asJson(data['details'])['assignedTo']);
        setState(() {
          _assigneeStep = true;
          _assignee = str(a, const ['fullName', 'email'], _assignee);
        });
      } else {
        setState(() => _error = e.message);
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to suspend user.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final body = AppFonts.panel(size: 14, height: 1.45, color: c.textSecondary);
    final name = str(widget.user.raw, const ['fullName']);
    return AlertDialog(
      title: Row(
        children: [
          Icon(
            _assigneeStep ? Icons.warning_amber_rounded : Icons.block_rounded,
            color: _assigneeStep ? c.warning : c.danger,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(_assigneeStep ? 'Cannot Suspend User' : 'Suspend User')),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_assigneeStep) ...[
            Text(
              '$name cannot be suspended because they are assigned to $_assignee. '
              'Only users with an empty Assign To field can be suspended.',
              style: body,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  name,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                ),
                Text('→ Assign To →', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                Pill(_assignee, color: c.action),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Click "Remove Assignee" to clear the Assign To field, then you can suspend the user.',
              style: AppFonts.panel(size: 12, color: c.textMuted),
            ),
          ] else
            Text(
              'Are you sure you want to suspend $name? The user will no longer be able to log in. '
              'While suspended, only Activate and Delete will be available for this account.',
              style: body,
            ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: AppFonts.panel(size: 12.5, color: c.danger)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _assigneeStep ? c.action : c.danger),
          onPressed: _busy ? null : (_assigneeStep ? _removeAssignee : _suspend),
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Text(_assigneeStep ? 'Remove Assignee' : 'Suspend User'),
        ),
      ],
    );
  }
}

// ─── Small building blocks ──────────────────────────────────────────────────

class FormErrorBanner extends StatelessWidget {
  const FormErrorBanner(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.dangerLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.danger.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: c.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: AppFonts.panel(size: 13, color: c.danger)),
          ),
        ],
      ),
    );
  }
}

/// Info / warning callout.
class InfoBanner extends StatelessWidget {
  const InfoBanner(this.message, {super.key, this.icon = Icons.info_outline_rounded, this.color});
  final String message;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final tint = color ?? c.info;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: c.isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: tint),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textSecondary)),
          ),
        ],
      ),
    );
  }
}

class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar(this.name, {super.key, required this.color, this.size = 42});
  final String name;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: c.isDark ? 0.2 : 0.1),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      alignment: Alignment.center,
      child: Text(
        Fmt.initials(name),
        style: AppFonts.panel(size: size * 0.38, weight: FontWeight.w800, color: color),
      ),
    );
  }
}

/// Active / Suspended pill.
class UserStatusPill extends StatelessWidget {
  const UserStatusPill(this.active, {super.key, this.inactiveLabel = 'Suspended'});
  final bool active;
  final String inactiveLabel;

  @override
  Widget build(BuildContext context) => Pill(
    active ? 'Active' : inactiveLabel,
    color: active ? context.panel.success : context.panel.danger,
    dense: true,
  );
}

/// Compact KPI chips row used above lists.
class StatStrip extends StatelessWidget {
  const StatStrip({super.key, required this.items});
  final List<(String label, String value, IconData icon, Color color)> items;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 66,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final (label, value, icon, color) = items[i];
          return SizedBox(
            width: 150,
            child: KpiTile(label: label, value: value, icon: icon, color: color),
          );
        },
      ),
    );
  }
}

/// Shown instead of a page when the action-level permission (create / update)
/// is missing — the web's ModuleProtectedRoute `action=` check.
class ActionDenied extends StatelessWidget {
  const ActionDenied({super.key, required this.title, required this.message});
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
    body: MessageView(icon: Icons.lock_outline_rounded, title: 'Not allowed', message: message),
  );
}

/// Checkable chip used by the multi-select filter sheets.
class MultiChoiceChips extends StatelessWidget {
  const MultiChoiceChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.labelOf,
  });

  final List<String> options;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final String Function(String)? labelOf;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final o in options)
          FilterChip(
            label: Text(labelOf?.call(o) ?? o),
            selected: selected.contains(o),
            selectedColor: c.actionSoft,
            checkmarkColor: c.action,
            onSelected: (on) => onChanged(on ? ({...selected, o}) : ({...selected}..remove(o))),
          ),
      ],
    );
  }
}

/// KPI tile with uppercase label, value, and caption used by the activity log.
class UsersKpi extends StatelessWidget {
  const UsersKpi({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.caption = '',
    this.onTap,
  });

  final String label;
  final String value;
  final String caption;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: c.isDark ? 0.18 : 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: c.textMuted, letterSpacing: 0.3),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: AppFonts.panel(size: 18, weight: FontWeight.w800, color: c.textPrimary, height: 1.2),
                  ),
                ),
                if (caption.isNotEmpty)
                  Text(
                    caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 11, color: c.textMuted),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Pagination bar with range summary, page navigation, and page size menu.
class UsersPager extends StatelessWidget {
  const UsersPager({
    super.key,
    required this.total,
    required this.page,
    required this.pageSize,
    required this.onPage,
    required this.onPageSize,
    this.sizes = const [10, 20, 50, 100],
  });

  final int total;
  final int page;
  final int pageSize;
  final List<int> sizes;
  final ValueChanged<int> onPage;
  final ValueChanged<int> onPageSize;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final count = total <= 0 ? 1 : (total + pageSize - 1) ~/ pageSize;
    final p = page.clamp(1, count);
    final start = total == 0 ? 0 : (p - 1) * pageSize + 1;
    final end = (p * pageSize).clamp(0, total);
    return Row(
      children: [
        Expanded(
          child: Text('$start-$end of $total', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
        ),
        IconButton(
          tooltip: 'Previous page',
          visualDensity: VisualDensity.compact,
          onPressed: p > 1 ? () => onPage(p - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Text('$p / $count', style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary)),
        IconButton(
          tooltip: 'Next page',
          visualDensity: VisualDensity.compact,
          onPressed: p < count ? () => onPage(p + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
        PopupMenuButton<int>(
          tooltip: 'Rows per page',
          initialValue: pageSize,
          onSelected: onPageSize,
          itemBuilder: (_) => [
            for (final s in sizes) PopupMenuItem(value: s, child: Text('$s / page')),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(
              '$pageSize / page',
              style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.action),
            ),
          ),
        ),
      ],
    );
  }
}
