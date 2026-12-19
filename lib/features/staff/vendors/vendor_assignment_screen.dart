import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_records_widgets.dart' show CrmKpi;
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'module_kit.dart';
import 'vendor_models.dart';
import 'vendor_repository.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Vendor Assignment Rules — the deployed web page: district-wide and
// district + product category rules, each with round-robin staff. Create /
// edit through "Create Assignment Rule", delete with an impact check that
// asks where the affected vendors go.
// ═══════════════════════════════════════════════════════════════════════════

const _scopeLabels = {'category': 'District + Category', 'district': 'District-Wide'};

class VendorAssignmentScreen extends StatefulWidget {
  const VendorAssignmentScreen({super.key, this.embedded = false});

  /// Shown as the "Vendor Assignment" tab of Vendor Management (web d5
  /// renders B2e with isEmbedded): no app bar of its own.
  final bool embedded;

  @override
  State<VendorAssignmentScreen> createState() => _VendorAssignmentScreenState();
}

class _VendorAssignmentScreenState extends State<VendorAssignmentScreen> {
  late final VendorRepository _repo = VendorRepository.of(context);

  List<DistrictAssignment>? _rows;
  List<StaffOption> _staff = const [];
  Object? _error;
  bool _loading = true;

  String _q = '';
  int _resets = 0;
  List<String> _scopes = const [];
  List<String> _districts = const [];
  List<String> _categories = const [];
  List<String> _users = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait<Object>([
        _repo.districtAssignments(),
        _repo.staffOptions().catchError((_) => <StaffOption>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _rows = results[0] as List<DistrictAssignment>;
        _staff = results[1] as List<StaffOption>;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_rows == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Active staff (no vendor logins) plus every populated assignee, so names
  /// render instead of ids — the web's `staffOptions`.
  List<StaffOption> get _staffOptions {
    final map = <String, StaffOption>{
      for (final s in _staff)
        if (s.raw['isActive'] != false && str(s.raw, const ['userType']) != 'vendor') s.id: s,
    };
    void add(dynamic u) {
      if (u is! Map) return;
      final s = StaffOption(asJson(u));
      if (s.id.isNotEmpty && userNameOf(u).isNotEmpty) map.putIfAbsent(s.id, () => s);
    }

    for (final d in _rows ?? const <DistrictAssignment>[]) {
      d.assignedUsers.forEach(add);
      for (final c in d.categories) {
        c.assignedUsers.forEach(add);
        for (final v in c.vendors) {
          add(v['assignedToUser']);
        }
      }
    }
    final me = context.read<AuthController>().user;
    if (me != null) add(me.raw);
    return map.values.toList();
  }

  List<VendorRule> get _allRules {
    final staff = {for (final s in _staffOptions) s.id: s};
    return VendorRule.fromAssignments(_rows ?? const [], lookup: (id) => staff[id]);
  }

  List<String> get _categoryOptions => {
    for (final d in _rows ?? const <DistrictAssignment>[])
      for (final c in d.categories)
        if (c.category.trim().isNotEmpty) c.category.trim(),
  }.toList()..sort((a, b) => a.compareTo(b));

  bool get _filtered =>
      _q.trim().isNotEmpty || _scopes.isNotEmpty || _districts.isNotEmpty || _categories.isNotEmpty || _users.isNotEmpty;

  List<VendorRule> _apply(List<VendorRule> rules) {
    final q = _q.trim().toLowerCase();
    return rules.where((r) {
      if (_scopes.isNotEmpty && !_scopes.contains(r.ruleType)) return false;
      if (_districts.isNotEmpty && !_districts.contains(r.district)) return false;
      if (_categories.isNotEmpty && !_categories.contains(r.category)) return false;
      if (_users.isNotEmpty && !r.userIds.any(_users.contains)) return false;
      if (q.isEmpty) return true;
      return r.district.toLowerCase().contains(q) ||
          r.category.toLowerCase().contains(q) ||
          r.users.any((u) => u.name.toLowerCase().contains(q) || u.email.toLowerCase().contains(q));
    }).toList();
  }

  void _reset() => setState(() {
    _resets++;
    _q = '';
    _scopes = const [];
    _districts = const [];
    _categories = const [];
    _users = const [];
  });

  Future<void> _openForm({VendorRule? rule}) async {
    final saved = await showPanelSheet<bool>(
      context,
      title: rule == null ? 'Create Vendor Assignment Rule' : 'Edit Vendor Assignment Rule',
      builder: (_) => _RuleForm(
        repo: _repo,
        editing: rule,
        rules: _allRules,
        categories: _categoryOptions,
        staff: _staffOptions,
      ),
    );
    if (saved == true) _load();
  }

  Future<void> _delete(VendorRule rule) async {
    final deleted = await showPanelSheet<bool>(
      context,
      title: 'Delete Assignment Rule',
      builder: (_) => _DeleteRule(repo: _repo, rule: rule, staff: _staffOptions),
    );
    if (deleted == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    final user = context.watch<AuthController>().user;
    const m = ModuleKeys.vendors;
    final canEdit =
        p.isSuperAdmin ||
        p.canCreate(m, 'vendors-list', 'vendor-assignment') ||
        p.canUpdate(m, 'vendors-list', 'vendor-assignment');
    final canRemove =
        p.isSuperAdmin ||
        p.canDelete(m, 'vendors-list', 'vendor-assignment') ||
        p.canUpdate(m, 'vendors-list', 'vendor-assignment');
    final c = context.panel;
    return RequireAccess(
      module: ModuleKeys.vendors,
      title: 'Vendor Assignment',
      child: Scaffold(
        appBar: widget.embedded
            ? null
            : AppBar(
                title: const LiveTitle(Text('Vendor Assignment')),
flexibleSpace: const AppBarSkyline(),
                actions: [
                  IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh_rounded)),
                ],
              ),
        floatingActionButton: canEdit && _rows != null
            ? FloatingActionButton.extended(
                backgroundColor: c.action,
                foregroundColor: Colors.white,
                onPressed: () => _openForm(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Create Assignment Rule'),
              )
            : null,
        body: _rows == null
            ? (_loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: _load))
            : _body(
                superAdmin: p.isSuperAdmin,
                userId: user?.id ?? '',
                userName: user == null ? 'Staff User' : str(user.raw, const ['fullName', 'name'], 'Staff User'),
                canEdit: canEdit,
                canRemove: canRemove,
              ),
      ),
    );
  }

  Widget _body({
    required bool superAdmin,
    required String userId,
    required String userName,
    required bool canEdit,
    required bool canRemove,
  }) {
    final c = context.panel;
    final all = _allRules;
    final mine = !superAdmin && userId.isNotEmpty ? all.where((r) => r.userIds.contains(userId)).toList() : all;
    final rules = _apply(mine);
    final districtRules = mine.where((r) => r.isDistrict).length;
    final vendorsCovered = mine.fold<int>(0, (s, r) => s + r.vendorCount);
    final districts = [
      for (final d in _rows!)
        if (d.district.isNotEmpty) d.district,
    ]..sort();
    final staff = _staffOptions;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
        children: [
          Text(
            'Configure district and product category access rules for vendor visibility and auto-assignment.',
            style: AppFonts.panel(size: 12.5, color: c.textMuted),
          ),
          if (!superAdmin)
            NoticeBanner(
              icon: Icons.info_outline_rounded,
              color: c.info,
              title: 'Personal Assignment View',
              message: 'Logged in as $userName. Showing your assigned districts and product categories.',
            ),
          const SizedBox(height: 12),
          _kpiGrid([
            CrmKpi(
              label: 'Total Rules',
              value: '${mine.length}',
              caption: 'Active district & category rules',
              icon: Icons.rule_rounded,
              color: const Color(0xFF8B5CF6),
            ),
            CrmKpi(
              label: 'District Rules',
              value: '$districtRules',
              caption: 'District-wide staff rules',
              icon: Icons.location_on_outlined,
              color: c.action,
            ),
            CrmKpi(
              label: 'Category Rules',
              value: '${mine.length - districtRules}',
              caption: 'District + product category rules',
              icon: Icons.category_outlined,
              color: const Color(0xFF0891B2),
            ),
            CrmKpi(
              label: 'Vendors Covered',
              value: '$vendorsCovered',
              caption: 'Vendors matched by rules',
              icon: Icons.storefront_outlined,
              color: c.success,
            ),
          ]),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: PanelSearchField(
                  key: ValueKey('rule-search-$_resets'),
                  hint: 'Search district, category, or user…',
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
              const SizedBox(width: 8),
              _ResetButton(onPressed: _filtered ? _reset : null),
            ],
          ),
          const SizedBox(height: 10),
          _FilterGrid(
            children: [
              _FilterTile(
                icon: Icons.layers_outlined,
                tint: const Color(0xFF8B5CF6),
                allLabel: 'All Scopes',
                noun: 'scopes',
                selected: [for (final s in _scopes) _scopeLabels[s] ?? s],
                onTap: () async {
                  final picked = await pickMany(
                    context,
                    title: 'Rule scope',
                    options: _scopeLabels.values.toList(),
                    selected: [for (final s in _scopes) _scopeLabels[s] ?? s],
                  );
                  if (picked == null) return;
                  setState(
                    () => _scopes = [
                      for (final e in _scopeLabels.entries)
                        if (picked.contains(e.value)) e.key,
                    ],
                  );
                },
              ),
              _FilterTile(
                icon: Icons.location_on_outlined,
                tint: c.action,
                allLabel: 'All Districts',
                noun: 'districts',
                selected: _districts,
                onTap: () async {
                  final picked = await pickMany(context, title: 'District', options: districts, selected: _districts);
                  if (picked != null) setState(() => _districts = picked);
                },
              ),
              _FilterTile(
                icon: Icons.category_outlined,
                tint: const Color(0xFF0891B2),
                allLabel: 'All Categories',
                noun: 'categories',
                selected: _categories,
                onTap: () async {
                  final picked = await pickMany(
                    context,
                    title: 'Product category',
                    options: _categoryOptions,
                    selected: _categories,
                  );
                  if (picked != null) setState(() => _categories = picked);
                },
              ),
              if (superAdmin)
                _FilterTile(
                  icon: Icons.person_search_outlined,
                  tint: c.success,
                  allLabel: 'All Assigned Users',
                  noun: 'users',
                  selected: [
                    for (final s in staff)
                      if (_users.contains(s.id)) s.name,
                  ],
                  onTap: () async {
                    final labels = _staffLabels(staff);
                    final picked = await pickMany(
                      context,
                      title: 'Assigned users',
                      options: labels.keys.toList(),
                      selected: [
                        for (final e in labels.entries)
                          if (_users.contains(e.value)) e.key,
                      ],
                    );
                    if (picked != null) setState(() => _users = [for (final l in picked) labels[l]!]);
                  },
                ),
            ],
          ),
          PanelSectionTitle(
            'Vendor Assignment',
            trailing: Pill('${rules.length} ${rules.length == 1 ? 'rule' : 'rules'}', color: c.info, dense: true),
          ),
          if (rules.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: MessageView(
                icon: Icons.assignment_ind_outlined,
                title: _filtered ? 'No matching assignment rules found.' : 'No vendor assignment rules configured yet.',
                message: superAdmin && !_filtered
                    ? 'Click "Create Assignment Rule" to map a district and product category to a staff user.'
                    : null,
              ),
            ),
          for (final r in rules)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _RuleCard(
                rule: r,
                onEdit: canEdit ? () => _openForm(rule: r) : null,
                onDelete: canRemove ? () => _delete(r) : null,
              ),
            ),
        ],
      ),
    );
  }

  Widget _kpiGrid(List<Widget> tiles) => LayoutBuilder(
    builder: (context, box) {
      final w = (box.maxWidth - 8) / 2;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (final t in tiles) SizedBox(width: w, child: t)],
      );
    },
  );
}

/// "Name (Role • Location • email)" → id, the web's staff option labels.
Map<String, String> _staffLabels(List<StaffOption> staff) {
  final out = <String, String>{};
  for (final s in staff) {
    final role = str(s.raw, const ['role.name', 'designation'], 'Staff');
    final place = str(s.raw, const ['location', 'district']);
    var label = '${s.name} ($role${place.isNotEmpty ? ' • $place' : ''}${s.email.isNotEmpty ? ' • ${s.email}' : ''})';
    if (out.containsKey(label)) label = '$label #${s.id}';
    out[label] = s.id;
  }
  return out;
}

String _initials(String name) =>
    name.split(' ').where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join();

/// The filters in rows of two equal tiles; an odd last tile takes the row.
class _FilterGrid extends StatelessWidget {
  const _FilterGrid({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < children.length; i += 2)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
            child: Row(
              children: [
                Expanded(child: children[i]),
                if (i + 1 < children.length) ...[const SizedBox(width: 8), Expanded(child: children[i + 1])],
              ],
            ),
          ),
      ],
    );
  }
}

/// One multi-select filter: tinted icon, the selection ("All Districts",
/// the one picked or "3 districts") and a drop-down arrow. A tile with a
/// selection turns orange.
class _FilterTile extends StatelessWidget {
  const _FilterTile({
    required this.icon,
    required this.tint,
    required this.allLabel,
    required this.noun,
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final Color tint;
  final String allLabel;
  final String noun;
  final List<String> selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final active = selected.isNotEmpty;
    final label = selected.isEmpty
        ? allLabel
        : selected.length == 1
        ? selected.first
        : '${selected.length} $noun';
    return Material(
      color: active ? c.action.withValues(alpha: c.isDark ? 0.16 : 0.07) : c.bgCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: active ? c.action : c.border, width: active ? 1.4 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 50,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 6, 0),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: (active ? c.action : tint).withValues(alpha: c.isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 17, color: active ? c.action : tint),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(
                      size: 12.5,
                      weight: FontWeight.w600,
                      height: 1.2,
                      color: active ? c.action : c.textPrimary,
                    ),
                  ),
                ),
                Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: active ? c.action : c.textSubtle),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The web's Reset button, beside the search; enabled once a filter is set.
class _ResetButton extends StatelessWidget {
  const _ResetButton({required this.onPressed});
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final on = onPressed != null;
    return SizedBox(
      height: 48,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(Icons.refresh_rounded, size: 18, color: on ? c.action : c.textSubtle),
        label: Text(
          'Reset',
          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: on ? c.textPrimary : c.textSubtle),
        ),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          backgroundColor: c.bgCard,
          side: BorderSide(color: on ? c.action : c.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }
}

class _RuleCard extends StatelessWidget {
  const _RuleCard({required this.rule, this.onEdit, this.onDelete});
  final VendorRule rule;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = rule;
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Pill(
                      r.isDistrict ? 'District-Wide' : 'District + Category',
                      color: r.isDistrict ? c.action : const Color(0xFF2563EB),
                      dense: true,
                    ),
                    Pill(
                      '${r.vendorCount} ${r.vendorCount == 1 ? 'Vendor' : 'Vendors'}',
                      color: r.vendorCount > 0 ? c.success : c.textMuted,
                      dense: true,
                    ),
                  ],
                ),
              ),
              if (onEdit != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Edit Assignment Rule',
                  onPressed: onEdit,
                  icon: Icon(Icons.edit_outlined, size: 19, color: c.textSecondary),
                ),
              if (onDelete != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Remove Assignment Rule',
                  onPressed: onDelete,
                  icon: Icon(Icons.delete_outline_rounded, size: 19, color: c.danger),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.location_on_outlined, size: 18, color: c.action),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  r.district,
                  style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
              Pill(
                r.isDistrict ? 'All Categories' : r.category,
                color: r.isDistrict ? c.textMuted : const Color(0xFF0891B2),
                dense: true,
              ),
              const SizedBox(width: 8),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 24, top: 1),
            child: Text(
              r.updatedAt != null ? 'Updated ${Fmt.date(r.updatedAt)}' : 'Tamil Nadu',
              style: AppFonts.panel(size: 11.5, color: c.textMuted),
            ),
          ),
          const SizedBox(height: 8),
          if (r.users.length <= 1)
            Row(
              children: [
                _Avatar(r.users.isEmpty ? r.userNames : r.users.first.name, size: 30),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.users.isEmpty ? r.userNames : r.users.first.name,
                        style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                      ),
                      if (r.users.isNotEmpty &&
                          (r.users.first.designation.isNotEmpty || r.users.first.email.isNotEmpty))
                        Text(
                          r.users.first.designation.isNotEmpty ? r.users.first.designation : r.users.first.email,
                          style: AppFonts.panel(size: 11.5, color: c.textMuted),
                        ),
                    ],
                  ),
                ),
              ],
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < r.users.length; i++)
                  Container(
                    padding: const EdgeInsets.fromLTRB(3, 3, 10, 3),
                    decoration: BoxDecoration(
                      color: c.bgMuted,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: c.borderSubtle),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _Avatar(r.users[i].name, size: 20),
                        const SizedBox(width: 6),
                        Text(
                          '${i + 1}. ${r.users[i].name}',
                          style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textPrimary),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.name, {required this.size});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final text = _initials(name);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.action.withValues(alpha: 0.14), shape: BoxShape.circle),
      child: text.isEmpty
          ? Icon(Icons.person_outline_rounded, size: size * 0.6, color: c.action)
          : Text(
              text,
              style: AppFonts.panel(size: size * 0.38, weight: FontWeight.w700, color: c.action),
            ),
    );
  }
}

// ─── Create / edit rule ──────────────────────────────────────────────────────

class _RuleForm extends StatefulWidget {
  const _RuleForm({
    required this.repo,
    required this.editing,
    required this.rules,
    required this.categories,
    required this.staff,
  });
  final VendorRepository repo;
  final VendorRule? editing;
  final List<VendorRule> rules;
  final List<String> categories;
  final List<StaffOption> staff;

  @override
  State<_RuleForm> createState() => _RuleFormState();
}

class _RuleFormState extends State<_RuleForm> {
  late final VendorRule? _edit = widget.editing;
  late String _scope = _edit == null ? 'category' : _edit.ruleType;
  late List<String> _districts = _edit == null ? [] : [_edit.district];
  late List<String> _categories = _edit == null || _edit.isDistrict ? [] : [_edit.category];
  late List<String> _userIds = _edit == null ? [] : [..._edit.userIds];
  late final Map<String, String> _labels = _staffLabels(widget.staff);
  bool _saving = false;
  String? _error;

  bool get _editing => _edit != null;

  late final Set<String> _taken = {
    for (final r in widget.rules)
      r.isDistrict ? '${r.district.toLowerCase()}::__all__' : '${r.district.toLowerCase()}::${r.category.toLowerCase()}',
  };

  bool _hasDistrictRule(String d) => _taken.contains('${d.toLowerCase()}::__all__');
  bool _hasCategoryRule(String d, String c) => _taken.contains('${d.toLowerCase()}::${c.toLowerCase()}');

  /// Districts still open for the chosen scope.
  List<String> get _districtOptions {
    if (_editing) return [_edit!.district];
    return tamilNaduDistricts
        .where(
          (d) => _scope == 'district'
              ? !_hasDistrictRule(d)
              : widget.categories.isEmpty || widget.categories.any((c) => !_hasCategoryRule(d, c)),
        )
        .toList();
  }

  /// Categories not yet assigned for every chosen district.
  List<String> get _categoryOptions {
    if (_editing) return widget.categories;
    if (_districts.isEmpty) {
      final open = _districtOptions;
      return widget.categories.where((c) => open.isEmpty || open.any((d) => !_hasCategoryRule(d, c))).toList();
    }
    return widget.categories.where((c) => _districts.every((d) => !_hasCategoryRule(d, c))).toList();
  }

  void _setScope(String scope) {
    if (_editing) return;
    setState(() {
      _scope = scope;
      final open = _districtOptions;
      _districts = _districts.where(open.contains).toList();
      if (scope == 'district') _categories = [];
    });
  }

  Future<void> _pickDistricts() async {
    final picked = await pickMany(
      context,
      title: 'District(s)',
      options: _districtOptions,
      selected: _districts,
    );
    if (picked == null) return;
    setState(() {
      _districts = picked;
      if (_scope == 'category' && _categories.isNotEmpty && picked.isNotEmpty) {
        _categories = _categories.where((c) => picked.every((d) => !_hasCategoryRule(d, c))).toList();
      }
    });
  }

  Future<void> _pickCategories() async {
    final picked = await pickMany(
      context,
      title: 'Product Category',
      options: _categoryOptions,
      selected: _categories,
    );
    if (picked != null) setState(() => _categories = picked);
  }

  Future<void> _pickStaff() async {
    final picked = await pickMany(
      context,
      title: 'Assigned Staff (Round-Robin)',
      options: _labels.keys.toList(),
      selected: [
        for (final e in _labels.entries)
          if (_userIds.contains(e.value)) e.key,
      ],
    );
    if (picked != null) setState(() => _userIds = [for (final l in picked) _labels[l]!]);
  }

  Future<void> _save() async {
    if (_districts.isEmpty) return setState(() => _error = 'Please select at least one district.');
    if (_scope == 'category' && _categories.isEmpty) {
      return setState(() => _error = 'Please select at least one product category.');
    }
    if (_userIds.isEmpty) return setState(() => _error = 'Please select at least one staff member.');
    final mode = _editing ? 'upsert' : 'create';
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      var saved = 0;
      if (_scope == 'district') {
        for (final d in _districts) {
          await widget.repo.saveDistrictRule(d, _userIds, mode: mode);
          saved++;
        }
      } else {
        for (final d in _districts) {
          for (final cat in _categories) {
            await widget.repo.saveCategoryRule(d, cat, _userIds, mode: mode);
            saved++;
          }
        }
      }
      if (!mounted) return;
      showSnack(
        context,
        _editing
            ? 'Vendor assignment rule updated successfully.'
            : 'Saved $saved vendor assignment rule(s) successfully.',
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e'.isEmpty ? 'Failed to save assignment rule' : '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    String names(List<String> ids) => [
      for (final s in widget.staff)
        if (ids.contains(s.id)) s.name,
    ].join(', ');
    Widget hint(String text) => Padding(
      padding: const EdgeInsets.only(top: 4, left: 2),
      child: Text(text, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
    );
    final districtOptions = _districtOptions;
    final categoryOptions = _categoryOptions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) FormErrorBox(_error!),
        Text(
          'Assignment Scope',
          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final (value, label, icon) in const [
              ('category', 'District + Product Category', Icons.category_outlined),
              ('district', 'District-wide (All Categories)', Icons.location_on_outlined),
            ])
              ChoiceChip(
                avatar: Icon(icon, size: 16, color: _scope == value ? c.action : c.textMuted),
                label: Text(label),
                selected: _scope == value,
                showCheckmark: false,
                selectedColor: c.action.withValues(alpha: 0.14),
                side: BorderSide(color: _scope == value ? c.action : c.border),
                labelStyle: AppFonts.panel(
                  size: 12.5,
                  weight: FontWeight.w600,
                  color: _scope == value ? c.action : c.textSecondary,
                ),
                onSelected: _editing ? null : (_) => _setScope(value),
              ),
          ],
        ),
        const SizedBox(height: 14),
        PickerField(
          label: 'District(s)',
          value: _districts.join(', '),
          icon: Icons.location_on_outlined,
          hint: districtOptions.isEmpty && !_editing ? 'All districts are fully allocated' : 'Select Tamil Nadu district(s)',
          enabled: !_editing,
          onTap: _pickDistricts,
        ),
        if (!_editing)
          hint(
            _scope == 'category'
                ? 'Districts remain available while at least one product category is unassigned.'
                : 'Only districts without an existing district-wide rule are shown.',
          ),
        if (_scope == 'category') ...[
          const SizedBox(height: 14),
          PickerField(
            label: 'Product Category',
            value: _categories.join(', '),
            icon: Icons.category_outlined,
            hint: categoryOptions.isEmpty && !_editing
                ? 'No unassigned categories left for selected district(s)'
                : 'Select product category',
            enabled: !_editing,
            onTap: _pickCategories,
          ),
          if (!_editing) hint('Only product categories not yet assigned for the selected district(s) are shown.'),
        ],
        const SizedBox(height: 14),
        PickerField(
          label: 'Assigned Staff (Round-Robin)',
          value: names(_userIds),
          icon: Icons.groups_outlined,
          hint: 'Select staff member(s)',
          onTap: _pickStaff,
        ),
        hint('Select one or multiple staff members. Vendors matching this rule are distributed in round-robin order.'),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: c.action),
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_outlined, size: 18),
                label: Text(_editing ? 'Update Rule' : 'Save Rule'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ─── Delete rule ─────────────────────────────────────────────────────────────

class _DeleteRule extends StatefulWidget {
  const _DeleteRule({required this.repo, required this.rule, required this.staff});
  final VendorRepository repo;
  final VendorRule rule;
  final List<StaffOption> staff;

  @override
  State<_DeleteRule> createState() => _DeleteRuleState();
}

class _DeleteRuleState extends State<_DeleteRule> {
  Json? _impact;
  bool _checking = true;
  bool _deleting = false;
  String? _error;
  List<String> _reassign = [];

  VendorRule get _rule => widget.rule;
  int get _affected => numOr(_impact ?? const {}, const ['affectedVendorCount']).toInt();

  /// Staff other than the rule's own (all staff when that leaves nobody).
  List<StaffOption> get _options {
    final others = widget.staff.where((s) => !_rule.userIds.contains(s.id)).toList();
    return others.isNotEmpty ? others : widget.staff;
  }

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final impact = await widget.repo.ruleImpact(
        ruleType: _rule.ruleType,
        district: _rule.district,
        category: _rule.isDistrict ? null : _rule.category,
      );
      if (mounted) setState(() => _impact = impact);
    } catch (e) {
      if (mounted) showSnack(context, '$e'.isEmpty ? 'Failed to check assigned vendors' : '$e');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _pickStaff() async {
    final labels = _staffLabels(_options);
    final picked = await pickMany(
      context,
      title: 'Reassign Affected Vendors To',
      options: labels.keys.toList(),
      selected: [
        for (final e in labels.entries)
          if (_reassign.contains(e.value)) e.key,
      ],
    );
    if (picked != null) setState(() => _reassign = [for (final l in picked) labels[l]!]);
  }

  Future<void> _delete() async {
    if (_affected > 0 && _reassign.isEmpty) {
      setState(() => _error = 'Please select at least one staff member to reassign the affected vendors');
      return;
    }
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      final msg = await widget.repo.deleteRule(
        ruleType: _rule.ruleType,
        district: _rule.district,
        category: _rule.isDistrict ? null : _rule.category,
        reassignToUserIds: _affected > 0 ? _reassign : null,
      );
      if (!mounted) return;
      showSnack(
        context,
        msg.isNotEmpty
            ? msg
            : _rule.isDistrict
            ? 'Removed district rule for ${_rule.district}.'
            : 'Removed rule for ${_rule.district} → ${_rule.category}.',
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e'.isEmpty ? 'Failed to remove assignment rule' : '$e');
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (_checking) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Column(
          children: [
            const CircularProgressIndicator(strokeWidth: 2.5),
            const SizedBox(height: 12),
            Text('Checking assigned vendors for this rule...', style: AppFonts.panel(size: 13, color: c.textMuted)),
          ],
        ),
      );
    }
    final preview = asJsonList(_impact?['vendorsPreview']);
    final names = [
      for (final v in preview)
        '${str(v, const ['companyName'], 'Vendor')}'
            '${str(v, const ['vendorId']).isNotEmpty ? ' (${str(v, const ['vendorId'])})' : ''}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) FormErrorBox(_error!),
        Text.rich(
          TextSpan(
            style: AppFonts.panel(size: 13.5, color: c.textSecondary),
            children: [
              const TextSpan(text: 'Rule: '),
              TextSpan(
                text: _rule.district,
                style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
              ),
              TextSpan(text: ' (${_rule.isDistrict ? 'District-Wide' : _rule.category})'),
            ],
          ),
        ),
        if (_affected > 0) ...[
          NoticeBanner(
            icon: Icons.warning_amber_rounded,
            color: c.warning,
            title: '$_affected vendor(s) are currently assigned through this rule',
            message:
                'Select replacement staff member(s) to reassign these vendors before deleting this assignment rule.'
                '${names.isNotEmpty ? '\nVendors: ${names.join(', ')}${_affected > names.length ? '…' : ''}' : ''}',
          ),
          const SizedBox(height: 14),
          PickerField(
            label: 'Reassign Affected Vendors To',
            value: [
              for (final s in widget.staff)
                if (_reassign.contains(s.id)) s.name,
            ].join(', '),
            icon: Icons.groups_outlined,
            hint: 'Select replacement staff member(s) for reassignment',
            onTap: _pickStaff,
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 2),
            child: Text(
              'Select one or multiple staff members. Multiple staff members will receive the affected vendors in round-robin order.',
              style: AppFonts.panel(size: 11.5, color: c.textMuted),
            ),
          ),
        ] else ...[
          const SizedBox(height: 10),
          Text(
            'No vendors are currently assigned through this rule. Deleting it will restore '
            '${_rule.isDistrict ? '${_rule.district} (District-Wide)' : '${_rule.district} → ${_rule.category}'} '
            'availability for future rules.',
            style: AppFonts.panel(size: 13, color: c.textSecondary, height: 1.4),
          ),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _deleting ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: c.danger),
                onPressed: _deleting ? null : _delete,
                child: _deleting
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(_affected > 0 ? 'Reassign & Delete Rule' : 'Delete Rule'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
