import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../data/models/app_user.dart';
import '../../../../state/auth_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/rpc_icons.dart';
import '../../../../core/utils/json.dart';
import '../../../../widgets/common.dart';
import '../../../../widgets/motion.dart';
import '../../crm/crm_records_widgets.dart' show callNumber;
import '../../orders/order_widgets.dart' show DateRangeChip;
import '../../staff_nav.dart';
import '../../users/users_export.dart';
import '../../widgets/staff_widgets.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'employee_delete.dart';
import 'employee_extras_sheets.dart';
import 'employee_filter_sheet.dart';
import 'employee_import_sheet.dart';
import 'employee_models.dart';
import 'employee_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Employees (web: hrmanagement/Employees.jsx, route erp/hr/employees).
// GET /employees; search, joining date range and "Filter Data"
// conditions; four KPI cards over the filtered rows; the table as cards
// (10 a page); row menu View Details / Edit Employee / Delete Employee;
// Import, Export and Add Employee.
// ═══════════════════════════════════════════════════════════════════════════

class EmployeesScreen extends StatefulWidget {
  const EmployeesScreen({super.key});

  @override
  State<EmployeesScreen> createState() => _EmployeesScreenState();
}

class _EmployeesScreenState extends State<EmployeesScreen> {
  final _search = TextEditingController();
  List<Employee>? _rows;
  List<Json> _salaryStructures = const [];
  List<Json> _incentives = const [];
  Object? _error;
  bool _loading = false;
  DateTimeRange? _range;
  List<EmpCondition> _conditions = [];
  Timer? _reminderTimer;
  bool _checkingReminder = false;

  @override
  void initState() {
    super.initState();
    _load();
    _reminderTimer = Timer.periodic(const Duration(seconds: 30), (_) => _checkDueSalaryBankReminder());
  }

  @override
  void dispose() {
    _reminderTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final repo = HrRepository.of(context);
    try {
      final rows = await repo.employees();
      final aux = await Future.wait([
        repo.salaryStructures().catchError((_) => _salaryStructures),
        repo.incentives().catchError((_) => _incentives),
      ]);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _salaryStructures = aux[0];
        _incentives = aux[1];
        _error = null;
      });
      unawaited(_checkDueSalaryBankReminder());
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
      showWebError(context, e, 'Could not load employees.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<EmpFilterField> get _fields => employeeFilterFields(_rows ?? const []);

  List<Employee> get _filtered =>
      filterEmployees(_rows ?? const [], search: _search.text, range: _range, conditions: _conditions, fields: _fields);

  /// `handleResetFilters`.
  void _reset() {
    _search.clear();
    setState(() {
      _range = null;
      _conditions = [];
    });
  }

  Future<void> _openFilters() async {
    final applied = await showEmployeeFilterSheet(context, applied: _conditions, fields: _fields);
    if (applied != null && mounted) setState(() => _conditions = applied);
  }

  Future<void> _export(bool csv) async {
    final rows = _filtered;
    final saved = await saveTableExport<Employee>(
      csv: csv,
      fileBase: 'employees-directory',
      columns: employeeExportColumns,
      rows: rows,
    );
    if (saved && mounted) {
      showSnack(context, 'Exported ${rows.length} employee(s) as ${csv ? 'CSV' : 'EXCEL'}.');
    }
  }

  Future<void> _import() async {
    await showEmployeeImportSheet(context);
    if (mounted) _load();
  }

  Future<void> _create() async {
    final saved = await context.push<bool>('/staff/hr/employees/new');
    if (saved == true && mounted) _load();
  }

  Future<void> _view(Employee e) async {
    await context.push('/staff/hr/employees/${e.id}');
    if (mounted) _load();
  }

  /// Edit, then the detail page (the web navigates there after saving).
  Future<void> _edit(Employee e) async {
    final saved = await context.push<bool>('/staff/hr/employees/${e.id}/edit');
    if (saved != true || !mounted) return;
    _load();
    await _view(e);
  }

  Future<void> _delete(Employee e) async {
    final deleted = await deleteEmployeeFlow(context, e, _rows ?? const []);
    if (deleted && mounted) _load();
  }

  Future<void> _openPeriodTarget(Employee e) async {
    final struct = resolveEmployeeSalaryStructure(e, _salaryStructures);
    final tpl = resolveEmployeeIncentiveTemplate(e, salaryStructure: struct, incentives: _incentives);
    await showPeriodTargetSheet(context, e, template: tpl);
  }

  Future<void> _openSalaryBankReminder() async {
    final saved = await showSalaryBankReminderSheet(context, _rows ?? const []);
    if (saved == true && mounted) {
      unawaited(_checkDueSalaryBankReminder());
    }
  }

  Future<void> _checkDueSalaryBankReminder() async {
    if (!mounted || _checkingReminder) return;
    final rows = _rows;
    if (rows == null || rows.isEmpty) return;
    final user = context.read<AuthController>().user ?? AppUser.signedOut(SessionType.staff);
    if (!canManageSalaryBankReminder(user)) return;
    _checkingReminder = true;
    try {
      final schedule = await SalaryBankReminderSchedule.load();
      if (!mounted || !schedule.enabled) return;
      final due = dueSalaryBankEmployees(rows, schedule, DateTime.now());
      if (due.isEmpty) return;
      final updatedKeys = <String>[
        ...schedule.notifiedEmployeeKeys,
        for (final d in due) d.notificationKey,
      ];
      await SalaryBankReminderSchedule(
        enabled: schedule.enabled,
        daysAfterJoining: schedule.daysAfterJoining,
        time: schedule.time,
        notifiedEmployeeKeys: updatedKeys,
      ).save();
      if (!mounted) return;
      await showDueSalaryBankReminderDialog(
        context,
        due: due,
        daysAfterJoining: schedule.daysAfterJoining,
      );
    } finally {
      _checkingReminder = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = staffPermissions(context);
    final canCreate = p.canCreate(ModuleKeys.hr, HrKeys.staff);
    final canUpdate = p.canUpdate(ModuleKeys.hr, HrKeys.staff);
    final canDelete = p.canDelete(ModuleKeys.hr, HrKeys.staff);
    final rows = _rows;
    return RequireAccess(
      module: ModuleKeys.hr,
      title: 'Employees',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Employees')),
          flexibleSpace: const AppBarSkyline(),
          actions: [
            if (canCreate) IconButton(tooltip: 'Import', icon: const Icon(Icons.upload_rounded), onPressed: _import),
            ExportMenuButton(onExport: _export, enabled: rows != null),
          ],
        ),
        floatingActionButton: canCreate
            ? FloatingActionButton.extended(
                backgroundColor: c.action,
                foregroundColor: Colors.white,
                onPressed: _create,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Employee'),
              )
            : null,
        body: rows == null
            ? (_error == null ? const LoadingView() : MessageView.error(_error!, onRetry: _load))
            : Builder(
                builder: (context) {
                  final visible = _filtered;
                  final kpi = EmployeeKpis(visible);
                  return PagedCardList<Employee>(
                    items: visible,
                    loading: _loading,
                    onRefresh: _load,
                    header: [
                      _filterBar(context),
                      StatGrid(
                        items: [
                          StatItem('Total Employees', '${kpi.total}', Icons.groups_2_outlined, empOrange),
                          StatItem('Active', '${kpi.active}', Icons.check_circle_outline_rounded, empGreen),
                          StatItem('Probation / On Leave', '${kpi.probationOrLeave}', Icons.schedule_rounded, empBlue),
                          StatItem('Experienced', '${kpi.experienced}', Icons.verified_user_outlined, empSlate),
                        ],
                      ),
                    ],
                    empty: const TableEmpty(icon: Icons.inbox_outlined, title: 'No employees match your filters'),
                    itemBuilder: (context, e) => _EmployeeCard(
                      row: e,
                      onTap: () => _view(e),
                      actions: [
                        SheetAction(Icons.visibility_outlined, 'View Details', () => _view(e)),
                        SheetAction(Icons.emoji_events_outlined, 'Period Target', () => _openPeriodTarget(e)),
                        if (canUpdate) SheetAction(Icons.edit_outlined, 'Edit Employee', () => _edit(e)),
                        if (canDelete)
                          SheetAction(
                            Icons.delete_outline_rounded,
                            'Delete Employee',
                            () => _delete(e),
                            destructive: true,
                          ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }

  /// FilterDataBar: search, the joining date range, "Filter Data" (with the
  /// applied-condition count) and Reset.
  Widget _filterBar(BuildContext context) {
    final c = context.panel;
    final active = _conditions.isNotEmpty;
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _search,
            builder: (context, value, _) => TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search by name, ID, mobile, email, role...',
                prefixIcon: Icon(Icons.search_rounded, color: c.textSubtle),
                suffixIcon: value.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _search.clear();
                          setState(() {});
                        },
                      ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: DateRangeChip(
              range: _range,
              label: 'Joining From – Joining To',
              onChanged: (r) => setState(() => _range = r),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Badge(
                isLabelVisible: active,
                backgroundColor: c.action,
                label: Text('${_conditions.length}'),
                child: IconButton.outlined(
                  tooltip: 'Filter Data (Advanced Conditions)',
                  onPressed: _openFilters,
                  style: IconButton.styleFrom(
                    backgroundColor: active ? c.action : null,
                    foregroundColor: active ? Colors.white : c.textSecondary,
                    side: BorderSide(color: active ? c.action : c.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.filter_alt_outlined, size: 20),
                ),
              ),
              if (canManageSalaryBankReminder(
                context.watch<AuthController>().user ?? AppUser.signedOut(SessionType.staff),
              ))
                Tooltip(
                  message: 'Salary Bank Details Reminder',
                  child: OutlinedButton.icon(
                    onPressed: _openSalaryBankReminder,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: c.info,
                      side: BorderSide(color: c.info.withValues(alpha: 0.65)),
                      backgroundColor: c.bgCard,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    ),
                    icon: const Icon(Icons.notifications_none_rounded, size: 18),
                    label: const Text('Reminder'),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: _reset,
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

/// One table row: Employee, Role & Designation, Type, Work Location,
/// Contact, Status and the actions menu.
class _EmployeeCard extends StatelessWidget {
  const _EmployeeCard({required this.row, required this.actions, required this.onTap});
  final Employee row;
  final List<SheetAction> actions;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final name = row.fullName;
    final designation = row.field('designation');
    final status = row.employmentStatus.isEmpty ? 'Active' : row.employmentStatus;
    return PanelCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EmployeeAvatar(name: name, photo: row.profilePhoto),
              const SizedBox(width: 10),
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
                      row.employeeId,
                      style: AppFonts.mono(size: 11.5, color: empOrange, weight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Actions for ${row.firstName} ${row.lastName}',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.more_vert_rounded),
                onPressed: () => showActionsSheet(context, title: name, subtitle: row.employeeId, actions: actions),
              ),
            ],
          ),
          const SizedBox(height: 10),
          CardFieldGrid(
            children: [
              _labelled(
                context,
                'Role & Designation',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      designation.isEmpty ? '—' : designation,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                    ),
                    Text(
                      row.role.isEmpty ? '—' : row.role,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 11.5, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              _labelled(
                context,
                'Type',
                EmpTag(row.employeeType.isEmpty ? 'Full-Time' : row.employeeType, color: empBlue),
              ),
              _labelled(
                context,
                'Work Location',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.workLocation.isEmpty ? '—' : row.workLocation,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 12.5, color: c.textPrimary),
                    ),
                    if (row.branch.isNotEmpty)
                      Text(
                        row.branch,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 11, color: c.textMuted),
                      ),
                  ],
                ),
              ),
              _labelled(context, 'Status', EmployeeStatusTag(status)),
            ],
          ),
          const SizedBox(height: 10),
          InkWell(
            onTap: row.mobileNumber.isEmpty ? null : () => callNumber(row.mobileNumber),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(RpcIcons.call, size: 13, color: empGreen),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    row.mobileNumber.isEmpty ? '—' : row.mobileNumber,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 12.5, weight: FontWeight.w500, color: c.textPrimary),
                  ),
                ),
              ],
            ),
          ),
          if (row.emailAddress.isNotEmpty) ...[
            const SizedBox(height: 2),
            Row(
              children: [
                const Icon(RpcIcons.mail, size: 13, color: Color(0xFF0284C7)),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    row.emailAddress,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 11.5, color: c.textMuted),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _labelled(BuildContext context, String label, Widget child) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: c.textSubtle),
        ),
        const SizedBox(height: 3),
        Align(alignment: Alignment.centerLeft, child: child),
      ],
    );
  }
}
