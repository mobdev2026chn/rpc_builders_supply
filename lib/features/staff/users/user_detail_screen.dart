import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/staff_widgets.dart';
import 'activity_log_view.dart';
import 'users_models.dart';
import 'users_repository.dart';
import 'users_widgets.dart';

// The two per-user pop-ups of the web's User & Role Management page, as
// full screens: Staff Activity Log (`gXe`) and Other Access (`bXe`).

/// Role shown on the Staff Activity Log header: the role object's name, a
/// role string that isn't an id, else `roleName`.
String activityRoleLabel(StaffUser u) {
  final role = u.raw['role'];
  final fromRole = role is Map
      ? str(asJson(role), const ['name'])
      : role is String && role.length != 24
      ? role
      : '';
  return fromRole.isNotEmpty ? fromRole : str(u.raw, const ['roleName']);
}

/// Staff the user may be given Other Access to (`p`; also the user form's
/// Subordinates options): active, not the user, not a SuperAdmin or
/// customer, and not already given to someone else or above the user in the
/// access chain. Sorted by full name. [targetId] is empty for a new user.
List<StaffUser> otherAccessOptions(String targetId, List<StaffUser> all) {
  final taken = <String>{};
  final parentByChild = <String, List<String>>{};
  for (final other in all) {
    for (final uid in other.otherAccessIds) {
      if (other.id != targetId) taken.add(uid);
      parentByChild.putIfAbsent(uid, () => []).add(other.id);
    }
  }
  final queue = [targetId];
  final visited = {targetId};
  while (queue.isNotEmpty) {
    final curr = queue.removeAt(0);
    for (final parent in parentByChild[curr] ?? const <String>[]) {
      if (parent.isNotEmpty && visited.add(parent)) {
        taken.add(parent);
        queue.add(parent);
      }
    }
  }
  String name(StaffUser u) => str(u.raw, const ['fullName']);
  return all
      .where((u) => u.id != targetId && u.isActive && !u.isSuperAdmin && !u.isCustomer && !taken.contains(u.id))
      .toList()
    ..sort((a, b) => name(a).toLowerCase().compareTo(name(b).toLowerCase()));
}

// ═══════════════════════════════════════════════════════════════════════════
// Other Access — SuperAdmin only
// ═══════════════════════════════════════════════════════════════════════════

class OtherAccessScreen extends StatefulWidget {
  const OtherAccessScreen({super.key, required this.userId});
  final String userId;

  @override
  State<OtherAccessScreen> createState() => _OtherAccessScreenState();
}

class _OtherAccessScreenState extends State<OtherAccessScreen> {
  late final UsersRepository _repo = UsersRepository.of(context);
  StaffUser? _user;
  Object? _error;
  Set<String> _selected = {};
  List<StaffUser> _options = const [];
  String _search = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final all = await _repo.users();
      StaffUser? user;
      for (final u in all) {
        if (u.id == widget.userId) user = u;
      }
      user ??= await _repo.user(widget.userId);
      if (!mounted) return;
      final options = otherAccessOptions(user.id, all);
      final allowed = options.map((u) => u.id).toSet();
      setState(() {
        _user = user;
        _options = options;
        _selected = user!.otherAccessIds.where(allowed.contains).toSet();
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final msg = await _repo.updateOtherAccess(widget.userId, _selected.toList());
      if (!mounted) return;
      showSnack(context, msg.isEmpty ? 'Other access updated.' : msg);
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        showSnack(context, e is ApiException && e.message.isNotEmpty ? e.message : 'Failed to update other access.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = UserRolePerms.of(context);
    if (!perms.isSuperRole) {
      return const ActionDenied(title: 'Other Access', message: 'Only a SuperAdmin can change Other Access.');
    }
    final user = _user;
    final c = context.panel;
    if (user == null) {
      return Scaffold(
        appBar: AppBar(title: const LiveTitle(Text('Other Access — Staff')), flexibleSpace: const AppBarSkyline()),
        body: _error != null ? MessageView.error(_error!, onRetry: _load) : const LoadingView(),
      );
    }
    final fullName = str(user.raw, const ['fullName']);
    final q = _search.trim().toLowerCase();
    final visible = q.isEmpty
        ? _options
        : _options
              .where(
                (u) => [
                  str(u.raw, const ['fullName']),
                  u.email,
                  str(u.raw, const ['designation']),
                  u.phone,
                ].any((v) => v.toLowerCase().contains(q)),
              )
              .toList();
    final ids = visible.map((u) => u.id).toList();
    final all = ids.isNotEmpty && ids.every(_selected.contains);
    final some = ids.any(_selected.contains);
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text('Other Access — ${fullName.isEmpty ? 'Staff' : fullName}')),
        flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: c.action, minimumSize: const Size.fromHeight(48)),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Save Access'),
                ),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: InfoBanner(
              '${fullName.isEmpty ? 'This user' : fullName} always sees their own records. Select other staff to '
              'also show their leads, customers, RFQs, orders, follow-ups and reports in every module. With no '
              'selection, only their own records are shown.',
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: PanelSearchField(
              hint: 'Search staff by name, email or designation…',
              onChanged: (v) => setState(() => _search = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 16, 0),
            child: Row(
              children: [
                Checkbox(
                  value: all ? true : (some ? null : false),
                  tristate: true,
                  activeColor: c.action,
                  onChanged: ids.isEmpty
                      ? null
                      : (_) => setState(() => all ? _selected.removeAll(ids) : _selected.addAll(ids)),
                ),
                Expanded(
                  child: Text(
                    'Select all ${q.isEmpty ? '' : 'matching'} (${ids.length})',
                    style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ),
                Pill(
                  '${_selected.length} selected',
                  color: _selected.isEmpty ? c.textMuted : const Color(0xFFEA580C),
                  dense: true,
                ),
              ],
            ),
          ),
          Divider(height: 1, color: c.borderSubtle),
          Expanded(
            child: visible.isEmpty
                ? MessageView(
                    icon: Icons.group_off_outlined,
                    title: _options.isEmpty ? 'No other active staff available' : 'No staff match your search',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                    itemCount: visible.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 4),
                    itemBuilder: (_, i) {
                      final u = visible[i];
                      final on = _selected.contains(u.id);
                      final designation = str(u.raw, const ['designation']);
                      return Material(
                        color: on ? const Color(0xFFEA580C).withValues(alpha: 0.07) : Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                          side: BorderSide(
                            color: on ? const Color(0xFFEA580C).withValues(alpha: 0.35) : Colors.transparent,
                          ),
                        ),
                        child: CheckboxListTile(
                          value: on,
                          dense: true,
                          activeColor: c.action,
                          controlAffinity: ListTileControlAffinity.leading,
                          onChanged: (v) =>
                              setState(() => v == true ? _selected.add(u.id) : _selected.remove(u.id)),
                          title: Text(
                            str(u.raw, const ['fullName', 'email']),
                            style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                          ),
                          subtitle: Text(
                            u.email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.panel(size: 11.5, color: c.textMuted),
                          ),
                          secondary: designation.isEmpty
                              ? null
                              : Pill(designation, color: Designations.tagColor(designation), dense: true),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Staff Activity Log
// ═══════════════════════════════════════════════════════════════════════════

class UserActivityScreen extends StatefulWidget {
  const UserActivityScreen({super.key, required this.userId, this.user});

  final String userId;

  /// The user row that was tapped; loaded by id when opened from a link.
  final StaffUser? user;

  @override
  State<UserActivityScreen> createState() => _UserActivityScreenState();
}

class _UserActivityScreenState extends State<UserActivityScreen> {
  late StaffUser? _user = widget.user;

  @override
  void initState() {
    super.initState();
    if (_user == null) WidgetsBinding.instance.addPostFrameCallback((_) => _loadUser());
  }

  Future<void> _loadUser() async {
    try {
      final user = await UsersRepository.of(context).user(widget.userId);
      if (mounted) setState(() => _user = user);
    } catch (_) {
      // The log still loads by id; the header stays hidden.
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = _user;
    return RequireAccess(
      module: UserRoleKeys.module,
      title: 'Staff Activity Log',
      child: Scaffold(
        appBar: AppBar(title: const LiveTitle(Text('Staff Activity Log')), flexibleSpace: const AppBarSkyline()),
        body: ActivityLogView(
          key: ValueKey(widget.userId),
          userId: widget.userId,
          compact: true,
          header: u == null ? null : _UserHeader(u),
        ),
      ),
    );
  }
}

/// Name, email, phone and the designation / role / status tags.
class _UserHeader extends StatelessWidget {
  const _UserHeader(this.user);
  final StaffUser user;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final name = str(user.raw, const ['fullName']);
    final role = activityRoleLabel(user);
    final designation = user.designation;
    Widget meta(IconData icon, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: c.textMuted),
        const SizedBox(width: 4),
        Flexible(child: Text(text, style: AppFonts.panel(size: 12, color: c.textMuted))),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PanelCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEA580C).withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFEA580C).withValues(alpha: 0.22)),
                  ),
                  child: Text(
                    name.isEmpty ? 'U' : name[0].toUpperCase(),
                    style: AppFonts.panel(size: 20, weight: FontWeight.w700, color: const Color(0xFFEA580C)),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isEmpty ? 'Unnamed User' : name,
                        style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 12,
                        runSpacing: 2,
                        children: [
                          if (user.email.isNotEmpty) meta(Icons.mail_outline_rounded, user.email),
                          if (user.phone.isNotEmpty) meta(Icons.phone_outlined, user.phone),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (designation.isNotEmpty || role.isNotEmpty || user.raw.containsKey('isActive')) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (designation.isNotEmpty) Pill(designation, color: const Color(0xFFD46B08), dense: true),
                  if (role.isNotEmpty) Pill(role, color: const Color(0xFF1677FF), dense: true),
                  if (user.raw.containsKey('isActive'))
                    Pill(
                      user.isActive ? 'Active' : 'Suspended',
                      color: user.isActive ? c.success : c.danger,
                      dense: true,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
