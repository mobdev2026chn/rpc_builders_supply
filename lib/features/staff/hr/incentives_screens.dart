import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../users/users_export.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'attendance_screen.dart' show findEmployee;
import 'hr_models.dart';
import 'hr_repository.dart';
import 'hr_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Incentives & Performance: the live web's `d6e` (route erp/hr/incentives).
// Four KPI cards, tabs "Staff Incentive Claims & Records" (GET /hr/incentives,
// month + status filters) and "Incentive Scheme Rules"
// (GET /hr/incentives/rules), each with Export / Refresh / create and the
// row menu (Edit / Delete or "View Only").
// ═══════════════════════════════════════════════════════════════════════════

/// `se`: claims matching the status and month filters.
List<IncentiveClaim> incentiveClaimsFiltered(
  List<IncentiveClaim> rows, {
  required String month,
  required String status,
}) => rows
    .where((r) => (status == 'All' || r.status == status) && (month == 'All' || r.month == month))
    .toList();

/// `ce`: the KPI row, over every loaded claim (month filter only) and the rules.
class IncentiveKpis {
  IncentiveKpis(List<IncentiveClaim> claims, int ruleCount)
    : totalAmount = _sum(claims),
      approvedAmount = _sum(claims.where((r) => r.status == 'Approved' || r.status == 'Disbursed')),
      pendingAmount = _sum(claims.where((r) => r.status == 'Pending Approval')),
      activeRules = ruleCount;

  final num totalAmount;
  final num approvedAmount;
  final num pendingAmount;
  final int activeRules;

  static num _sum(Iterable<IncentiveClaim> rows) => rows.fold<num>(0, (s, r) => s + r.incentiveAmount);
}

/// Reward Rate column: `${rateValue}%` for Percentage, else `₹${rateValue}`.
String incentiveRateText(IncentiveRule r) {
  final v = r.raw['rateValue'];
  final text = v is num ? (v % 1 == 0 ? v.toInt().toString() : v.toString()) : '${v ?? 'undefined'}';
  return str(r.raw, const ['rateType']) == 'Percentage' ? '$text%' : '₹$text';
}

class IncentivesScreen extends StatefulWidget {
  const IncentivesScreen({super.key, this.initialTab});

  /// `claims` (default) or `rules`.
  final String? initialTab;

  @override
  State<IncentivesScreen> createState() => _IncentivesScreenState();
}

class _IncentivesScreenState extends State<IncentivesScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 2,
    vsync: this,
    initialIndex: widget.initialTab == 'rules' ? 1 : 0,
  )..addListener(() => setState(() {}));
  String _month = 'All';
  String _status = 'All';
  List<IncentiveClaim>? _claims;
  List<IncentiveRule>? _rules;
  Object? _claimsError;
  Object? _rulesError;
  bool _fetchingClaims = false;
  bool _fetchingRules = false;

  @override
  void initState() {
    super.initState();
    _loadClaims();
    _loadRules();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  /// `useGetIncentivesQuery(month === 'All' ? {} : {month})`.
  Future<void> _loadClaims() async {
    final month = _month;
    setState(() => _fetchingClaims = true);
    try {
      final rows = await HrRepository.of(context).incentives(month: month == 'All' ? null : month);
      if (!mounted || month != _month) return;
      setState(() {
        _claims = rows;
        _claimsError = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_claims == null) {
        setState(() => _claimsError = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _fetchingClaims = false);
    }
  }

  Future<void> _loadRules() async {
    setState(() => _fetchingRules = true);
    try {
      final rules = await HrRepository.of(context).incentiveRules();
      if (!mounted) return;
      setState(() {
        _rules = rules;
        _rulesError = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_rules == null) {
        setState(() => _rulesError = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _fetchingRules = false);
    }
  }

  void _setMonth(String m) {
    if (m == _month) return;
    setState(() => _month = m);
    _loadClaims();
  }

  List<IncentiveClaim> get _visibleClaims =>
      incentiveClaimsFiltered(_claims ?? const [], month: _month, status: _status);

  Future<void> _changeStatus(IncentiveClaim r, String status) async {
    try {
      await HrRepository.of(context).updateIncentiveStatus(r.id, status);
      if (!mounted) return;
      showSnack(context, 'Incentive status updated to "$status"');
      _loadClaims();
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to update status');
    }
  }

  Future<void> _deleteClaim(IncentiveClaim r) async {
    final yes = await confirmAction(
      context,
      title: 'Delete Incentive Record',
      message:
          'Delete incentive claim of ${m1(r.raw['incentiveAmount'])} for "${str(r.raw, const ['employeeName'])}" '
          '(${str(r.raw, const ['month'])})?',
      confirmLabel: 'Delete Claim',
      destructive: true,
    );
    if (!yes || !mounted) return;
    try {
      await HrRepository.of(context).deleteIncentive(r.id);
      if (!mounted) return;
      showSnack(context, 'Incentive claim deleted.');
      _loadClaims();
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to delete claim');
    }
  }

  Future<void> _deleteRule(IncentiveRule r) async {
    final yes = await confirmAction(
      context,
      title: 'Delete Incentive Scheme',
      message: 'Delete incentive scheme "${str(r.raw, const ['name'])}"?',
      confirmLabel: 'Delete Scheme',
      destructive: true,
    );
    if (!yes || !mounted) return;
    try {
      await HrRepository.of(context).deleteIncentiveRule(r.id);
      if (!mounted) return;
      showSnack(context, 'Incentive scheme deleted.');
      _loadRules();
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to delete scheme');
    }
  }

  Future<void> _openClaim([IncentiveClaim? r]) async {
    final saved = r == null
        ? await context.push<bool>('/staff/hr/incentives/claims/new')
        : await context.push<bool>('/staff/hr/incentives/claims/${r.id}/edit', extra: r);
    if (saved == true) _loadClaims();
  }

  Future<void> _openRule([IncentiveRule? r]) async {
    final saved = r == null
        ? await context.push<bool>('/staff/hr/incentives/rules/new')
        : await context.push<bool>('/staff/hr/incentives/rules/${r.id}/edit', extra: r);
    if (saved == true) _loadRules();
  }

  Future<void> _export(bool csv) async {
    if (_tabs.index == 0) {
      final rows = _visibleClaims;
      if (rows.isEmpty) {
        showSnack(context, 'No data to export');
        return;
      }
      final saved = await saveTableExport<IncentiveClaim>(
        csv: csv,
        fileBase: 'RPC_Staff_Incentive_Claims_${exportStamp()}',
        columns: [
          ('Employee ID', (r) => r.employeeId),
          ('Employee Name', (r) => str(r.raw, const ['employeeName'])),
          ('Department', (r) => r.department),
          ('Month', (r) => r.month),
          ('Incentive Scheme', (r) => r.ruleName),
          ('Target (₹)', (r) => '${r.targetAssigned}'),
          ('Achieved (₹)', (r) => '${r.targetAchieved}'),
          ('Achieved %', (r) => '${r.achievementPercentage}'),
          ('Incentive Amount (₹)', (r) => '${r.incentiveAmount}'),
          ('Status', (r) => str(r.raw, const ['status'])),
        ],
        rows: rows,
      );
      if (saved && mounted) showSnack(context, 'Claims exported as ${csv ? 'CSV' : 'Excel'}');
    } else {
      final rows = _rules ?? const <IncentiveRule>[];
      if (rows.isEmpty) {
        showSnack(context, 'No data to export');
        return;
      }
      final saved = await saveTableExport<IncentiveRule>(
        csv: csv,
        fileBase: 'RPC_Incentive_Scheme_Rules_${exportStamp()}',
        columns: [
          ('Scheme Name', (r) => str(r.raw, const ['name'])),
          ('Department', (r) => str(r.raw, const ['department'])),
          ('Applicable Role', (r) => str(r.raw, const ['applicableRole'])),
          ('Metric Type', (r) => str(r.raw, const ['metricType'])),
          ('Reward Rate', (r) => '${r.rateValue}'),
          ('Rate Type', (r) => str(r.raw, const ['rateType'])),
          ('Description', (r) => r.description),
        ],
        rows: rows,
      );
      if (saved && mounted) showSnack(context, 'Scheme rules exported as ${csv ? 'CSV' : 'Excel'}');
    }
  }

  Widget _kpis(BuildContext context) {
    final c = context.panel;
    final k = IncentiveKpis(_claims ?? const [], _rules?.length ?? 0);
    return StatGrid(
      items: [
        StatItem('Total Incentives', m1(k.totalAmount), Icons.emoji_events_outlined, c.action, caption: 'Cumulative'),
        StatItem('Approved / Disbursed', m1(k.approvedAmount), Icons.check_circle_outline_rounded, c.success,
            caption: 'Disbursed'),
        StatItem('Pending Approval', m1(k.pendingAmount), Icons.schedule_rounded, c.warning, caption: 'In Review'),
        StatItem('Active Schemes', '${k.activeRules}', Icons.rule_rounded, c.primary, caption: 'Active Rules'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = staffPermissions(context);
    final canCreate = p.canCreate(ModuleKeys.hr, HrKeys.incentives);
    final canUpdate = p.canUpdate(ModuleKeys.hr, HrKeys.incentives);
    final canDelete = p.canDelete(ModuleKeys.hr, HrKeys.incentives);
    final onClaims = _tabs.index == 0;
    final claims = _claims;
    final rules = _rules;
    const description = 'Manage employee commissions, target bonuses, and department incentive scheme rules.';
    final descriptionText = Text(description, style: AppFonts.panel(size: 12.5, color: c.textMuted));

    return RequireAccess(
      module: ModuleKeys.hr,
      submodule: HrKeys.incentives,
      title: 'Incentives',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Incentives & Performance')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            ExportMenuButton(onExport: _export),
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () {
                if (onClaims) {
                  _loadClaims();
                  showSnack(context, 'Claims refreshed.');
                } else {
                  _loadRules();
                  showSnack(context, 'Schemes refreshed.');
                }
              },
            ),
          ],
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Staff Incentive Claims & Records (${_visibleClaims.length})'),
              Tab(text: 'Incentive Scheme Rules (${rules?.length ?? 0})'),
            ],
          ),
        ),
        floatingActionButton: canCreate
            ? FloatingActionButton.extended(
                backgroundColor: c.action,
                foregroundColor: Colors.white,
                onPressed: () => onClaims ? _openClaim() : _openRule(),
                icon: const Icon(Icons.add_rounded),
                label: Text(onClaims ? 'Log Incentive Claim' : 'Add Incentive Scheme'),
              )
            : null,
        body: TabBarView(
          controller: _tabs,
          children: [
            claims == null
                ? (_claimsError == null
                      ? const LoadingView()
                      : MessageView.error(_claimsError!, onRetry: _loadClaims))
                : PagedCardList<IncentiveClaim>(
                    items: _visibleClaims,
                    loading: _fetchingClaims,
                    onRefresh: _loadClaims,
                    header: [
                      descriptionText,
                      _kpis(context),
                      ChipFilterBar(
                        options: webMonthOptions(claims.map((r) => r.month)),
                        selected: _month,
                        labelOf: (m) => m == 'All' ? 'All Months' : m,
                        onSelected: _setMonth,
                      ),
                      ChipFilterBar(
                        options: const ['All', ...incentiveStatuses],
                        selected: _status,
                        labelOf: (s) => s == 'All' ? 'All Status' : s,
                        onSelected: (s) => setState(() => _status = s),
                      ),
                    ],
                    empty: TableEmpty(
                      icon: Icons.emoji_events_outlined,
                      title: 'No incentive claims found',
                      message: _month == 'All'
                          ? 'Log an incentive claim to get started.'
                          : 'No claims recorded for $_month.',
                    ),
                    itemBuilder: (context, r) => _ClaimCard(
                      claim: r,
                      onStatus: canUpdate ? (s) => _changeStatus(r, s) : null,
                      actions: [
                        if (canUpdate) SheetAction(Icons.edit_outlined, 'Edit Claim', () => _openClaim(r)),
                        if (canDelete)
                          SheetAction(
                            Icons.delete_outline_rounded,
                            'Delete Claim',
                            () => _deleteClaim(r),
                            destructive: true,
                          ),
                      ],
                    ),
                  ),
            rules == null
                ? (_rulesError == null ? const LoadingView() : MessageView.error(_rulesError!, onRetry: _loadRules))
                : PagedCardList<IncentiveRule>(
                    items: rules,
                    loading: _fetchingRules,
                    onRefresh: _loadRules,
                    header: [descriptionText, _kpis(context)],
                    empty: const TableEmpty(
                      icon: Icons.rule_rounded,
                      title: 'No incentive schemes defined',
                      message: 'Create a scheme rule to standardize incentive calculations.',
                    ),
                    itemBuilder: (context, r) => _RuleCard(
                      rule: r,
                      actions: [
                        if (canUpdate) SheetAction(Icons.edit_outlined, 'Edit Scheme', () => _openRule(r)),
                        if (canDelete)
                          SheetAction(
                            Icons.delete_outline_rounded,
                            'Delete Scheme',
                            () => _deleteRule(r),
                            destructive: true,
                          ),
                      ],
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}

/// One claim row: Employee, Department, Month, Incentive Scheme, Target,
/// Achieved, Achieved %, Incentive, Status, Actions.
class _ClaimCard extends StatelessWidget {
  const _ClaimCard({required this.claim, required this.actions, this.onStatus});
  final IncentiveClaim claim;
  final List<SheetAction> actions;
  final ValueChanged<String>? onStatus;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = claim;
    final name = str(r.raw, const ['employeeName']);
    final month = str(r.raw, const ['month']);
    final pct = r.achievementPercentage;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InitialAvatar(name: name.isEmpty ? 'E' : name, color: c.action, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(
                      r.employeeId.isEmpty ? '—' : r.employeeId,
                      style: AppFonts.mono(size: 11.5, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              if (actions.isEmpty)
                const Padding(padding: EdgeInsets.only(top: 4), child: ViewOnlyLabel())
              else
                IconButton(
                  tooltip: 'Actions',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.more_vert_rounded),
                  onPressed: () => showActionsSheet(context, title: name, actions: actions),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pill(r.department.isEmpty ? 'Sales' : r.department, color: c.action, dense: true),
              Pill(month.isEmpty ? '—' : month, color: const Color(0xFF2563EB), dense: true),
            ],
          ),
          const SizedBox(height: 10),
          CardFieldGrid(
            children: [
              CardField('Incentive Scheme', r.ruleName.isEmpty ? '—' : r.ruleName),
              CardField('Target', r.targetAssigned != 0 ? m1(r.targetAssigned) : '—', valueColor: c.textSecondary),
              CardField('Achieved', r.targetAchieved != 0 ? m1(r.targetAchieved) : '—'),
              CardField('Incentive', m1(r.raw['incentiveAmount']), valueColor: const Color(0xFF16A34A), bold: true),
            ],
          ),
          const SizedBox(height: 8),
          // The status select drops to its own line on narrow phones.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Pill('${pct is int || pct % 1 == 0 ? pct.toInt() : pct}%',
                  color: pct >= 100 ? const Color(0xFF16A34A) : const Color(0xFFCA8A04), dense: true),
              StatusMenuPill(
                value: str(r.raw, const ['status']),
                options: incentiveStatuses,
                colorOf: incentiveStatusColor,
                onChanged: onStatus,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One scheme row: Scheme (name + description), Department, Applicable Role,
/// Metric Type, Reward Rate, Actions.
class _RuleCard extends StatelessWidget {
  const _RuleCard({required this.rule, required this.actions});
  final IncentiveRule rule;
  final List<SheetAction> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = rule;
    String or(String key) {
      final s = str(r.raw, [key]);
      return s.isEmpty ? '—' : s;
    }

    return PanelCard(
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
                    Text(
                      or('name'),
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    if (r.description.isNotEmpty)
                      Text(
                        r.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 11.5, color: c.textMuted),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                incentiveRateText(r),
                style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.action),
              ),
              if (actions.isEmpty)
                const Padding(padding: EdgeInsets.only(left: 8, top: 4), child: ViewOnlyLabel())
              else
                IconButton(
                  tooltip: 'Actions',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.more_vert_rounded),
                  onPressed: () => showActionsSheet(context, title: or('name'), actions: actions),
                ),
            ],
          ),
          const SizedBox(height: 10),
          CardFieldGrid(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Pill(or('department'), color: const Color(0xFF2563EB), dense: true),
              ),
              CardField('Applicable Role', or('applicableRole')),
              CardField('Metric Type', or('metricType')),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Log / edit incentive claim (web modal) — POST /hr/incentives, PUT /hr/incentives/:id
// ═══════════════════════════════════════════════════════════════════════════

class IncentiveClaimFormScreen extends StatefulWidget {
  const IncentiveClaimFormScreen({super.key, this.initial, this.month, this.missingRecord = false});
  final IncentiveClaim? initial;

  /// Unused by the web (a new claim always starts at [webDefaultMonth]); kept
  /// for the route's `?month=`.
  final String? month;
  final bool missingRecord;

  @override
  State<IncentiveClaimFormScreen> createState() => _IncentiveClaimFormScreenState();
}

class _IncentiveClaimFormScreenState extends State<IncentiveClaimFormScreen> {
  late final Json _row = widget.initial?.raw ?? const {};
  String _v(String key, String fallback) => widget.initial == null ? fallback : str(_row, [key]);

  // Defaults: the web's `W9`.
  late final _month = TextEditingController(text: _v('month', webDefaultMonth));
  late final _assigned = TextEditingController(text: _v('targetAssigned', '1000000'));
  late final _achieved = TextEditingController(text: _v('targetAchieved', '1100000'));
  late final _amount = TextEditingController(text: _v('incentiveAmount', '8500'));
  late final _notes = TextEditingController(text: _v('notes', ''));
  late String _department = _v('department', 'Sales');
  late String _ruleName = _v('ruleName', 'Lead Conversion + Collection');
  late String _status = _v('status', 'Pending Approval');
  List<Employee>? _staff;
  Object? _staffError;
  List<IncentiveRule> _rules = const [];
  Employee? _employee;
  bool _saving = false;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    if (!widget.missingRecord) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadStaff();
        _loadRules();
      });
    }
  }

  @override
  void dispose() {
    for (final c in [_month, _assigned, _achieved, _amount, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadStaff() async {
    setState(() => _staffError = null);
    try {
      final list = await HrRepository.of(context).employees();
      if (!mounted) return;
      setState(() {
        _staff = list;
        if (_editing) _employee ??= findEmployee(list, _row);
      });
    } catch (e) {
      if (mounted) setState(() => _staffError = e);
    }
  }

  Future<void> _loadRules() async {
    try {
      final rules = await HrRepository.of(context).incentiveRules();
      if (mounted) setState(() => _rules = rules);
    } catch (_) {}
  }

  /// `de`: department, the employee's incentive rule and target from the staff master.
  void _select(Employee e) {
    setState(() {
      _employee = e;
      _department = e.department.isEmpty ? 'Sales' : e.department;
      if (e.incentiveRule.isNotEmpty) _ruleName = e.incentiveRule;
      _assigned.text = amountText(e.target ?? 0);
    });
  }

  Future<void> _submit() async {
    final e = _employee;
    final employeeId = e?.effectiveEmployeeId ?? str(_row, const ['employeeId']);
    final employeeName = e?.name ?? str(_row, const ['employeeName']);
    if (employeeId.isEmpty || employeeName.isEmpty) {
      showSnack(context, 'Please select an employee.');
      return;
    }
    final repo = HrRepository.of(context);
    final body = <String, dynamic>{
      if (e != null) 'employee': e.id else if (idOf(_row['employee']).isNotEmpty) 'employee': idOf(_row['employee']),
      'employeeId': employeeId,
      'employeeName': employeeName,
      'department': _department,
      'month': _month.text,
      'ruleName': _ruleName,
      'targetAssigned': jsNumber(_assigned.text),
      'targetAchieved': jsNumber(_achieved.text),
      'incentiveAmount': jsNumber(_amount.text),
      'status': _status,
      'notes': _notes.text,
      // The edited row is sent back whole on the web, so its stored percentage goes with it.
      if (_editing && _row['achievementPercentage'] != null) 'achievementPercentage': _row['achievementPercentage'],
    };
    setState(() => _saving = true);
    try {
      if (_editing) {
        await repo.updateIncentive(widget.initial!.id, {'id': widget.initial!.id, ...body});
      } else {
        await repo.createIncentive(body);
      }
      if (!mounted) return;
      showSnack(context, _editing ? 'Incentive claim updated!' : 'Incentive claim logged!');
      Navigator.of(context).pop(true);
    } catch (err) {
      if (mounted) showWebError(context, err, 'Failed to save incentive');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    final allowed = _editing
        ? p.canUpdate(ModuleKeys.hr, HrKeys.incentives)
        : p.canCreate(ModuleKeys.hr, HrKeys.incentives);
    const newTitle = 'Log Staff Incentive Claim';
    if (widget.missingRecord || !allowed) {
      return Scaffold(
        appBar: AppBar(
          title: LiveTitle(Text(_editing ? 'Edit Incentive Claim' : newTitle)),
          flexibleSpace: const AppBarSkyline(),
        ),
        body: MessageView(
          icon: widget.missingRecord ? Icons.refresh_rounded : Icons.lock_outline_rounded,
          title: widget.missingRecord ? 'Open this claim from the incentives list' : 'Access restricted',
          message: widget.missingRecord ? null : 'Your role cannot manage incentive claims.',
        ),
      );
    }
    final schemes = [
      for (final r in _rules) str(r.raw, const ['name']),
    ];
    Widget number(TextEditingController ctl, String label, {String? hint}) => PanelTextField(
      controller: ctl,
      label: label,
      hint: hint,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
    );
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(_editing ? 'Edit Incentive Claim (${str(_row, const ['employeeName'])})' : newTitle)),
flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SubmitBar(
        label: _editing ? 'Save Changes' : 'Log Incentive',
        loading: _saving,
        onPressed: _submit,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          FormSection(
            title: 'Incentive Claim',
            icon: Icons.emoji_events_outlined,
            children: [
              EmployeePickerField(
                employees: _staff,
                selected: _employee,
                loadError: _staffError,
                onRetry: _loadStaff,
                optionLabel: (e) => e.incentivePickerLabel,
                fallbackLabel: _editing ? str(_row, const ['employeeId']) : '',
                onChanged: _select,
              ),
              PanelTextField(
                controller: _month,
                label: 'Month / Period *',
                hint: 'e.g. Aug 2026',
                icon: Icons.calendar_month_rounded,
              ),
              PanelDropdown<String>(
                label: 'Incentive Scheme Rule',
                value: _ruleName.isEmpty ? null : _ruleName,
                items: [...schemes, if (_ruleName.isNotEmpty && !schemes.contains(_ruleName)) _ruleName],
                icon: Icons.rule_rounded,
                onChanged: (v) => setState(() => _ruleName = v ?? _ruleName),
              ),
              number(_assigned, 'Target Assigned (₹ / Count)'),
              number(_achieved, 'Target Achieved (₹ / Count)'),
              number(_amount, 'Calculated Incentive Amount (₹) *', hint: 'e.g. 8500'),
              PanelDropdown<String>(
                label: 'Approval Status',
                value: _status,
                items: [...incentiveStatuses, if (!incentiveStatuses.contains(_status)) _status],
                icon: Icons.flag_outlined,
                onChanged: (v) => setState(() => _status = v ?? _status),
              ),
              PanelTextField(
                controller: _notes,
                label: 'Notes / Performance Justification',
                hint: 'e.g. Exceeded Q3 sales collection targets by 15%...',
                maxLines: 2,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Create / edit scheme rule (web modal) — POST/PUT /hr/incentives/rules
// ═══════════════════════════════════════════════════════════════════════════

class IncentiveRuleFormScreen extends StatefulWidget {
  const IncentiveRuleFormScreen({super.key, this.initial, this.missingRecord = false});
  final IncentiveRule? initial;
  final bool missingRecord;

  @override
  State<IncentiveRuleFormScreen> createState() => _IncentiveRuleFormScreenState();
}

class _IncentiveRuleFormScreenState extends State<IncentiveRuleFormScreen> {
  late final Json _row = widget.initial?.raw ?? const {};
  String _v(String key, String fallback) => widget.initial == null ? fallback : str(_row, [key]);

  // Defaults: the web's `G9`.
  late final _name = TextEditingController(text: _v('name', ''));
  late final _department = TextEditingController(text: _v('department', 'Sales'));
  late final _role = TextEditingController(text: _v('applicableRole', 'Sales Manager'));
  late final _rate = TextEditingController(text: _v('rateValue', '1.5'));
  late final _description = TextEditingController(text: _v('description', ''));
  late String _metric = _v('metricType', 'Collections');
  bool _saving = false;

  bool get _editing => widget.initial != null;

  @override
  void dispose() {
    for (final c in [_name, _department, _role, _rate, _description]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_name.text.trim().isEmpty) {
      showSnack(context, 'Rule scheme name is required.');
      return;
    }
    final repo = HrRepository.of(context);
    final body = <String, dynamic>{
      'name': _name.text,
      'department': _department.text,
      'applicableRole': _role.text,
      'metricType': _metric,
      // Not on the form: kept from the edited row, or the web's defaults.
      'rateType': _v('rateType', 'Percentage'),
      'rateValue': jsNumber(_rate.text),
      'minTarget': _editing ? numOr(_row, const ['minTarget']) : 500000,
      'description': _description.text,
      'isActive': _editing ? boolOr(_row, const ['isActive'], true) : true,
    };
    setState(() => _saving = true);
    try {
      await repo.saveIncentiveRule(body, id: widget.initial?.id);
      if (!mounted) return;
      showSnack(context, _editing ? 'Incentive rule updated!' : 'Incentive rule scheme created!');
      Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to save incentive rule');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    final allowed = _editing
        ? p.canUpdate(ModuleKeys.hr, HrKeys.incentives)
        : p.canCreate(ModuleKeys.hr, HrKeys.incentives);
    const newTitle = 'Create Incentive Scheme';
    if (widget.missingRecord || !allowed) {
      return Scaffold(
        appBar: AppBar(
          title: LiveTitle(Text(_editing ? 'Edit Incentive Scheme' : newTitle)),
          flexibleSpace: const AppBarSkyline(),
        ),
        body: MessageView(
          icon: widget.missingRecord ? Icons.refresh_rounded : Icons.lock_outline_rounded,
          title: widget.missingRecord ? 'Open this scheme from the incentives list' : 'Access restricted',
          message: widget.missingRecord ? null : 'Your role cannot manage incentive schemes.',
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(_editing ? 'Edit Incentive Scheme (${str(_row, const ['name'])})' : newTitle)),
flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SubmitBar(
        label: _editing ? 'Save Scheme' : 'Create Scheme',
        loading: _saving,
        onPressed: _submit,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          FormSection(
            title: 'Incentive Scheme',
            icon: Icons.rule_rounded,
            children: [
              PanelTextField(controller: _name, label: 'Scheme Name *', hint: 'e.g. Lead Conversion + Collection'),
              PanelTextField(controller: _department, label: 'Department', hint: 'e.g. Sales'),
              PanelTextField(controller: _role, label: 'Applicable Role', hint: 'e.g. Sales Manager'),
              PanelDropdown<String>(
                label: 'Metric Type',
                value: _metric,
                items: [...incentiveMetricTypes, if (!incentiveMetricTypes.contains(_metric)) _metric],
                icon: Icons.insights_rounded,
                onChanged: (v) => setState(() => _metric = v ?? _metric),
              ),
              PanelTextField(
                controller: _rate,
                label: 'Reward Rate Value *',
                hint: 'e.g. 1.5 (for 1.5%) or 1500 (fixed ₹)',
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              ),
              PanelTextField(
                controller: _description,
                label: 'Scheme Description & Policy',
                hint: 'Details on criteria, thresholds, and payment timelines...',
                maxLines: 2,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
