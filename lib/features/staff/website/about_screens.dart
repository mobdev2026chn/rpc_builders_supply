import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'about_api.dart';
import 'website_common.dart';
import '../../../widgets/web_dropdown.dart';

// About Us management (AdminAboutUs.jsx): Legacy overview, milestones and
// divisions, managing directors, employees and prestigious projects — one tab
// per section with create / edit / delete.

/// Rights for one About Us section. Employees and projects are also guarded by
/// other submodules on the backend (`hr-management/hr-staff` and
/// `website-services`), so those are combined to avoid guaranteed 403s.
class _SectionPerms {
  const _SectionPerms(this.canCreate, this.canUpdate, this.canDelete);
  final bool canCreate;
  final bool canUpdate;
  final bool canDelete;
}

class WebsiteAboutScreen extends StatefulWidget {
  const WebsiteAboutScreen({super.key});

  @override
  State<WebsiteAboutScreen> createState() => _WebsiteAboutScreenState();
}

class _WebsiteAboutScreenState extends State<WebsiteAboutScreen> {
  late final AboutRepository _repo = AboutRepository(context.read<ApiClient>());

  final _overviewKey = GlobalKey<AsyncBuilderState<AboutOverview>>();
  final _milestonesKey = GlobalKey<WebsiteAsyncListState<AboutMilestone>>();
  final _divisionsKey = GlobalKey<WebsiteAsyncListState<AboutDivision>>();
  final _directorsKey = GlobalKey<WebsiteAsyncListState<AboutDirector>>();
  final _employeesKey = GlobalKey<WebsiteAsyncListState<AboutEmployee>>();
  final _projectsKey = GlobalKey<WebsiteAsyncListState<AboutProject>>();

  Future<bool> _push(Widget page) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => page));
    return saved == true;
  }

  Future<void> _openMilestone([AboutMilestone? item]) async {
    if (await _push(_MilestoneForm(repo: _repo, item: item))) await _milestonesKey.currentState?.reload();
  }

  Future<void> _openDivision([AboutDivision? item]) async {
    if (await _push(_DivisionForm(repo: _repo, item: item))) await _divisionsKey.currentState?.reload();
  }

  Future<void> _openDirector([AboutDirector? item]) async {
    if (await _push(_DirectorForm(repo: _repo, item: item))) await _directorsKey.currentState?.reload();
  }

  Future<void> _openEmployee([AboutEmployee? item]) async {
    if (await _push(_EmployeeForm(repo: _repo, item: item))) await _employeesKey.currentState?.reload();
  }

  Future<void> _openProject([AboutProject? item]) async {
    if (await _push(_ProjectForm(repo: _repo, item: item))) await _projectsKey.currentState?.reload();
  }

  List<CardAction> _actions(
    _SectionPerms perms, {
    required VoidCallback onEdit,
    required String confirmTitle,
    required String confirmMessage,
    required String success,
    required Future<void> Function() delete,
    required Future<void> Function() reload,
  }) {
    // Web: antd Popconfirm "Remove …" with okText "Remove", then a toast.
    Future<void> remove() async {
      final ok = await confirmAction(
        context,
        title: confirmTitle,
        message: confirmMessage,
        confirmLabel: 'Remove',
        destructive: true,
      );
      if (!ok || !mounted) return;
      if (await runAction(context, delete, success: success)) await reload();
    }

    return [
      if (perms.canUpdate) CardAction('Edit', Icons.edit_outlined, onEdit),
      if (perms.canDelete) CardAction('Delete', Icons.delete_outline_rounded, remove, destructive: true),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final about = WebsitePerms.of(context, WebsiteSub.about);
    final services = WebsitePerms.of(context, WebsiteSub.services);
    final p = staffPermissions(context);
    final base = _SectionPerms(about.canCreate, about.canUpdate, about.canDelete);
    final employeesPerms = _SectionPerms(
      about.canCreate && p.canCreate('hr-management', 'hr-staff'),
      about.canUpdate && p.canUpdate('hr-management', 'hr-staff'),
      about.canDelete && p.canDelete('hr-management', 'hr-staff'),
    );
    final projectsPerms = _SectionPerms(
      about.canCreate && services.canCreate,
      about.canUpdate && services.canUpdate,
      about.canDelete && services.canDelete,
    );

    return RequireAccess(
      module: kWebsiteModule,
      submodule: WebsiteSub.about,
      title: 'About Us',
      child: WebsiteTabbedPage(
        title: 'About Us',
        tabs: [
          WebsiteTab(
            label: 'Overview',
            icon: Icons.info_outline_rounded,
            child: _KeepAlive(child: _overviewTab(base)),
          ),
          WebsiteTab(
            label: 'Milestones',
            icon: Icons.timeline_rounded,
            fabLabel: base.canCreate ? 'Add Milestone' : null,
            onFab: base.canCreate ? () => _openMilestone() : null,
            child: _KeepAlive(child: _milestonesTab(base)),
          ),
          WebsiteTab(
            label: 'Divisions',
            icon: Icons.apps_rounded,
            fabLabel: base.canCreate ? 'Add Division' : null,
            onFab: base.canCreate ? () => _openDivision() : null,
            child: _KeepAlive(child: _divisionsTab(base)),
          ),
          WebsiteTab(
            label: 'Managing Directors',
            icon: Icons.workspace_premium_outlined,
            fabLabel: base.canCreate ? 'Add Director' : null,
            onFab: base.canCreate ? () => _openDirector() : null,
            child: _KeepAlive(child: _directorsTab(base)),
          ),
          WebsiteTab(
            label: 'Employees',
            icon: Icons.groups_outlined,
            fabLabel: employeesPerms.canCreate ? 'Add Employee' : null,
            onFab: employeesPerms.canCreate ? () => _openEmployee() : null,
            child: _KeepAlive(child: _employeesTab(employeesPerms)),
          ),
          WebsiteTab(
            label: 'Prestigious Projects',
            icon: Icons.apartment_rounded,
            fabLabel: projectsPerms.canCreate ? 'Add Project' : null,
            onFab: projectsPerms.canCreate ? () => _openProject() : null,
            child: _KeepAlive(child: _projectsTab(projectsPerms)),
          ),
        ],
      ),
    );
  }

  // ── Overview ──────────────────────────────────────────────────────────────

  Widget _overviewTab(_SectionPerms perms) {
    return AsyncBuilder<AboutOverview>(
      key: _overviewKey,
      load: _repo.overview,
      builder: (context, overview, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
          children: [
            _OverviewCard(
              repo: _repo,
              overview: overview,
              canEdit: overview.isNew ? perms.canCreate : perms.canUpdate,
              onSaved: reload,
            ),
          ],
        ),
      ),
    );
  }

  // ── Milestones ────────────────────────────────────────────────────────────

  Widget _milestonesTab(_SectionPerms perms) {
    return WebsiteAsyncList<AboutMilestone>(
      key: _milestonesKey,
      load: _repo.milestones,
      emptyIcon: Icons.timeline_rounded,
      emptyTitle: 'No milestones yet',
      itemBuilder: (context, m, reload) => WebsiteItemCard(
        title: m.year,
        subtitle: m.description,
        imageUrl: m.image,
        icon: Icons.timeline_rounded,
        onTap: perms.canUpdate ? () => _openMilestone(m) : null,
        actions: _actions(
          perms,
          onEdit: () => _openMilestone(m),
          confirmTitle: 'Remove Milestone',
          confirmMessage: 'Remove the ${m.year} milestone?',
          success: 'Milestone removed successfully.',
          delete: () => _repo.deleteMilestone(m.id),
          reload: reload,
        ),
      ),
    );
  }

  // ── Divisions ─────────────────────────────────────────────────────────────

  Widget _divisionsTab(_SectionPerms perms) {
    return WebsiteAsyncList<AboutDivision>(
      key: _divisionsKey,
      load: _repo.divisions,
      emptyIcon: Icons.apps_rounded,
      emptyTitle: 'No divisions yet',
      itemBuilder: (context, d, reload) {
        final c = context.panel;
        return WebsiteItemCard(
          title: d.title,
          subtitle: d.tagline,
          leading: _IconBox(icon: aboutDivisionIcon(d.icon)),
          onTap: perms.canUpdate ? () => _openDivision(d) : null,
          body: d.points.isEmpty
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final point in d.points)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Icon(Icons.check_circle_outline_rounded, size: 14, color: c.success),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(point, style: AppFonts.panel(size: 12.5, color: c.textSecondary)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
          actions: _actions(
            perms,
            onEdit: () => _openDivision(d),
            confirmTitle: 'Remove Division',
            confirmMessage: 'Remove "${d.title}"?',
            success: 'Division removed successfully.',
            delete: () => _repo.deleteDivision(d.id),
            reload: reload,
          ),
        );
      },
    );
  }

  // ── Directors ─────────────────────────────────────────────────────────────

  Widget _directorsTab(_SectionPerms perms) {
    return WebsiteAsyncList<AboutDirector>(
      key: _directorsKey,
      load: _repo.directors,
      emptyIcon: Icons.workspace_premium_outlined,
      emptyTitle: 'No managing directors yet',
      itemBuilder: (context, d, reload) => WebsiteItemCard(
        title: d.name,
        subtitle: d.role,
        imageUrl: d.image,
        icon: Icons.person_outline_rounded,
        onTap: perms.canUpdate ? () => _openDirector(d) : null,
        body: _ContactLines(
          lines: [
            (RpcIcons.mail, d.email),
            (RpcIcons.call, d.phone),
          ],
        ),
        actions: _actions(
          perms,
          onEdit: () => _openDirector(d),
          confirmTitle: 'Remove Director',
          confirmMessage: 'Remove ${d.name}?',
          success: 'Managing director removed successfully.',
          delete: () => _repo.deleteDirector(d.id),
          reload: reload,
        ),
      ),
    );
  }

  // ── Employees ─────────────────────────────────────────────────────────────

  Widget _employeesTab(_SectionPerms perms) {
    return WebsiteAsyncList<AboutEmployee>(
      key: _employeesKey,
      load: _repo.employees,
      emptyIcon: Icons.groups_outlined,
      emptyTitle: 'No employees yet',
      header: (context, all, _) =>
          PanelSectionTitle('Employees (${all.length})', padding: const EdgeInsets.fromLTRB(2, 4, 2, 10)),
      itemBuilder: (context, e, reload) => WebsiteItemCard(
        title: e.name,
        subtitle: e.role,
        imageUrl: e.image,
        icon: Icons.person_outline_rounded,
        onTap: perms.canUpdate ? () => _openEmployee(e) : null,
        pills: [if (e.expertise.isNotEmpty) Pill(e.expertise, color: const Color(0xFF2563EB), dense: true)],
        body: _ContactLines(lines: [(RpcIcons.mail, e.email)]),
        actions: _actions(
          perms,
          onEdit: () => _openEmployee(e),
          confirmTitle: 'Remove Employee',
          confirmMessage: 'Remove ${e.name}?',
          success: 'Employee removed successfully.',
          delete: () => _repo.deleteEmployee(e.id),
          reload: reload,
        ),
      ),
    );
  }

  // ── Projects ──────────────────────────────────────────────────────────────

  Widget _projectsTab(_SectionPerms perms) {
    return WebsiteAsyncList<AboutProject>(
      key: _projectsKey,
      load: _repo.projects,
      emptyIcon: Icons.apartment_rounded,
      emptyTitle: 'No projects yet',
      itemBuilder: (context, p, reload) => WebsiteItemCard(
        title: p.title,
        subtitle: p.location.isEmpty ? '—' : p.location,
        imageUrl: p.image,
        icon: Icons.apartment_rounded,
        thumbSize: 72,
        onTap: perms.canUpdate ? () => _openProject(p) : null,
        actions: _actions(
          perms,
          onEdit: () => _openProject(p),
          confirmTitle: 'Remove Project',
          confirmMessage: 'Remove "${p.title}"?',
          success: 'Project removed successfully.',
          delete: () => _repo.deleteProject(p.id),
          reload: reload,
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Shared pieces
// ═══════════════════════════════════════════════════════════════════════════

/// Material icon for the website's division icon names (lucide on the web).
IconData aboutDivisionIcon(String name) => switch (name) {
  'ClipboardCheck' => Icons.fact_check_outlined,
  'FlaskConical' => Icons.science_outlined,
  'ShieldCheck' => Icons.verified_user_outlined,
  'Boxes' => Icons.inventory_2_outlined,
  'Factory' => Icons.factory_outlined,
  'Wrench' => Icons.build_outlined,
  'HardHat' => Icons.engineering_outlined,
  'Leaf' => Icons.eco_outlined,
  'Warehouse' => Icons.warehouse_outlined,
  'MapPin' => Icons.location_on_outlined,
  _ => Icons.inventory_2_outlined,
};

/// Keeps a tab's list (and its scroll / loaded data) alive while switching tabs.
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});
  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _IconBox extends StatelessWidget {
  const _IconBox({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: c.action.withValues(alpha: c.isDark ? 0.18 : 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.actionBorder),
      ),
      child: Icon(icon, color: c.action, size: 26),
    );
  }
}

/// Icon + text lines (email, phone, experience…), skipping empty values.
class _ContactLines extends StatelessWidget {
  const _ContactLines({required this.lines});
  final List<(IconData, String)> lines;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final visible = lines.where((l) => l.$2.trim().isNotEmpty).toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (icon, text) in visible)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              children: [
                Icon(icon, size: 14, color: c.textSubtle),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Photo picked in a form: the stored URL or a newly picked file. Like the
/// web, an image can be uploaded or replaced but not cleared.
class _PhotoState {
  _PhotoState(this.existing);
  final String existing;
  PickedUpload? picked;

  bool get hasImage => picked != null || existing.isNotEmpty;

  AboutPhoto toPhoto() => AboutPhoto(picked: picked, keepUrl: existing);
}

class _PhotoField extends StatelessWidget {
  const _PhotoField({required this.label, required this.state, required this.onChanged});
  final String label;
  final _PhotoState state;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return SingleImageField(
      label: label,
      existingUrl: state.existing,
      picked: state.picked,
      onPicked: (file) {
        state.picked = file;
        onChanged();
      },
    );
  }
}

/// Web forms check their required fields on Save and show one message.
bool _missing(BuildContext context, List<TextEditingController> required, String message) {
  if (required.every((c) => c.text.trim().isNotEmpty)) return false;
  showSnack(context, message);
  return true;
}

/// Saves through [action] with the standard snack / error handling, then
/// closes the form with `true` so the list refreshes.
Future<void> _submit(
  State state,
  void Function(bool saving) setSaving,
  Future<void> Function() action,
  String success,
) async {
  setSaving(true);
  final ok = await runAction(state.context, action, success: success);
  if (!state.mounted) return;
  setSaving(false);
  if (ok) Navigator.of(state.context).pop(true);
}

/// The fields of one web modal, in a single card.
class _FormCard extends StatelessWidget {
  const _FormCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return PanelCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: children),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Overview (web: "Company Overview" card, read-only until Edit)
// ═══════════════════════════════════════════════════════════════════════════

class _OverviewCard extends StatefulWidget {
  const _OverviewCard({required this.repo, required this.overview, required this.canEdit, required this.onSaved});
  final AboutRepository repo;
  final AboutOverview overview;
  final bool canEdit;
  final Future<void> Function() onSaved;

  @override
  State<_OverviewCard> createState() => _OverviewCardState();
}

class _OverviewCardState extends State<_OverviewCard> {
  final _eyebrow = TextEditingController();
  final _title = TextEditingController();
  final _overview = TextEditingController();
  final _strengths = TextEditingController();
  final _vision = TextEditingController();
  bool _editing = false;
  bool _saving = false;
  bool _saved = false;
  Timer? _savedTimer;

  @override
  void initState() {
    super.initState();
    _fill();
  }

  @override
  void didUpdateWidget(_OverviewCard old) {
    super.didUpdateWidget(old);
    if (!_editing) _fill();
  }

  @override
  void dispose() {
    _savedTimer?.cancel();
    for (final c in [_eyebrow, _title, _overview, _strengths, _vision]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill() {
    final o = widget.overview;
    _eyebrow.text = o.eyebrow;
    _title.text = o.title;
    _overview.text = o.companyOverview;
    _strengths.text = o.coreStrengths;
    _vision.text = o.visionStatement;
  }

  void _edit() => setState(() {
    _fill();
    _editing = true;
    _saved = false;
  });

  void _cancel() => setState(() {
    _fill();
    _editing = false;
    _saved = false;
  });

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => widget.repo.saveOverview(
        id: widget.overview.id,
        eyebrow: _eyebrow.text,
        title: _title.text,
        companyOverview: _overview.text,
        coreStrengths: _strengths.text,
        visionStatement: _vision.text,
      ),
      success: 'Overview saved successfully!',
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) {
        _editing = false;
        _saved = true;
      }
    });
    if (!ok) return;
    _savedTimer?.cancel();
    _savedTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _saved = false);
    });
    await widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Company Overview',
                  style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
              if (_saved) ...[Pill('Saved', color: c.success, dense: true), const SizedBox(width: 6)],
              if (_editing) ...[
                OutlinedButton.icon(
                  onPressed: _saving ? null : _cancel,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: const Text('Cancel'),
                ),
                const SizedBox(width: 6),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.save_outlined, size: 18),
                  label: const Text('Save'),
                ),
              ] else if (widget.canEdit)
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                  onPressed: _edit,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit'),
                ),
            ],
          ),
          PanelTextField(controller: _eyebrow, label: 'Eyebrow', hint: 'Enter eyebrow text', enabled: _editing),
          PanelTextField(controller: _title, label: 'Title', hint: 'Enter title', enabled: _editing),
          PanelTextField(
            controller: _overview,
            label: 'Company overview paragraphs (leave a blank line between paragraphs)',
            hint: 'Enter company overview...',
            maxLines: 6,
            enabled: _editing,
          ),
          PanelTextField(
            controller: _strengths,
            label: 'Core strengths',
            hint: 'Enter core strengths...',
            maxLines: 3,
            enabled: _editing,
          ),
          PanelTextField(
            controller: _vision,
            label: 'Vision statement',
            hint: 'Enter vision statement...',
            maxLines: 3,
            enabled: _editing,
          ),
          if (!_editing && widget.canEdit)
            Row(
              children: [
                Icon(Icons.edit_outlined, size: 14, color: c.textMuted),
                const SizedBox(width: 6),
                const Expanded(child: HintText('Click the "Edit" button to make changes')),
              ],
            ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Forms (web modals "New …" / "Edit …")
// ═══════════════════════════════════════════════════════════════════════════

class _MilestoneForm extends StatefulWidget {
  const _MilestoneForm({required this.repo, this.item});
  final AboutRepository repo;
  final AboutMilestone? item;

  @override
  State<_MilestoneForm> createState() => _MilestoneFormState();
}

class _MilestoneFormState extends State<_MilestoneForm> {
  final _formKey = GlobalKey<FormState>();
  late final _year = TextEditingController(text: widget.item?.year ?? '');
  late final _description = TextEditingController(text: widget.item?.description ?? '');
  late final _photo = _PhotoState(widget.item?.image ?? '');
  bool _saving = false;

  @override
  void dispose() {
    _year.dispose();
    _description.dispose();
    super.dispose();
  }

  void _save() {
    if (_missing(context, [_year, _description], 'Please add a year and description before saving.')) return;
    final isNew = widget.item == null;
    _submit(
      this,
      (v) => setState(() => _saving = v),
      () => widget.repo.saveMilestone(
        id: widget.item?.id,
        year: _year.text.trim(),
        description: _description.text.trim(),
        photo: _photo.toPhoto(),
      ),
      isNew ? 'Milestone added!' : 'Milestone updated!',
    );
  }

  @override
  Widget build(BuildContext context) {
    return WebsiteFormPage(
      title: widget.item == null ? 'New Milestone' : 'Edit Milestone',
      formKey: _formKey,
      saving: _saving,
      onSubmit: _save,
      children: [
        _FormCard(
          children: [
            _PhotoField(label: 'Image', state: _photo, onChanged: () => setState(() {})),
            PanelTextField(controller: _year, label: 'Year *', hint: 'e.g. 2026'),
            PanelTextField(
              controller: _description,
              label: 'Description *',
              maxLines: 4,
              hint: 'Enter milestone description',
            ),
          ],
        ),
      ],
    );
  }
}

class _DivisionForm extends StatefulWidget {
  const _DivisionForm({required this.repo, this.item});
  final AboutRepository repo;
  final AboutDivision? item;

  @override
  State<_DivisionForm> createState() => _DivisionFormState();
}

class _DivisionFormState extends State<_DivisionForm> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.item?.title ?? '');
  late final _tagline = TextEditingController(text: widget.item?.tagline ?? '');
  late final _points = TextEditingController(text: (widget.item?.points ?? const []).join('\n'));
  late String _icon = widget.item?.icon ?? 'Boxes';
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _tagline.dispose();
    _points.dispose();
    super.dispose();
  }

  void _save() {
    if (_missing(context, [_title, _tagline], 'Please add a title and tagline before saving.')) return;
    final points = _points.text.split('\n').map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
    final isNew = widget.item == null;
    _submit(
      this,
      (v) => setState(() => _saving = v),
      () => widget.repo.saveDivision(
        id: widget.item?.id,
        icon: _icon,
        title: _title.text.trim(),
        tagline: _tagline.text.trim(),
        points: points,
      ),
      isNew ? 'Division added!' : 'Division updated!',
    );
  }

  @override
  Widget build(BuildContext context) {
    return WebsiteFormPage(
      title: widget.item == null ? 'New Division' : 'Edit Division',
      formKey: _formKey,
      saving: _saving,
      onSubmit: _save,
      children: [
        _FormCard(
          children: [
            WebDropdownField<String>(
              initialValue: _icon,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Icon'),
              items: [
                for (final name in [...aboutDivisionIcons, if (!aboutDivisionIcons.contains(_icon)) _icon])
                  DropdownMenuItem(
                    value: name,
                    child: Row(
                      children: [Icon(aboutDivisionIcon(name), size: 18), const SizedBox(width: 10), Text(name)],
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _icon = v ?? _icon),
            ),
            PanelTextField(controller: _title, label: 'Title *', hint: 'Enter division title'),
            PanelTextField(controller: _tagline, label: 'Tagline *', hint: 'Enter division tagline'),
            PanelTextField(
              controller: _points,
              label: 'Bullet points (one per line)',
              maxLines: 4,
              hint: 'Enter bullet points...',
            ),
          ],
        ),
      ],
    );
  }
}

class _DirectorForm extends StatefulWidget {
  const _DirectorForm({required this.repo, this.item});
  final AboutRepository repo;
  final AboutDirector? item;

  @override
  State<_DirectorForm> createState() => _DirectorFormState();
}

class _DirectorFormState extends State<_DirectorForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item?.name ?? '');
  late final _role = TextEditingController(text: widget.item?.role ?? 'Managing Director');
  late final _email = TextEditingController(text: widget.item?.email ?? '');
  late final _phone = TextEditingController(text: widget.item?.phone ?? '');
  late final _experience = TextEditingController(text: widget.item?.experience ?? '');
  late final _location = TextEditingController(text: widget.item?.location ?? '');
  late final _photo = _PhotoState(widget.item?.image ?? '');
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _role, _email, _phone, _experience, _location]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (_missing(context, [_name, _email], 'Please add a name and email before saving.')) return;
    final isNew = widget.item == null;
    _submit(
      this,
      (v) => setState(() => _saving = v),
      () => widget.repo.saveDirector(
        id: widget.item?.id,
        name: _name.text.trim(),
        role: _role.text.trim(),
        email: _email.text.trim(),
        phone: _phone.text.trim(),
        experience: _experience.text.trim(),
        location: _location.text.trim(),
        photo: _photo.toPhoto(),
      ),
      isNew ? 'Managing director added!' : 'Managing director updated!',
    );
  }

  @override
  Widget build(BuildContext context) {
    return WebsiteFormPage(
      title: widget.item == null ? 'New Managing Director' : 'Edit Managing Director',
      formKey: _formKey,
      saving: _saving,
      onSubmit: _save,
      children: [
        _FormCard(
          children: [
            _PhotoField(label: 'Photo', state: _photo, onChanged: () => setState(() {})),
            PanelTextField(controller: _name, label: 'Name *', hint: 'Enter name'),
            PanelTextField(controller: _role, label: 'Role', hint: 'Enter role'),
            PanelTextField(
              controller: _email,
              label: 'Email *',
              hint: 'Enter email',
              icon: RpcIcons.mail,
              keyboardType: TextInputType.emailAddress,
            ),
            PanelTextField(
              controller: _phone,
              label: 'Phone',
              hint: 'Enter phone',
              icon: RpcIcons.call,
              keyboardType: TextInputType.phone,
            ),
            PanelTextField(controller: _experience, label: 'Experience', hint: 'e.g. 25+ Years Experience'),
            PanelTextField(
              controller: _location,
              label: 'Location',
              hint: 'Enter location',
              icon: Icons.location_on_outlined,
            ),
          ],
        ),
      ],
    );
  }
}

class _EmployeeForm extends StatefulWidget {
  const _EmployeeForm({required this.repo, this.item});
  final AboutRepository repo;
  final AboutEmployee? item;

  @override
  State<_EmployeeForm> createState() => _EmployeeFormState();
}

class _EmployeeFormState extends State<_EmployeeForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item?.name ?? '');
  late final _role = TextEditingController(text: widget.item?.role ?? '');
  late final _expertise = TextEditingController(text: widget.item?.expertise ?? '');
  late final _experience = TextEditingController(text: widget.item?.experience ?? '');
  late final _email = TextEditingController(text: widget.item?.email ?? '');
  late final _phone = TextEditingController(text: widget.item?.phone ?? '');
  late final _photo = _PhotoState(widget.item?.image ?? '');
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _role, _expertise, _experience, _email, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (_missing(context, [_name, _role], 'Please add a name and role before saving.')) return;
    final isNew = widget.item == null;
    _submit(
      this,
      (v) => setState(() => _saving = v),
      () => widget.repo.saveEmployee(
        id: widget.item?.id,
        name: _name.text.trim(),
        role: _role.text.trim(),
        expertise: _expertise.text.trim(),
        experience: _experience.text.trim(),
        email: _email.text.trim(),
        phone: _phone.text.trim(),
        photo: _photo.toPhoto(),
      ),
      isNew ? 'Employee added!' : 'Employee updated!',
    );
  }

  @override
  Widget build(BuildContext context) {
    return WebsiteFormPage(
      title: widget.item == null ? 'New Employee' : 'Edit Employee',
      formKey: _formKey,
      saving: _saving,
      onSubmit: _save,
      children: [
        _FormCard(
          children: [
            _PhotoField(label: 'Photo', state: _photo, onChanged: () => setState(() {})),
            PanelTextField(controller: _name, label: 'Name *', hint: 'Enter name'),
            PanelTextField(controller: _role, label: 'Role *', hint: 'Enter role'),
            PanelTextField(
              controller: _expertise,
              label: 'Department / Expertise',
              hint: 'e.g. Accounts, Sales, Admin',
            ),
            PanelTextField(controller: _experience, label: 'Experience', hint: 'e.g. 5+ years'),
            PanelTextField(
              controller: _email,
              label: 'Email',
              hint: 'Enter email',
              icon: RpcIcons.mail,
              keyboardType: TextInputType.emailAddress,
            ),
            PanelTextField(
              controller: _phone,
              label: 'Phone',
              hint: 'Enter phone',
              icon: RpcIcons.call,
              keyboardType: TextInputType.phone,
            ),
          ],
        ),
      ],
    );
  }
}

class _ProjectForm extends StatefulWidget {
  const _ProjectForm({required this.repo, this.item});
  final AboutRepository repo;
  final AboutProject? item;

  @override
  State<_ProjectForm> createState() => _ProjectFormState();
}

class _ProjectFormState extends State<_ProjectForm> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.item?.title ?? '');
  late final _location = TextEditingController(text: widget.item?.location ?? '');
  late final _photo = _PhotoState(widget.item?.image ?? '');
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    super.dispose();
  }

  void _save() {
    if (_title.text.trim().isEmpty || !_photo.hasImage) {
      showSnack(context, 'Please add a title and an image before saving.');
      return;
    }
    final isNew = widget.item == null;
    _submit(
      this,
      (v) => setState(() => _saving = v),
      () => widget.repo.saveProject(
        id: widget.item?.id,
        title: _title.text.trim(),
        location: _location.text.trim(),
        // The web form has no description field but sends the stored one back.
        description: widget.item?.description ?? '',
        photo: _photo.toPhoto(),
      ),
      isNew ? 'Project added!' : 'Project updated!',
    );
  }

  @override
  Widget build(BuildContext context) {
    return WebsiteFormPage(
      title: widget.item == null ? 'New Project' : 'Edit Project',
      formKey: _formKey,
      saving: _saving,
      onSubmit: _save,
      children: [
        _FormCard(
          children: [
            _PhotoField(label: 'Image *', state: _photo, onChanged: () => setState(() {})),
            const HintText('Landscape, 4:3 works well.'),
            PanelTextField(controller: _title, label: 'Title *', hint: 'Enter project title'),
            PanelTextField(
              controller: _location,
              label: 'Location',
              hint: 'e.g. Erode, Tamil Nadu',
              icon: Icons.location_on_outlined,
            ),
          ],
        ),
      ],
    );
  }
}
