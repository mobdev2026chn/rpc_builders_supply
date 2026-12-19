import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'designation_scope.dart';
import 'role_permissions.dart';
import 'users_models.dart';
import 'users_repository.dart';
import 'users_widgets.dart';

/// Create / edit a role and its permission matrix — the web's `u1`
/// (/admin/erp/user-roles/create, /edit/:id).
///
/// * System roles (SuperAdmin) are locked: every input is disabled and Save
///   is off.
/// * Saving without the roles-tab create / update permission is refused with
///   the web's warning.
/// * Saving keeps only the modules / submodules the designation may use.
class RoleFormScreen extends StatefulWidget {
  const RoleFormScreen({super.key, this.roleId, this.initialDesignation});

  final String? roleId;
  final String? initialDesignation;

  bool get isEdit => roleId != null && roleId!.isNotEmpty;

  @override
  State<RoleFormScreen> createState() => _RoleFormScreenState();
}

class _RoleFormScreenState extends State<RoleFormScreen> {
  late final UsersRepository _repo = UsersRepository.of(context);
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();

  bool _loading = false;
  Object? _loadError;
  bool _saving = false;

  /// Name of the loaded role (`C.name`), for the title and the footer.
  String _savedName = '';
  String _designation = '';
  bool _active = true;
  bool _system = false;
  PermissionMatrix _matrix = PermissionMatrix.blank();
  final Set<String> _expanded = {'dashboard', UserRoleKeys.module, 'crm-sales'};
  String _search = '';
  String _filter = 'ALL';

  @override
  void initState() {
    super.initState();
    if (widget.isEdit) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    } else {
      final d = webNormalizeDesignation(widget.initialDesignation ?? '');
      if (Designations.fixed.contains(d)) {
        _designation = d;
        _matrix.restrictTo(d);
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final role = await _repo.role(widget.roleId!);
      if (!mounted) return;
      final matrix = PermissionMatrix.fromSaved(role.permissions);
      setState(() {
        _system = role.isSystem;
        _savedName = str(role.raw, const ['name']);
        _name.text = _savedName;
        _description.text = role.description;
        _designation = role.designation.isNotEmpty
            ? role.designation
            : (role.isSystem ? webSuperAdminDesignation : '');
        _active = role.isActive;
        _matrix = matrix;
        _expanded
          ..clear()
          ..addAll(matrix.modules.where((m) => PermissionMatrix.hasAccess(m)).map((m) => m.key));
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _changeDesignation(String? d) {
    if (d == null) return;
    setState(() {
      _designation = d;
      _matrix.restrictTo(d);
    });
  }

  void _preset(String kind) {
    if (_system) return;
    setState(() {
      switch (kind) {
        case 'full':
          _matrix = PermissionMatrix.full(_designation);
        case 'read':
          _matrix = PermissionMatrix.readOnly(_designation);
        default:
          _matrix = PermissionMatrix.blank();
      }
    });
    showSnack(context, switch (kind) {
      'full' => 'Full access granted across allowed designation modules.',
      'read' => 'Read permissions granted across allowed designation modules.',
      _ => 'All permissions cleared.',
    });
  }

  String? _validateName(String? raw) {
    final v = (raw ?? '').trim();
    if (v.isEmpty) return 'Please enter a role name';
    if (v.length < 2) return 'Role name must be at least 2 characters';
    if (v.length > 60) return 'Role name cannot exceed 60 characters';
    if (RegExp(r'^super\s*admin$', caseSensitive: false).hasMatch(v)) {
      return 'SuperAdmin is a protected system role';
    }
    return null;
  }

  Future<void> _save(UserRolePerms perms) async {
    if (widget.isEdit && !perms.roleUpdate) {
      showSnack(context, 'You do not have permission to edit roles.');
      return;
    }
    if (!widget.isEdit && !perms.roleCreate) {
      showSnack(context, 'You do not have permission to create roles.');
      return;
    }
    if (!_form.currentState!.validate()) return;
    final name = _name.text.trim();
    if (!_system && _designation.isEmpty) {
      showSnack(context, 'Designation is required for dynamic roles.');
      return;
    }
    if (!_system && !Designations.fixed.contains(_designation)) {
      showSnack(context, 'Please select a valid fixed designation.');
      return;
    }
    final designation = _system ? webSuperAdminDesignation : _designation;
    final body = {
      'name': name,
      'designation': designation,
      'description': _description.text.trim(),
      'isActive': _active,
      'permissions': _matrix.toPayload(designation, system: _system),
    };
    setState(() => _saving = true);
    try {
      if (widget.isEdit) {
        await _repo.updateRole(widget.roleId!, body);
      } else {
        await _repo.createRole(body);
      }
      if (!mounted) return;
      showSnack(context, 'Role "$name" ${widget.isEdit ? 'updated' : 'created'} successfully!');
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message.isEmpty ? 'Failed to save dynamic role.' : e.message);
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to save dynamic role.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String get _title => !widget.isEdit
      ? 'Create New Role'
      : _system
      ? 'System Role Permissions: $_savedName'
      : 'Edit Dynamic Role: $_savedName';

  @override
  Widget build(BuildContext context) {
    final perms = UserRolePerms.of(context);
    final c = context.panel;
    if (widget.isEdit && _loadError != null && _savedName.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const LiveTitle(Text('Edit Role')), flexibleSpace: const AppBarSkyline()),
        body: MessageView(
          icon: Icons.error_outline_rounded,
          title: 'Error Loading Role',
          message: _loadError is ApiException && (_loadError as ApiException).message.isNotEmpty
              ? (_loadError as ApiException).message
              : 'Role could not be found or has been removed.',
          actionLabel: 'Back to Roles Directory',
          onAction: () => Navigator.of(context).pop(),
        ),
      );
    }
    if (widget.isEdit && (_loading || _savedName.isEmpty) && _loadError == null) {
      return Scaffold(
        appBar: AppBar(title: const LiveTitle(Text('Edit Role')), flexibleSpace: const AppBarSkyline()),
        body: const LoadingView(message: 'Loading dynamic role details...'),
      );
    }
    final modules = _matrix.visible(_designation, system: _system, filter: _filter, search: _search);
    final stats = _matrix.stats(_designation, system: _system);
    final locked = _system;
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(_title, maxLines: 2, overflow: TextOverflow.ellipsis)),
        flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: _FooterBar(
        granted: stats.granted,
        total: stats.total,
        caption: _savedName.isNotEmpty ? 'Configuring: $_savedName' : 'Unsaved dynamic role',
        saveLabel: widget.isEdit ? 'Save Permissions' : 'Create Role',
        saving: _saving,
        onCancel: () => Navigator.of(context).pop(),
        onSave: locked ? null : () => _save(perms),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
          children: [
            _HeaderCard(stats: stats, active: widget.isEdit ? _active : null),
            if (_system) ...[
              const SizedBox(height: 12),
              InfoBanner(
                'SuperAdmin System Role\n'
                'SuperAdmin has full bypass access across all modules, submodules, tabs/pages, and operations '
                'in the system. These permissions are permanently locked for safety.',
                icon: Icons.shield_outlined,
                color: c.info,
              ),
            ],
            const SizedBox(height: 12),
            FormSection(
              title: '1. Role Information',
              icon: Icons.badge_outlined,
              children: [
                Text(
                  "Define the dynamic role's identifying name, designation, purpose, and active status.",
                  style: AppFonts.panel(size: 12.5, color: c.textMuted),
                ),
                TextFormField(
                  controller: _name,
                  enabled: !locked,
                  maxLength: 60,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Role Name *',
                    hintText: 'e.g. Sales Executive, Purchase Manager, Site Supervisor',
                    counterText: '',
                    prefixIcon: Icon(Icons.verified_user_outlined, size: 20),
                  ),
                  validator: locked ? null : _validateName,
                ),
                PanelDropdown<String>(
                  key: ValueKey('designation-$_designation-$_system'),
                  label: 'Designation',
                  hint: 'Select fixed designation',
                  value: _designation.isEmpty ? null : _designation,
                  items: _system ? const [webSuperAdminDesignation] : Designations.fixed,
                  icon: Icons.work_outline_rounded,
                  required: !_system,
                  onChanged: locked ? null : _changeDesignation,
                ),
                PanelSwitchTile(
                  label: 'Account Status: ${_active ? 'Active' : 'Inactive'}',
                  subtitle: 'Suspends login privileges when inactive.',
                  value: _active,
                  onChanged: locked ? null : (v) => setState(() => _active = v),
                ),
                PanelTextField(
                  controller: _description,
                  label: 'Role Scope & Responsibilities',
                  hint: 'Describe the operational responsibilities, department, and access boundaries of this '
                      'dynamic role...',
                  icon: Icons.notes_rounded,
                  maxLines: 3,
                  maxLength: 500,
                  enabled: !locked,
                ),
              ],
            ),
            FormSection(
              title: '2. Granular Permission Matrix',
              icon: Icons.security_rounded,
              children: [
                Text(
                  'Grant explicit Read, Create, Update, Delete, and Export permissions across each module, '
                  'submodule, and tab/page.',
                  style: AppFonts.panel(size: 12.5, color: c.textMuted),
                ),
                PanelSearchField(
                  hint: 'Search modules, submodules, or pages...',
                  onChanged: (v) => setState(() => _search = v),
                ),
                ChipFilterBar(
                  options: const ['ALL', 'ACTIVE', 'INACTIVE'],
                  selected: _filter,
                  labelOf: (o) => switch (o) {
                    'ACTIVE' => 'With Access Only',
                    'INACTIVE' => 'No Access Only',
                    _ => 'All Modules',
                  },
                  onSelected: (o) => setState(() => _filter = o),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () => setState(() => _expanded.addAll(_matrix.modules.map((m) => m.key))),
                      child: const Text('Expand All'),
                    ),
                    OutlinedButton(
                      onPressed: () => setState(_expanded.clear),
                      child: const Text('Collapse All'),
                    ),
                    if (!_system) ...[
                      Tooltip(
                        message: 'Grants full Read, Create, Update, Delete access across all modules',
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(foregroundColor: c.action),
                          onPressed: () => _preset('full'),
                          icon: const Icon(Icons.verified_rounded, size: 18),
                          label: const Text('Full Access'),
                        ),
                      ),
                      Tooltip(
                        message: 'Grants Read access across all modules',
                        child: OutlinedButton.icon(
                          onPressed: () => _preset('read'),
                          icon: const Icon(Icons.visibility_outlined, size: 18),
                          label: const Text('Read Only'),
                        ),
                      ),
                      Tooltip(
                        message: 'Clears all permissions across all modules',
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(foregroundColor: c.danger),
                          onPressed: () => _preset('clear'),
                          icon: const Icon(Icons.clear_all_rounded, size: 18),
                          label: const Text('Clear All'),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
            if (modules.isEmpty)
              MessageView(
                icon: Icons.search_off_rounded,
                title: _search.isNotEmpty || _filter != 'ALL'
                    ? 'No modules matched your search or filter criteria'
                    : 'No modules defined in permission hierarchy',
              ),
            for (final (mod, subs) in modules) ...[
              _ModuleCard(
                module: mod,
                subs: subs,
                expanded: _expanded.contains(mod.key),
                locked: locked,
                onExpand: () => setState(() {
                  if (!_expanded.remove(mod.key)) _expanded.add(mod.key);
                }),
                onModuleColumn: (a, v) => setState(() => _matrix.toggleModuleColumn(mod, a, v)),
                onSub: (s, a, v) => setState(() => _matrix.toggleSubmodule(mod, s, a, v)),
                onPage: (s, p, a, v) => setState(() => _matrix.togglePage(mod, s, p, a, v)),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

/// Granted Permissions · Modules with Access · Access Coverage.
class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.stats, required this.active});

  final ({int granted, int total, int activeModules, int totalModules, int percent}) stats;

  /// Active / Inactive tag (edit only).
  final bool? active;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    Widget stat(String label, int value, int total) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
          const SizedBox(height: 2),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$value ',
                  style: AppFonts.panel(size: 18, weight: FontWeight.w800, color: c.textPrimary),
                ),
                TextSpan(
                  text: '/ $total',
                  style: AppFonts.panel(size: 12.5, color: c.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Hierarchical Access Control: Module → Submodule → Tab/Page level with granular CRUD toggles.',
                  style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textMuted),
                ),
              ),
              if (active != null) ...[
                const SizedBox(width: 8),
                Pill(active! ? 'Active' : 'Inactive', color: active! ? c.success : c.textMuted, dense: true),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              stat('Granted Permissions', stats.granted, stats.total),
              stat('Modules with Access', stats.activeModules, stats.totalModules),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: Text('Access Coverage', style: AppFonts.panel(size: 11.5, color: c.textMuted))),
              Text(
                '${stats.percent}%',
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.action),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: stats.percent / 100,
              minHeight: 8,
              backgroundColor: c.bgMuted,
              color: const Color(0xFFEA580C),
            ),
          ),
        ],
      ),
    );
  }
}

/// `${granted} / ${total} Permissions Granted`, Cancel and Save.
class _FooterBar extends StatelessWidget {
  const _FooterBar({
    required this.granted,
    required this.total,
    required this.caption,
    required this.saveLabel,
    required this.saving,
    required this.onCancel,
    required this.onSave,
  });

  final int granted;
  final int total;
  final String caption;
  final String saveLabel;
  final bool saving;
  final VoidCallback onCancel;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      decoration: BoxDecoration(
        color: c.bgCard,
        border: Border(top: BorderSide(color: c.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Pill('$granted / $total Permissions Granted', color: const Color(0xFFEA580C), dense: true),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 11.5, color: c.textMuted),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                      onPressed: onCancel,
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: c.action,
                        minimumSize: const Size.fromHeight(46),
                      ),
                      onPressed: saving ? null : onSave,
                      icon: saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.save_outlined, size: 18),
                      label: Text(saveLabel),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModuleCard extends StatelessWidget {
  const _ModuleCard({
    required this.module,
    required this.subs,
    required this.expanded,
    required this.locked,
    required this.onExpand,
    required this.onModuleColumn,
    required this.onSub,
    required this.onPage,
  });

  final PermNode module;
  final List<PermNode> subs;
  final bool expanded;
  final bool locked;
  final VoidCallback onExpand;
  final void Function(String action, bool value) onModuleColumn;
  final void Function(PermNode sub, String action, bool value) onSub;
  final void Function(PermNode sub, PermNode page, String action, bool value) onPage;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onExpand,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: Row(
                children: [
                  Icon(
                    expanded ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_right_rounded,
                    color: c.textMuted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: module.name,
                            style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          TextSpan(
                            text: '  (${module.key})',
                            style: AppFonts.panel(size: 11.5, color: c.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: _ActionToggles(
              actions: PermissionMatrix.allowedFor(module),
              stateOf: (a) => PermissionMatrix.moduleActionState(module, subs, a),
              onToggle: locked ? null : onModuleColumn,
            ),
          ),
          if (expanded)
            for (final sub in subs)
              _SubmoduleBlock(
                module: module,
                sub: sub,
                locked: locked,
                onAction: (a, v) => onSub(sub, a, v),
                onPage: (p, a, v) => onPage(sub, p, a, v),
              ),
        ],
      ),
    );
  }
}

class _SubmoduleBlock extends StatelessWidget {
  const _SubmoduleBlock({
    required this.module,
    required this.sub,
    required this.locked,
    required this.onAction,
    required this.onPage,
  });

  final PermNode module;
  final PermNode sub;
  final bool locked;
  final void Function(String action, bool value) onAction;
  final void Function(PermNode page, String action, bool value) onPage;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.borderSubtle)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: c.action, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  sub.name,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                ),
              ),
            ],
          ),
          if (sub.children.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _ActionToggles(
                actions: PermissionMatrix.allowedFor(module, sub),
                stateOf: (a) => PermissionMatrix.submoduleActionState(sub, a),
                onToggle: locked ? null : onAction,
              ),
            ),
          for (final page in sub.children)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('↳', style: AppFonts.panel(size: 13, color: c.textSubtle)),
                      const SizedBox(width: 6),
                      Pill('Tab / Page', color: c.textMuted, dense: true),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          page.name,
                          style: AppFonts.panel(size: 12.5, weight: FontWeight.w500, color: c.textSecondary),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _ActionToggles(
                    actions: PermissionMatrix.allowedFor(module, sub, page),
                    stateOf: (a) => page.can(a) ? Tri.on : Tri.off,
                    onToggle: locked ? null : (a, v) => onPage(page, a, v),
                    dense: true,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Read / Create / Update / Delete / Export toggles for one row.
class _ActionToggles extends StatelessWidget {
  const _ActionToggles({
    required this.actions,
    required this.stateOf,
    required this.onToggle,
    this.dense = false,
  });

  final List<String> actions;
  final Tri Function(String action) stateOf;
  final void Function(String action, bool value)? onToggle;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final a in actions)
          Builder(
            builder: (_) {
              final s = stateOf(a);
              final on = s == Tri.on;
              final partial = s == Tri.partial;
              final color = on || partial ? c.action : c.textMuted;
              return Tooltip(
                message: partial ? 'Partially active for ${permissionActionLabel(a)} — click to toggle all' : '',
                child: Semantics(
                  button: true,
                  toggled: on,
                  label: permissionActionLabel(a),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: onToggle == null ? null : () => onToggle!(a, !on),
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: dense ? 8 : 10, vertical: dense ? 4 : 6),
                      decoration: BoxDecoration(
                        color: on
                            ? c.actionSoft
                            : (partial ? c.actionSoft.withValues(alpha: 0.4) : Colors.transparent),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: on || partial ? c.actionBorder : c.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            on
                                ? Icons.check_box_rounded
                                : partial
                                ? Icons.indeterminate_check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: dense ? 14 : 16,
                            color: onToggle == null ? color.withValues(alpha: 0.6) : color,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            permissionActionLabel(a),
                            style: AppFonts.panel(
                              size: dense ? 11 : 12,
                              weight: on ? FontWeight.w700 : FontWeight.w500,
                              color: color,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
