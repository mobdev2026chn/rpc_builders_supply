import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import '../../../../widgets/common.dart';
import '../../../../widgets/motion.dart';
import '../../orders/order_widgets.dart' show DateRangeChip;
import '../../staff_nav.dart';
import '../../users/users_export.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'hr_settings_forms.dart';
import 'hr_settings_models.dart';
import 'hr_settings_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// HR Settings (web: HrSettings.jsx at /admin/erp/hr/settings) — GET
// /hr/settings. Active-template banner, the filter bar (search, From–To
// dates, "Filter Data" conditions, Reset) and three tabs: Shift Templates
// (apply / edit / delete), Branch Settings and Holiday Settings (add / edit
// / delete in sheets). Export CSV / Excel of the open tab.
// ═══════════════════════════════════════════════════════════════════════════

const _description =
    'Unified Shift Templates — configure Shift, Attendance, Leave, Permission, '
    'Deductions & Holidays in one template and apply.';

class HrSettingsScreen extends StatefulWidget {
  const HrSettingsScreen({super.key});

  @override
  State<HrSettingsScreen> createState() => _HrSettingsScreenState();
}

class _HrSettingsScreenState extends State<HrSettingsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this)..addListener(_onTab);
  HrSettingsData? _data;
  Object? _error;
  bool _fetching = false;

  // FilterDataBar state, shared by the three tabs.
  String _search = '';
  DateTimeRange? _range;
  List<SettingsCondition> _conditions = const [];
  int _filterGeneration = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _onTab() {
    if (!_tabs.indexIsChanging && mounted) setState(() {});
  }

  /// `useGetHrSettingsQuery()` + `hydrateHrSettingsFromApi`.
  Future<void> _load() async {
    setState(() => _fetching = true);
    try {
      final json = await HrRepository.of(context).hrSettings();
      if (!mounted) return;
      setState(() {
        _data = HrSettingsData.from(json, _data);
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_data == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  /// `if (res?.data) hydrateHrSettingsFromApi(res.data)`, then the refetch
  /// the RTK tag invalidation triggers.
  void _hydrate(Json res) {
    final data = res['data'];
    if (data is Map && mounted) {
      setState(() => _data = HrSettingsData.from(asJson(data), _data));
    }
    _load();
  }

  // ─── Shift templates ────────────────────────────────────────────────────────

  Future<void> _openTemplate([ShiftTemplate? t]) async {
    final saved = t == null
        ? await context.push<bool>('/staff/hr/settings/templates/new')
        : await context.push<bool>('/staff/hr/settings/templates/${Uri.encodeComponent(t.key)}/edit');
    if (saved == true && mounted) _load();
  }

  Future<void> _apply(ShiftTemplate t) async {
    try {
      final res = await HrRepository.of(context).applyShiftTemplate(t.key);
      if (!mounted) return;
      showSnack(
        context,
        'Applied "${t.templateName}" — Shift, Attendance, Leave, Permission, Deductions & Holidays synced.',
      );
      _hydrate(res);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to apply shift template.');
    }
  }

  Future<void> _deleteTemplate(ShiftTemplate t) async {
    final ok = await confirmAction(
      context,
      title: 'Delete Shift Template',
      message: 'Delete "${t.templateName}"?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      final res = await HrRepository.of(context).deleteShiftTemplate(t.key);
      if (!mounted) return;
      showSnack(context, 'Deleted "${t.templateName}".');
      _hydrate(res);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to delete shift template.');
    }
  }

  // ─── Branches ───────────────────────────────────────────────────────────────

  Future<void> _openBranch([HrBranch? b]) async {
    final data = _data;
    if (data == null) return;
    final result = await showPanelSheet<SettingsSaveResult>(
      context,
      title: b == null ? 'Add Branch' : 'Edit Branch — ${b.branchName}',
      builder: (_) => BranchForm(settings: data, editing: b),
    );
    if (result == null || !mounted) return;
    showSnack(context, result.message);
    _hydrate(result.response);
  }

  Future<void> _deleteBranch(HrBranch b) async {
    final ok = await confirmAction(
      context,
      title: 'Delete Branch',
      message: 'Delete "${b.branchName}"?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      final res = await HrRepository.of(context).deleteBranch(b.key);
      if (!mounted) return;
      showSnack(context, 'Deleted branch "${b.branchName}".');
      _hydrate(res);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to delete branch.');
    }
  }

  // ─── Holidays ───────────────────────────────────────────────────────────────

  Future<void> _openHoliday([HrHoliday? h]) async {
    final data = _data;
    if (data == null) return;
    final result = await showPanelSheet<SettingsSaveResult>(
      context,
      title: h == null ? 'Add Holiday' : 'Edit Holiday — ${h.holidayName}',
      builder: (_) => HolidayForm(settings: data, editing: h),
    );
    if (result == null || !mounted) return;
    showSnack(context, result.message);
    _hydrate(result.response);
  }

  Future<void> _deleteHoliday(HrHoliday h) async {
    final ok = await confirmAction(
      context,
      title: 'Delete Holiday',
      message: 'Delete "${h.holidayName}"?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      final res = await HrRepository.of(context).deleteHoliday(h.key);
      if (!mounted) return;
      showSnack(context, 'Deleted "${h.holidayName}".');
      _hydrate(res);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to delete holiday.');
    }
  }

  // ─── Filters ────────────────────────────────────────────────────────────────

  List<ShiftTemplate> get _templates =>
      filterTemplates(_data?.templates ?? const [], search: _search, range: _range, conditions: _conditions);

  List<HrBranch> get _branches =>
      filterBranches(_data?.branches ?? const [], search: _search, range: _range, conditions: _conditions);

  List<HrHoliday> get _holidays => filterHolidays(_data?.holidays ?? const [], search: _search, range: _range);

  void _reset() => setState(() {
    _search = '';
    _range = null;
    _conditions = const [];
    _filterGeneration++;
  });

  Future<void> _openConditions() async {
    final picked = await showPanelSheet<List<SettingsCondition>>(
      context,
      title: 'Filter Data',
      builder: (_) => FilterConditionsSheet(initial: _conditions),
    );
    if (picked != null && mounted) setState(() => _conditions = picked);
  }

  // ─── Export ─────────────────────────────────────────────────────────────────

  /// `handleExport` of the open tab (same columns and file names).
  Future<void> _export(bool csv) async {
    final format = csv ? 'CSV' : 'EXCEL';
    final active = _data?.activeTemplateId ?? '';
    switch (_tabs.index) {
      case 2:
        final rows = _holidays;
        final saved = await saveTableExport<HrHoliday>(
          csv: csv,
          fileBase: 'hr-holiday-settings',
          columns: [
            ('Holiday ID', (h) => h.holidayId),
            ('Holiday Name', (h) => h.holidayName),
            ('Start Date', (h) => h.holidayDate),
            ('End Date', (h) => h.endOrStart),
            ('Days', (h) => jsText(jsOr(h.raw['totalDays'], 1))),
            ('Holiday Type', (h) => h.holidayType),
            ('Branch', (h) => h.district.isNotEmpty ? h.district : h.branchName),
            ('Description', (h) => h.description),
            ('Status', (h) => h.status.isEmpty ? 'Active' : h.status),
          ],
          rows: rows,
        );
        if (saved && mounted) {
          showSnack(context, 'Exported ${rows.length} holiday(s) as $format.');
        }
      case 1:
        final rows = _branches;
        final saved = await saveTableExport<HrBranch>(
          csv: csv,
          fileBase: 'hr-branch-settings',
          columns: [
            ('Branch ID', (b) => b.branchId),
            ('Branch Name', (b) => b.branchName),
            ('District', (b) => b.district),
            ('Full Address', (b) => b.fullAddress),
            ('Latitude', (b) => jsText(b.latitude)),
            ('Longitude', (b) => jsText(b.longitude)),
            ('Allowed Radius (m)', (b) => jsText(b.raw['allowedRadiusMeters'])),
            ('Google Maps URL', (b) => b.locationUrl),
            ('Status', (b) => b.status),
          ],
          rows: rows,
        );
        if (saved && mounted) {
          showSnack(context, 'Exported ${rows.length} branch(es) as $format.');
        }
      default:
        final rows = _templates;
        final saved = await saveTableExport<ShiftTemplate>(
          csv: csv,
          fileBase: 'hr-shift-templates',
          columns: [
            ('Template ID', (t) => t.templateId),
            ('Template Name', (t) => t.templateName),
            ('Shift Name', (t) => t.shiftName),
            ('Shift Code', (t) => t.shiftCode),
            ('Timing', (t) => '${t.startTime} - ${t.endTime}'),
            ('Grace (Mins)', (t) => jsText(t.raw['graceTimeMinutes'])),
            ('Break (Mins)', (t) => jsText(t.raw['breakDurationMinutes'])),
            ('Standard Hours', (t) => jsText(t.raw['standardWorkingHours'])),
            (
              'Leave Policies',
              (t) => [
                for (final l in t.leavePolicies) '${jsText(l['leaveCode'])}:${jsText(l['annualQuota'])}d',
              ].join(', '),
            ),
            ('Permission Limit', (t) => '${t.maxHoursPerPermission}h/req, ${t.maxHoursPerMonth}h/mo'),
            ('Allow Geolocation', (t) => t.allowGeolocation ? 'Yes' : 'No'),
            ('Allow Selfie', (t) => t.allowSelfie ? 'Yes' : 'No'),
            ('Holidays Count', (t) => '${asJsonList(t.raw['holidays']).length}'),
            ('Applied', (t) => t.raw['id'] != null && '${t.raw['id']}' == active ? 'Yes' : 'No'),
          ],
          rows: rows,
        );
        if (saved && mounted) {
          showSnack(context, 'Exported ${rows.length} shift template(s) as $format.');
        }
    }
  }

  // ─── Build ──────────────────────────────────────────────────────────────────

  Widget? _fab(bool canCreate) {
    if (!canCreate || _data == null) return null;
    final (label, onTap) = switch (_tabs.index) {
      1 => ('Add Branch', () => _openBranch()),
      2 => ('Add Holiday', () => _openHoliday()),
      _ => ('Create Shift Template', () => _openTemplate()),
    };
    return FloatingActionButton.extended(
      backgroundColor: context.panel.action,
      foregroundColor: Colors.white,
      onPressed: onTap,
      icon: const Icon(Icons.add_rounded),
      label: Text(label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    final canCreate = p.canCreate(ModuleKeys.hr, HrKeys.settings);
    final canUpdate = p.canUpdate(ModuleKeys.hr, HrKeys.settings);
    final canDelete = p.canDelete(ModuleKeys.hr, HrKeys.settings);
    final data = _data;
    return RequireAccess(
      module: ModuleKeys.hr,
      submodule: HrKeys.settings,
      title: 'HR Settings',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('HR Settings')),
          flexibleSpace: const AppBarSkyline(),
          actions: [ExportMenuButton(onExport: _export, enabled: data != null)],
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(
                icon: const Icon(Icons.schedule_rounded, size: 18),
                iconMargin: const EdgeInsets.only(bottom: 2),
                text: 'Shift Templates (${data?.templates.length ?? 0})',
              ),
              Tab(
                icon: const Icon(Icons.place_outlined, size: 18),
                iconMargin: const EdgeInsets.only(bottom: 2),
                text: 'Branch Settings (${data?.branches.length ?? 0})',
              ),
              Tab(
                icon: const Icon(Icons.calendar_month_outlined, size: 18),
                iconMargin: const EdgeInsets.only(bottom: 2),
                text: 'Holiday Settings (${data?.holidays.length ?? 0})',
              ),
            ],
          ),
        ),
        floatingActionButton: _fab(canCreate),
        body: data == null
            ? (_error == null ? const LoadingView() : MessageView.error(_error!, onRetry: _load))
            : TabBarView(
                controller: _tabs,
                children: [
                  PagedCardList<ShiftTemplate>(
                    items: _templates,
                    loading: _fetching,
                    onRefresh: _load,
                    header: _header(data),
                    empty: const TableEmpty(icon: Icons.schedule_rounded, title: 'No shift templates configured'),
                    itemBuilder: (context, t) => _TemplateCard(
                      template: t,
                      applied: t.isApplied(data.activeTemplateId),
                      onApply: canUpdate ? () => _apply(t) : null,
                      onEdit: canUpdate ? () => _openTemplate(t) : null,
                      onDelete: canDelete ? () => _deleteTemplate(t) : null,
                    ),
                  ),
                  PagedCardList<HrBranch>(
                    items: _branches,
                    loading: _fetching,
                    onRefresh: _load,
                    header: _header(data),
                    empty: const TableEmpty(icon: Icons.place_outlined, title: 'No branches configured'),
                    itemBuilder: (context, b) => _BranchCard(
                      branch: b,
                      onEdit: canUpdate ? () => _openBranch(b) : null,
                      onDelete: canDelete ? () => _deleteBranch(b) : null,
                    ),
                  ),
                  PagedCardList<HrHoliday>(
                    items: _holidays,
                    loading: _fetching,
                    onRefresh: _load,
                    header: _header(data),
                    empty: const TableEmpty(icon: Icons.calendar_month_outlined, title: 'No holidays configured'),
                    itemBuilder: (context, h) => _HolidayCard(
                      holiday: h,
                      onEdit: canUpdate ? () => _openHoliday(h) : null,
                      onDelete: canDelete ? () => _deleteHoliday(h) : null,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  /// The page description, the applied-template banner and the filter bar
  /// (above the tabs on the web).
  List<Widget> _header(HrSettingsData data) {
    final c = context.panel;
    final active = data.activeTemplate;
    return [
      Text(_description, style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textMuted)),
      if (active != null) _ActiveTemplateBanner(template: active, holidays: data.commonHolidayCount),
      _FilterBar(
        key: ValueKey('filters-$_filterGeneration'),
        search: _search,
        range: _range,
        conditionCount: _conditions.length,
        onSearch: (v) => setState(() => _search = v),
        onRange: (r) => setState(() => _range = r),
        onConditions: _openConditions,
        onReset: _reset,
      ),
    ];
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Banner + filter bar
// ═══════════════════════════════════════════════════════════════════════════

/// The success Alert: "Applied Template: …", the shift tag and the counts.
class _ActiveTemplateBanner extends StatelessWidget {
  const _ActiveTemplateBanner({required this.template, required this.holidays});
  final ShiftTemplate template;
  final int holidays;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final t = template;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: c.success.withValues(alpha: c.isDark ? 0.14 : 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.success.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_circle_outline_rounded, size: 18, color: c.success),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Applied Template: ${t.templateName}',
                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
                const SizedBox(height: 6),
                Pill('${t.shiftName} (${t.startTime} – ${t.endTime})', color: tagBlue),
                const SizedBox(height: 6),
                Text(
                  '${t.leavePolicies.length} Leave Rules · Max ${t.maxHoursPerMonth}h/mo Permission · '
                  '${t.fineSlabs.length} Fine Slabs · $holidays Common Holidays',
                  style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// FilterDataBar: search, the From–To date picker, the conditions button
/// (with its count) and Reset.
class _FilterBar extends StatefulWidget {
  const _FilterBar({
    super.key,
    required this.search,
    required this.range,
    required this.conditionCount,
    required this.onSearch,
    required this.onRange,
    required this.onConditions,
    required this.onReset,
  });

  final String search;
  final DateTimeRange? range;
  final int conditionCount;
  final ValueChanged<String> onSearch;
  final ValueChanged<DateTimeRange?> onRange;
  final VoidCallback onConditions;
  final VoidCallback onReset;

  @override
  State<_FilterBar> createState() => _FilterBarState();
}

class _FilterBarState extends State<_FilterBar> {
  late final _controller = TextEditingController(text: widget.search);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final hasConditions = widget.conditionCount > 0;
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _controller,
            builder: (context, value, _) => TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              onChanged: widget.onSearch,
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search shift template name, shift code...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: value.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _controller.clear();
                          widget.onSearch('');
                        },
                      ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: DateRangeChip(range: widget.range, label: 'From Date – To Date', onChanged: widget.onRange),
                ),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: 'Filter Data (Advanced Conditions)',
                child: Badge(
                  isLabelVisible: hasConditions,
                  label: Text('${widget.conditionCount}'),
                  backgroundColor: c.action,
                  child: hasConditions
                      ? IconButton.filled(
                          style: IconButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                          onPressed: widget.onConditions,
                          icon: const Icon(Icons.filter_alt_rounded, size: 20),
                        )
                      : IconButton.outlined(
                          onPressed: widget.onConditions,
                          icon: const Icon(Icons.filter_alt_outlined, size: 20),
                        ),
                ),
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                onPressed: widget.onReset,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Reset'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Row cards
// ═══════════════════════════════════════════════════════════════════════════

/// A labelled cell with a muted second line (Shift Timing, Permission Rules…).
class _Cell extends StatelessWidget {
  const _Cell(this.label, this.value, {this.sub});
  final String label;
  final String value;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: c.textSubtle),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
        ),
        if (sub != null) Text(sub!, style: AppFonts.panel(size: 11, color: c.textMuted)),
      ],
    );
  }
}

/// Edit / delete icon buttons of a row (the web's Actions column).
class _RowActions extends StatelessWidget {
  const _RowActions({this.onEdit, this.onDelete});
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onEdit != null)
          IconButton(
            tooltip: 'Edit',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.edit_outlined, size: 19),
            onPressed: onEdit,
          ),
        if (onDelete != null)
          IconButton(
            tooltip: 'Delete',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.delete_outline_rounded, size: 19, color: c.danger),
            onPressed: onDelete,
          ),
      ],
    );
  }
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({required this.template, required this.applied, this.onApply, this.onEdit, this.onDelete});
  final ShiftTemplate template;
  final bool applied;
  final VoidCallback? onApply;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final t = template;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SettingsIdText(t.templateId),
              const Spacer(),
              if (applied) const Pill('Applied', color: tagGreen, dense: true),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            t.templateName,
            style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
          ),
          Text('${t.shiftName} (${t.shiftCode})', style: AppFonts.panel(size: 12, color: c.textMuted)),
          const SizedBox(height: 10),
          CardFieldGrid(
            children: [
              _Cell(
                'Shift Timing',
                '${t.startTime} – ${t.endTime}',
                sub: 'Grace ${jsText(t.raw['graceTimeMinutes'])}m · Break ${jsText(t.raw['breakDurationMinutes'])}m',
              ),
              _Cell(
                'Permission Rules',
                '${t.maxHoursPerPermission}h / req · ${t.maxHoursPerMonth}h / mo',
                sub: 'Max ${t.maxRequestsPerMonth} req/mo',
              ),
              _Cell('Deduction & Fine', t.lateArrivalDeductionMode, sub: '${t.fineSlabs.length} fine slab(s)'),
              _Cell(
                'Attendance Checks',
                'Location: ${t.allowGeolocation ? 'Yes' : 'No'} · Selfie: ${t.allowSelfie ? 'Yes' : 'No'}',
              ),
            ],
          ),
          if (t.leaveTags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Leave Policies',
              style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: c.textSubtle),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [for (final tag in t.leaveTags) Pill(tag, color: tagBlue, dense: true)],
            ),
          ],
          if (onApply != null || onEdit != null || onDelete != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                if (onApply != null)
                  applied
                      ? OutlinedButton.icon(
                          onPressed: null,
                          icon: const Icon(Icons.bolt_rounded, size: 18),
                          label: const Text('Active'),
                        )
                      : FilledButton.icon(
                          onPressed: onApply,
                          style: FilledButton.styleFrom(
                            backgroundColor: applyGreen,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                          ),
                          icon: const Icon(Icons.bolt_rounded, size: 18),
                          label: const Text('Apply'),
                        ),
                const Spacer(),
                _RowActions(onEdit: onEdit, onDelete: onDelete),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _BranchCard extends StatelessWidget {
  const _BranchCard({required this.branch, this.onEdit, this.onDelete});
  final HrBranch branch;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final b = branch;
    final url = b.locationUrl;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SettingsIdText(b.branchId),
              const SizedBox(width: 8),
              Pill(b.status, color: settingStatusColor(b.status), dense: true),
              const Spacer(),
              _RowActions(onEdit: onEdit, onDelete: onDelete),
            ],
          ),
          Text(
            b.branchName,
            style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
          ),
          if (b.district.isNotEmpty) Text(b.district, style: AppFonts.panel(size: 12, color: c.textMuted)),
          const SizedBox(height: 10),
          CardField('Location / Full Address', b.fullAddress.isEmpty ? '—' : b.fullAddress),
          const SizedBox(height: 8),
          CardFieldGrid(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Coordinates (Lat, Lng)',
                    style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: c.textSubtle),
                  ),
                  const SizedBox(height: 1),
                  Text(b.coordinatesText, style: AppFonts.mono(size: 12, color: c.textPrimary)),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Radius',
                    style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: c.textSubtle),
                  ),
                  const SizedBox(height: 2),
                  Pill(b.radiusText, color: tagBlue, dense: true),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Map URL',
                    style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: c.textSubtle),
                  ),
                  const SizedBox(height: 1),
                  if (url.isEmpty)
                    Text('—', style: AppFonts.panel(size: 13, color: c.textPrimary))
                  else
                    InkWell(
                      onTap: () async {
                        final uri = Uri.tryParse(url);
                        if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
                          if (context.mounted) {
                            showSnack(context, 'Could not open the map link');
                          }
                        }
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.link_rounded, size: 15, color: c.info),
                          const SizedBox(width: 4),
                          Text(
                            'Open Map',
                            style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.info),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HolidayCard extends StatelessWidget {
  const _HolidayCard({required this.holiday, this.onEdit, this.onDelete});
  final HrHoliday holiday;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final h = holiday;
    final date = h.dateCell;
    final status = h.status.isEmpty ? 'Active' : h.status;
    final type = h.holidayType.isEmpty ? 'National Holiday' : h.holidayType;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SettingsIdText(h.holidayId),
              const SizedBox(width: 8),
              Pill(status, color: settingStatusColor(status), dense: true),
              const Spacer(),
              _RowActions(onEdit: onEdit, onDelete: onDelete),
            ],
          ),
          Text(
            h.holidayName,
            style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
          ),
          if (h.description.isNotEmpty) Text(h.description, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.event_outlined, size: 15, color: c.textMuted),
                  const SizedBox(width: 4),
                  Text(
                    date.text,
                    style: AppFonts.panel(size: 13, weight: FontWeight.w500, color: c.textPrimary),
                  ),
                ],
              ),
              if (date.days != null) Pill('${date.days} Days', color: tagOrange, dense: true),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pill(type, color: holidayTypeColor(h.holidayType), dense: true),
              Pill(h.branchLabel, color: tagBlue, dense: true),
            ],
          ),
        ],
      ),
    );
  }
}
