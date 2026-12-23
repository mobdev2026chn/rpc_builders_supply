import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import '../../../../data/models/app_user.dart';
import '../../../../state/auth_controller.dart';
import '../../../../widgets/common.dart';
import '../../../../widgets/motion.dart';
import '../../staff_nav.dart';
import '../../users/users_export.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'attendance_calc.dart';
import 'attendance_cards.dart';
import 'attendance_data.dart';
import 'attendance_models.dart';
import 'attendance_sheets.dart';
import 'attendance_tabs.dart';
import 'attendance_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Attendance — the web's Attendance.jsx, routed at erp/hr/attendance and (with
// `initialTab="leaves"`) at erp/hr/requests ("Request").
//
// HR / SuperAdmin ("logs viewer"): Attendance Overview, Employee Attendance,
// Leave Requests, Permission Requests, Attendance Irregularities, Deduction
// Summary. Everyone else: Attendance Calendar + Attendance Table on
// /attendance, Leave Requests + Permission Requests + My Assets on /requests.
// Same API calls, fields, filters, formulas and messages as the web.
// ═══════════════════════════════════════════════════════════════════════════

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key, this.initialTab});

  /// The web's tab key (`location.state.tab` / `initialTab`), e.g. 'leaves'.
  final String? initialTab;

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

/// The request page's tabs: the web picks them with `initialTab === 'leaves'`;
/// here any of its tab keys (the dashboard punch card opens it on
/// leaves / permissions / assets) selects it.
const _requestTabs = {'leaves', 'permissions', 'assets'};

class _AttendanceScreenState extends State<AttendanceScreen> with TickerProviderStateMixin {
  AttendanceUser? _user;
  AttendanceData? _data;
  Object? _error;
  bool _loading = false;
  TabController? _tabs;
  List<String> _keys = const [];

  // Shared filters (FilterDataBar + FromToDatePicker).
  String _search = '';
  DateTimeRange? _range;
  List<FilterCondition> _conditions = const [];
  int _searchKey = 0;

  DateTime _summaryMonth = DateTime.now();
  DateTime _calendarMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _selectedDay = DateUtils.dateOnly(DateTime.now());

  /// Leave types added with SelectWithAdd on this screen (`customLeaveTypes`).
  final _sessionLeaveTypes = <String>[];

  bool get _requestPage => _requestTabs.contains(widget.initialTab);
  bool get _hr => _user?.isLogsViewer ?? false;
  String get _tab => _keys.isEmpty ? '' : _keys[_tabs?.index ?? 0];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_user != null) return;
    final auth = context.read<AuthController>();
    final p = staffPermissions(context, listen: false);
    final raw = (auth.user ?? AppUser.signedOut(SessionType.staff)).raw;
    _user = AttendanceUser(
      email: str(raw, const ['email']),
      fullName: str(raw, const ['fullName', 'name']),
      employeeId: str(raw, const ['employeeId']),
      branch: str(raw, const ['branch']),
      roleName: AttendanceUser.roleNameOf(raw),
      normDesignation: p.normalizedDesignation,
      isSuperAdmin: p.isSuperAdmin,
    );
    _keys = _hr
        ? const ['overview', 'daily', 'leaves', 'permissions', 'irregularities', 'deductions']
        : _requestPage
        ? const ['leaves', 'permissions', 'assets']
        : const ['calendar', 'daily'];
    final wanted = widget.initialTab ?? (_hr ? 'overview' : 'calendar');
    final index = _keys.indexOf(wanted);
    _tabs = TabController(length: _keys.length, vsync: this, initialIndex: index < 0 ? 0 : index)
      ..addListener(() {
        if (!_tabs!.indexIsChanging) setState(() {});
      });
    _loading = true;
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _tabs?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      if (_data == null) _error = null;
    });
    try {
      final data = await AttendanceData.load(HrRepository.of(context), _user!);
      if (!mounted) return;
      setState(() {
        _data = data;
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
      if (mounted) setState(() => _loading = false);
    }
  }

  // ─── Permissions (useAdminAuth) ─────────────────────────────────────────────

  bool get _canCreate {
    final p = staffPermissions(context, listen: false);
    return p.isSuperAdmin || p.canCreate(ModuleKeys.hr, HrKeys.attendance) || !_hr;
  }

  bool get _canUpdate {
    final p = staffPermissions(context, listen: false);
    return p.isSuperAdmin || p.canUpdate(ModuleKeys.hr, HrKeys.attendance);
  }

  bool get _canDelete {
    final p = staffPermissions(context, listen: false);
    return p.isSuperAdmin || p.canDelete(ModuleKeys.hr, HrKeys.attendance);
  }

  // ─── Actions ────────────────────────────────────────────────────────────────

  Future<void> _afterSave(Future<bool> sheet) async {
    if (await sheet && mounted) await _load();
  }

  /// Runs a row action; [fallback] is the web's error toast.
  Future<void> _run(Future<void> Function() call, {String? success, required String fallback}) async {
    try {
      await call();
      if (mounted && success != null) showSnack(context, success);
    } catch (e) {
      if (mounted) showWebError(context, e, fallback);
    }
    if (mounted) await _load();
  }

  /// `handleAddLeaveType`.
  Future<void> _addLeaveType(String type) async {
    final leaveType = type.trim();
    final d = _data!;
    if (leaveType.isEmpty || isConfiguredLeaveType(leaveType, d.leaveSettings)) {
      return;
    }
    if (!_sessionLeaveTypes.any((t) => t.toLowerCase() == leaveType.toLowerCase())) {
      setState(() => _sessionLeaveTypes.add(leaveType));
    }
    try {
      await HrRepository.of(context).addHrCustomOption({'type': 'leaveType', 'value': leaveType});
    } catch (e) {
      if (mounted) {
        showWebError(context, e, 'Could not save leave type to database.');
      }
    }
  }

  void _openLeave([Json? record]) {
    final d = _data!;
    _afterSave(
      showLeaveSheet(
        context,
        data: d,
        record: record,
        leaveTypeOptions: d.leaveTypeOptions(_sessionLeaveTypes),
        onAddLeaveType: _addLeaveType,
      ),
    );
  }

  void _openPermission([Json? record]) => _afterSave(showPermissionSheet(context, data: _data!, record: record));

  void _openAssetRequest() => _afterSave(showAssetRequestSheet(context, data: _data!));

  /// `setHistoryDrawerEmp({employeeId, employeeName, ...emp})`.
  void _openHistory(Json r) {
    final emp = _data!.empMap[r['employeeId']] ?? const <String, dynamic>{};
    showHistorySheet(
      context,
      data: _data!,
      employee: {'employeeId': r['employeeId'], 'employeeName': r['employeeName'], ...emp},
    );
  }

  void _dailyMenu(Json r) {
    final repo = HrRepository.of(context);
    showActionsSheet(
      context,
      title: sOr(r['employeeName']),
      subtitle: sOr(r['attendanceId']),
      actions: [
        SheetAction(Icons.history_rounded, 'View History', () => _openHistory(r)),
        if (_canUpdate)
          SheetAction(Icons.edit_outlined, 'Edit', () => _afterSave(showDailyEditSheet(context, _data!, r))),
        if (_canDelete)
          SheetAction(Icons.delete_outline_rounded, 'Delete', destructive: true, () async {
            final ok = await confirmAction(
              context,
              title: 'Delete Attendance Record',
              message: 'Remove ${js(r['attendanceId'])} for ${js(r['employeeName'])}?',
              confirmLabel: 'Delete',
              destructive: true,
            );
            if (!ok || !mounted) return;
            await _run(
              () => repo.deleteAttendance(recordId(r)),
              success: 'Deleted ${js(r['attendanceId'])}.',
              fallback: 'Failed to delete attendance.',
            );
          }),
      ],
    );
  }

  /// The leave row's ⋮ items (null when the web shows "—").
  VoidCallback? _leaveMenu(Json r) {
    final repo = HrRepository.of(context);
    final pending = r['approvalStatus'] == 'Pending';
    final id = recordId(r);
    final actions = <SheetAction>[
      if (_hr && _canUpdate && pending) ...[
        SheetAction(
          Icons.check_rounded,
          'Approve',
          () => _run(
            () => repo.approveLeaveRequest(id),
            success: 'Leave request ${js(r['leaveRequestId'])} marked Approved.',
            fallback: 'Failed to update leave request.',
          ),
        ),
        SheetAction(Icons.block_rounded, 'Reject', () => _afterSave(showRejectDialog(context, leave: true, record: r))),
      ],
      if (!_hr && pending)
        SheetAction(
          Icons.block_rounded,
          'Cancel Request',
          () => _run(
            () => repo.updateLeaveRequest(id, {'approvalStatus': 'Cancelled'}),
            success: 'Leave request ${js(r['leaveRequestId'])} marked Cancelled.',
            fallback: 'Failed to update leave request.',
          ),
        ),
      if (_hr && _canUpdate) SheetAction(Icons.edit_outlined, 'Edit Request', () => _openLeave(r)),
      if (_canDelete)
        SheetAction(Icons.delete_outline_rounded, 'Delete', destructive: true, () async {
          final ok = await confirmAction(
            context,
            title: 'Delete Leave Request',
            message: 'Remove ${js(r['leaveRequestId'])} for ${js(r['employeeName'])}?',
            confirmLabel: 'Delete',
            destructive: true,
          );
          if (!ok || !mounted) return;
          await _run(
            () => repo.deleteLeaveRequest(id),
            success: 'Deleted ${js(r['leaveRequestId'])}.',
            fallback: 'Failed to delete leave request.',
          );
        }),
    ];
    if (actions.isEmpty) return null;
    return () =>
        showActionsSheet(context, title: sOr(r['leaveRequestId']), subtitle: sOr(r['employeeName']), actions: actions);
  }

  /// The permission row's ⋮ items (null when the web shows "—").
  VoidCallback? _permissionMenu(Json r) {
    final repo = HrRepository.of(context);
    final pending = r['approvalStatus'] == 'Pending';
    final id = recordId(r);
    final actions = <SheetAction>[
      if (_hr && _canUpdate && pending) ...[
        SheetAction(
          Icons.check_rounded,
          'Approve',
          () => _run(
            () => repo.approvePermissionRequest(id),
            success: 'Permission ${js(r['permissionId'])} approved.',
            fallback: 'Failed to approve permission.',
          ),
        ),
        SheetAction(
          Icons.block_rounded,
          'Reject',
          () => _afterSave(showRejectDialog(context, leave: false, record: r)),
        ),
      ],
      // The web fires this update without awaiting it or showing a toast.
      if (!_hr && pending)
        SheetAction(Icons.block_rounded, 'Cancel', () async {
          try {
            await repo.updatePermissionRequest(id, {'approvalStatus': 'Cancelled'});
          } catch (_) {}
          if (mounted) await _load();
        }),
      if (_hr && _canUpdate) SheetAction(Icons.edit_outlined, 'Edit', () => _openPermission(r)),
      if (_hr && _canDelete)
        SheetAction(
          Icons.delete_outline_rounded,
          'Delete',
          destructive: true,
          () => _run(
            () => repo.deletePermissionRequest(id),
            success: 'Deleted ${js(r['permissionId'])}.',
            fallback: 'Failed to delete permission.',
          ),
        ),
    ];
    if (actions.isEmpty) return null;
    return () =>
        showActionsSheet(context, title: sOr(r['permissionId']), subtitle: sOr(r['employeeName']), actions: actions);
  }

  // ─── Export (handleExport) ──────────────────────────────────────────────────

  static String _cell(Object? v) => v == null ? '' : js(v);

  Future<void> _export(bool csv, List<Json> daily, List<Json> leaves) async {
    final d = _data;
    if (d == null) return;
    final format = csv ? 'CSV' : 'EXCEL';
    int count;
    bool saved;
    if (_tab == 'daily') {
      count = daily.length;
      saved = await saveTableExport<Json>(
        csv: csv,
        fileBase: 'daily-attendance',
        rows: daily,
        columns: [
          ('Attendance ID', (r) => _cell(r['attendanceId'])),
          ('Employee ID', (r) => _cell(r['employeeId'])),
          ('Employee Name', (r) => _cell(r['employeeName'])),
          ('Role', (r) => _cell(r['role'])),
          ('Designation', (r) => _cell(r['designation'])),
          ('Date', (r) => _cell(r['attendanceDate'])),
          ('Check-in', (r) => sOr(r['checkInTime'], '—')),
          ('Check-out', (r) => sOr(r['checkOutTime'], '—')),
          ('Break (mins)', (r) => _cell(r['breakDuration'])),
          ('Working Hours', (r) => _cell(r['totalWorkingHours'])),
          ('Overtime Hours', (r) => _cell(r['overtimeHours'])),
          ('Status', (r) => _cell(r['attendanceStatus'])),
          ('Remarks', (r) => _cell(r['remarks'])),
        ],
      );
    } else if (_tab == 'leaves') {
      count = leaves.length;
      saved = await saveTableExport<Json>(
        csv: csv,
        fileBase: 'leave-management',
        rows: leaves,
        columns: [
          ('Leave Request ID', (r) => _cell(r['leaveRequestId'])),
          ('Employee ID', (r) => _cell(r['employeeId'])),
          ('Employee Name', (r) => _cell(r['employeeName'])),
          ('Role', (r) => _cell(r['role'])),
          ('Designation', (r) => _cell(r['designation'])),
          ('Leave Type', (r) => _cell(r['leaveType'])),
          ('From Date', (r) => _cell(r['fromDate'])),
          ('To Date', (r) => _cell(r['toDate'])),
          ('Total Days', (r) => _cell(r['totalLeaveDays'])),
          ('Duration', (r) => _cell(r['leaveDuration'])),
          ('Approval Status', (r) => _cell(r['approvalStatus'])),
          ('Approved By', (r) => sOr(r['approvedByName'], '—')),
          ('Reason', (r) => _cell(r['reason'])),
        ],
      );
    } else {
      final rows = summaryRows(d, _summaryMonth);
      count = rows.length;
      saved = await saveTableExport<SummaryRow>(
        csv: csv,
        fileBase: 'attendance-summary-${monthKey(_summaryMonth)}',
        rows: rows,
        columns: [
          ('Employee ID', (r) => _cell(r.employeeId)),
          ('Employee Name', (r) => r.employeeName),
          ('Payroll Month', (r) => r.payrollMonth),
          ('Total Working Days', (r) => '${r.totalWorkingDays}'),
          ('Present Days', (r) => '${r.presentDays}'),
          ('Absent Days', (r) => '${r.absentDays}'),
          ('Half Days', (r) => '${r.halfDays}'),
          ('Paid Leave Days', (r) => jsNum(r.paidLeaveDays)),
          ('Unpaid Leave Days', (r) => jsNum(r.unpaidLeaveDays)),
          ('Holidays', (r) => '${r.holidays}'),
          ('Week Offs', (r) => '${r.weekOffs}'),
          ('Total Working Hours', (r) => jsNum(r.totalWorkingHours)),
          ('Total Overtime Hours', (r) => jsNum(r.totalOvertimeHours)),
          ('Attendance %', (r) => '${jsNum(r.attendancePercentage)}%'),
        ],
      );
    }
    if (saved && mounted) {
      showSnack(context, 'Exported $count record(s) as $format.');
    }
  }

  // ─── Filters ────────────────────────────────────────────────────────────────

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final res = await showCompactDateRangePicker(
      context,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 10),
      initialRange: _range,
      title: 'From Date – To Date',
    );
    if (res == null) return;
    setState(() => _range = res.cleared ? null : res.range);
  }

  Future<void> _pickConditions(List<AttFilterField> fields) async {
    final res = await showConditionsSheet(context, applied: _conditions, fields: fields);
    if (res != null) setState(() => _conditions = res);
  }

  /// `handleResetFilters`.
  void _reset() => setState(() {
    _range = null;
    _search = '';
    _conditions = const [];
    _searchKey++;
  });

  // ─── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return RequireAccess(module: ModuleKeys.hr, title: 'Attendance', child: _scaffold(context));
  }

  Widget _scaffold(BuildContext context) {
    final c = context.panel;
    final d = _data;
    final leaveOptions = d?.leaveTypeOptions(_sessionLeaveTypes) ?? const <(String, String)>[];
    final fields = d == null ? const <AttFilterField>[] : attendanceFilterFields(d, leaveOptions);
    final filters = AttendanceFilters(search: _search, range: _range, conditions: _conditions);
    final daily = d == null ? const <Json>[] : filterDaily(d, filters, fields);
    final leaves = d == null ? const <Json>[] : filterLeaves(d, filters, fields);
    final irregular = d == null || !_hr ? const <Irregularity>[] : irregularityRows(d, filters);

    String label(String key) => switch (key) {
      'overview' => 'Attendance Overview',
      'daily' => _hr ? 'Employee Attendance' : 'Attendance Table',
      'leaves' => 'Leave Requests',
      'permissions' => 'Permission Requests',
      'irregularities' => 'Attendance Irregularities (${irregular.length})',
      'deductions' => 'Deduction Summary',
      'calendar' => 'Attendance Calendar',
      _ => 'My Assets',
    };
    IconData icon(String key) => switch (key) {
      'overview' => Icons.bar_chart_rounded,
      'daily' => Icons.schedule_rounded,
      'leaves' => Icons.assignment_ind_outlined,
      'permissions' => Icons.timer_outlined,
      'irregularities' => Icons.warning_amber_rounded,
      'deductions' => Icons.calculate_outlined,
      'calendar' => Icons.calendar_month_outlined,
      _ => Icons.laptop_outlined,
    };

    return Scaffold(
      appBar: AppBar(
        title: const LiveTitle(Text('Attendance')),
        flexibleSpace: const AppBarSkyline(),
        actions: [
          ExportMenuButton(enabled: d != null, onExport: (csv) => _export(csv, daily, leaves)),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            for (final k in _keys)
              Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [Icon(icon(k), size: 17), const SizedBox(width: 6), Text(label(k))],
                ),
              ),
          ],
        ),
      ),
      floatingActionButton: _fab(c),
      body: d == null
          ? (_error != null ? MessageView.error(_error!, onRetry: _load) : const LoadingView())
          : Column(
              children: [
                // The calendar is always the employee's own month: no filters.
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  alignment: Alignment.topCenter,
                  child: _tab == 'calendar' ? const SizedBox(width: double.infinity) : _filterBar(c, fields),
                ),
                Expanded(
                  child: TabBarView(
                    controller: _tabs,
                    children: [for (final k in _keys) _tabBody(k, d, filters, daily, leaves, irregular)],
                  ),
                ),
              ],
            ),
    );
  }

  Widget? _fab(PanelColors c) {
    if (_data == null) return null;
    (String, VoidCallback)? action;
    if (_canCreate && _tab == 'leaves') action = ('Apply Leave', _openLeave);
    if (_canCreate && _tab == 'permissions') {
      action = ('Apply Permission', _openPermission);
    }
    if (!_hr && _tab == 'assets') action = ('Request Asset', _openAssetRequest);
    if (action == null) return null;
    return FloatingActionButton.extended(
      backgroundColor: c.action,
      foregroundColor: Colors.white,
      onPressed: action.$2,
      icon: const Icon(Icons.add_rounded),
      label: Text(action.$1),
    );
  }

  Widget _filterBar(PanelColors c, List<AttFilterField> fields) {
    final range = _range;
    return Container(
      color: c.bgCard,
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: PanelSearchField(
                  key: ValueKey('search-$_searchKey'),
                  hint: 'Search employee, ID, designation, status...',
                  onChanged: (v) => setState(() => _search = v),
                ),
              ),
              IconButton(
                tooltip: 'From Date – To Date',
                onPressed: _pickRange,
                icon: Icon(Icons.date_range_rounded, color: range != null ? c.action : c.textSecondary),
              ),
              IconButton(
                tooltip: 'Filter Data (Advanced Conditions)',
                onPressed: () => _pickConditions(fields),
                icon: Badge(
                  isLabelVisible: _conditions.isNotEmpty,
                  label: Text('${_conditions.length}'),
                  backgroundColor: c.action,
                  child: Icon(Icons.filter_alt_outlined, color: _conditions.isNotEmpty ? c.action : c.textSecondary),
                ),
              ),
              IconButton(
                tooltip: 'Reset filters',
                onPressed: _reset,
                icon: Icon(Icons.restart_alt_rounded, color: c.textSecondary),
              ),
            ],
          ),
          if (range != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: InputChip(
                label: Text('${dayLabel(range.start)} – ${dayLabel(range.end)}'),
                labelStyle: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.action),
                backgroundColor: c.actionSoft,
                side: BorderSide(color: c.actionBorder),
                visualDensity: VisualDensity.compact,
                onPressed: _pickRange,
                onDeleted: () => setState(() => _range = null),
              ),
            ),
        ],
      ),
    );
  }

  Widget _empty(String text, [IconData icon = Icons.inbox_outlined]) => TableEmpty(icon: icon, title: text);

  Widget _dailyCard(Json r) => DailyCard(
    record: r,
    data: _data!,
    onEmployeeTap: _hr ? () => _openHistory(r) : null,
    onMenu: _hr ? () => _dailyMenu(r) : null,
  );

  Widget _tabBody(
    String key,
    AttendanceData d,
    AttendanceFilters filters,
    List<Json> daily,
    List<Json> leaves,
    List<Irregularity> irregular,
  ) {
    switch (key) {
      case 'overview':
        return PagedCardList<Json>(
          key: const PageStorageKey('overview'),
          items: daily,
          pageSize: 8,
          loading: _loading,
          onRefresh: _load,
          header: [OverviewHeader(kpis: dashboardKpis(d, _range), config: d.attendanceConfig)],
          empty: _empty('No attendance records found'),
          itemBuilder: (_, r) => _dailyCard(r),
        );
      case 'daily':
        return PagedCardList<Json>(
          key: const PageStorageKey('daily'),
          items: daily,
          loading: _loading,
          onRefresh: _load,
          empty: _empty(_hr ? 'No daily attendance records found' : 'No attendance history found'),
          itemBuilder: (_, r) => _dailyCard(r),
        );
      case 'leaves':
        return PagedCardList<Json>(
          key: const PageStorageKey('leaves'),
          items: leaves,
          loading: _loading,
          onRefresh: _load,
          header: [if (!_hr) LeaveBalanceCards(balances: d.leaveBalances)],
          empty: _empty(_hr ? 'No leave requests found' : 'No leave requests submitted'),
          itemBuilder: (_, r) => LeaveCard(record: r, onMenu: _leaveMenu(r)),
        );
      case 'permissions':
        final policy = d.permissionPolicy;
        final usage = d.permissionUsage();
        return PagedCardList<Json>(
          key: const PageStorageKey('permissions'),
          items: filterPermissions(d, filters),
          loading: _loading,
          onRefresh: _load,
          header: [
            if (_hr && policy != null)
              AttAlert(
                message:
                    'Active HR Permission Policy (${js(policy['policyName'])}): '
                    'Max ${js(policy['maxHoursPerPermission'])} hrs/request · '
                    'Max ${js(policy['maxHoursPerMonth'])} hrs/month · '
                    'Max ${js(policy['maxRequestsPerMonth'])} request(s)/month',
              ),
            if (!_hr)
              AttAlert(
                message:
                    'Your Monthly Permission Usage: ${jsNum(usage.usedHours)} / '
                    '${jsNum(usage.maxHours)} hrs used this month',
              ),
          ],
          empty: _empty(_hr ? 'No permission requests found' : 'No permission requests submitted'),
          itemBuilder: (_, r) => PermissionCard(record: r, onMenu: _permissionMenu(r)),
        );
      case 'irregularities':
        return PagedCardList<Irregularity>(
          key: const PageStorageKey('irregularities'),
          items: irregular,
          loading: _loading,
          onRefresh: _load,
          empty: _empty('No attendance irregularities detected'),
          itemBuilder: (_, i) => IrregularityCard(item: i),
        );
      case 'deductions':
        return PagedCardList<DeductionRow>(
          key: const PageStorageKey('deductions'),
          items: deductionRows(d, _summaryMonth),
          loading: _loading,
          onRefresh: _load,
          header: [DeductionHeader(month: _summaryMonth, onMonth: (m) => setState(() => _summaryMonth = m))],
          empty: _empty('No deduction records for selected month'),
          itemBuilder: (_, r) => DeductionCard(row: r, onDetails: () => showDeductionBreakdownSheet(context, r)),
        );
      case 'calendar':
        return CalendarTab(
          data: d,
          month: _calendarMonth,
          selected: _selectedDay,
          onRefresh: _load,
          onMonth: (m) => setState(() => _calendarMonth = m),
          onSelect: (day) => setState(() {
            _selectedDay = day;
            if (day.month != _calendarMonth.month || day.year != _calendarMonth.year) {
              _calendarMonth = DateTime(day.year, day.month);
            }
          }),
        );
      default:
        return MyAssetsTab(
          data: d,
          onRefresh: _load,
          onRequestAsset: _openAssetRequest,
          onReturn: (a) => _afterSave(showReturnAssetSheet(context, allocation: a)),
        );
    }
  }
}
