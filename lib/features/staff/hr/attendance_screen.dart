import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../users/users_export.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'hr_models.dart';
import 'hr_repository.dart';
import 'hr_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Attendance: the live web's `C0e` (route erp/hr/attendance). Register of one
// day (default today): status filter, four KPI cards from
// GET /hr/attendance/summary-today, the table as cards, inline status change,
// Mark All Present, Log / Edit / Delete.
// ═══════════════════════════════════════════════════════════════════════════

/// `k`: the day's rows with the chosen status ("All" keeps everything).
List<AttendanceEntry> attendanceForStatus(List<AttendanceEntry> rows, String status) =>
    status == 'All' ? rows : rows.where((r) => str(r.raw, const ['status']) == status).toList();

/// Total Staff card: `S?.totalEmployees || C.length || 0`.
int attendanceTotalStaff(Json? summary, int directorySize) {
  final t = numOr(summary ?? const {}, const ['totalEmployees']).toInt();
  return t != 0 ? t : directorySize;
}

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  DateTime _date = DateTime.now();
  String _status = 'All';
  List<AttendanceEntry>? _rows;
  Json? _summary;
  List<Employee> _staff = const [];
  Object? _error;
  bool _fetching = false;

  String get _dateKey => dateKey(_date);

  @override
  void initState() {
    super.initState();
    _load();
    _loadStaff();
  }

  Future<void> _load() async {
    final key = _dateKey;
    final repo = HrRepository.of(context);
    setState(() => _fetching = true);
    try {
      final rows = await repo.attendance(date: key);
      Json? summary;
      try {
        summary = await repo.attendanceSummary(key);
      } catch (_) {}
      if (!mounted || key != _dateKey) return;
      setState(() {
        _rows = rows;
        _summary = summary;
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
      if (mounted) setState(() => _fetching = false);
    }
  }

  /// `useGetEmployeesQuery()`: the Total Staff fallback.
  Future<void> _loadStaff() async {
    try {
      final staff = await HrRepository.of(context).employees();
      if (mounted) setState(() => _staff = staff);
    } catch (_) {}
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d == null || !mounted) return;
    setState(() => _date = d);
    _load();
  }

  Future<void> _markAllPresent() async {
    final day = h1(_dateKey);
    final yes = await confirmAction(
      context,
      title: 'Mark All Staff Present',
      message:
          'Do you want to batch mark all registered staff as "Present" with standard working hours '
          '($defaultPunchIn - $defaultPunchOut) for $day?',
      confirmLabel: 'Mark All Present',
    );
    if (!yes || !mounted) return;
    try {
      await HrRepository.of(context).bulkMarkAttendance(_dateKey);
      if (!mounted) return;
      showSnack(context, 'Marked all staff present for $day');
      _load();
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to bulk mark attendance');
    }
  }

  Future<void> _changeStatus(AttendanceEntry r, String status) async {
    try {
      await HrRepository.of(context).updateAttendance(r.id, {'id': r.id, 'status': status});
      if (!mounted) return;
      showSnack(context, 'Attendance status updated to "$status"');
      _load();
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to update status');
    }
  }

  Future<void> _delete(AttendanceEntry r) async {
    final name = str(r.raw, const ['employeeName']);
    final yes = await confirmAction(
      context,
      title: 'Delete Attendance Record',
      message: 'Delete attendance record for "$name" on ${h1(r.raw['date'])}?',
      confirmLabel: 'Delete Record',
      destructive: true,
    );
    if (!yes || !mounted) return;
    try {
      await HrRepository.of(context).deleteAttendance(r.id);
      if (!mounted) return;
      showSnack(context, 'Attendance record for "$name" deleted.');
      _load();
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to delete attendance record');
    }
  }

  Future<void> _openForm({AttendanceEntry? entry}) async {
    final saved = entry == null
        ? await context.push<bool>('/staff/hr/attendance/new?date=$_dateKey')
        : await context.push<bool>('/staff/hr/attendance/${entry.id}/edit', extra: entry);
    if (saved == true) _load();
  }

  Future<void> _export(bool csv) async {
    final rows = attendanceForStatus(_rows ?? const [], _status);
    if (rows.isEmpty) {
      showSnack(context, 'No data to export');
      return;
    }
    final saved = await saveTableExport<AttendanceEntry>(
      csv: csv,
      fileBase: 'RPC_Attendance_$_dateKey',
      columns: [
        ('Employee ID', (r) => r.employeeId),
        ('Employee Name', (r) => str(r.raw, const ['employeeName'])),
        ('Department', (r) => r.department),
        ('Date', (r) => h1(r.raw['date'])),
        ('Punch In', (r) => str(r.raw, const ['punchIn'])),
        ('Punch Out', (r) => str(r.raw, const ['punchOut'])),
        ('Status', (r) => str(r.raw, const ['status'])),
        ('Remarks', (r) => r.remarks),
      ],
      rows: rows,
    );
    if (saved && mounted) showSnack(context, 'Attendance exported as ${csv ? 'CSV' : 'Excel'}');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = staffPermissions(context);
    final canCreate = p.canCreate(ModuleKeys.hr, HrKeys.attendance);
    final canUpdate = p.canUpdate(ModuleKeys.hr, HrKeys.attendance);
    final canDelete = p.canDelete(ModuleKeys.hr, HrKeys.attendance);
    final rows = _rows;
    final s = _summary ?? const <String, dynamic>{};
    String v(String k) => '${numOr(s, [k]).toInt()}';
    return RequireAccess(
      module: ModuleKeys.hr,
      submodule: HrKeys.attendance,
      title: 'Attendance',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Attendance')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            ExportMenuButton(onExport: _export),
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () {
                _load();
                showSnack(context, 'Attendance refreshed.');
              },
            ),
            if (canCreate)
              IconButton(
                tooltip: 'Mark All Present',
                icon: Icon(Icons.done_all_rounded, color: c.success),
                onPressed: _markAllPresent,
              ),
          ],
        ),
        floatingActionButton: canCreate
            ? FloatingActionButton.extended(
                backgroundColor: c.action,
                foregroundColor: Colors.white,
                onPressed: () => _openForm(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Log Attendance'),
              )
            : null,
        body: rows == null
            ? (_error == null ? const LoadingView() : MessageView.error(_error!, onRetry: _load))
            : PagedCardList<AttendanceEntry>(
                items: attendanceForStatus(rows, _status),
                loading: _fetching,
                onRefresh: _load,
                header: [
                  Text(
                    'Punch In → Break → Punch Out — daily attendance that feeds directly into payroll calculation.',
                    style: AppFonts.panel(size: 12.5, color: c.textMuted),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today_rounded, size: 17),
                      label: Text(DateFormat('dd-MM-yyyy').format(_date)),
                    ),
                  ),
                  ChipFilterBar(
                    options: const ['All', ...attendanceStatuses],
                    selected: _status,
                    labelOf: (o) => o == 'All' ? 'All Status' : o,
                    onSelected: (o) => setState(() => _status = o),
                  ),
                  StatGrid(
                    items: [
                      StatItem(
                        'Total Staff',
                        '${attendanceTotalStaff(_summary, _staff.length)}',
                        Icons.groups_2_outlined,
                        c.primary,
                        caption: 'Personnel',
                      ),
                      StatItem('Present', v('present'), Icons.check_circle_outline_rounded, c.success,
                          caption: 'On Duty'),
                      StatItem('Late', v('late'), Icons.schedule_rounded, c.action, caption: 'Delayed'),
                      StatItem('Absent', v('absent'), Icons.cancel_outlined, c.danger, caption: 'Off / Leave'),
                    ],
                  ),
                ],
                empty: TableEmpty(
                  icon: Icons.calendar_today_outlined,
                  title: 'No attendance records for ${h1(_dateKey)}',
                  message: _status == 'All'
                      ? 'Log attendance or use "Mark All Present" to batch-record.'
                      : 'No records with status "$_status".',
                ),
                itemBuilder: (context, r) => _AttendanceCard(
                  entry: r,
                  onStatus: canUpdate ? (s) => _changeStatus(r, s) : null,
                  actions: [
                    if (canUpdate) SheetAction(Icons.edit_outlined, 'Edit Attendance', () => _openForm(entry: r)),
                    if (canDelete)
                      SheetAction(Icons.delete_outline_rounded, 'Delete Record', () => _delete(r), destructive: true),
                  ],
                ),
              ),
      ),
    );
  }
}

/// One row of the web table: Employee, Department, Date, Punch In, Punch Out,
/// Remarks, Status, Actions.
class _AttendanceCard extends StatelessWidget {
  const _AttendanceCard({required this.entry, required this.actions, this.onStatus});
  final AttendanceEntry entry;
  final List<SheetAction> actions;
  final ValueChanged<String>? onStatus;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = entry;
    final name = str(r.raw, const ['employeeName']);
    final status = str(r.raw, const ['status']);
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
                    Text(or('employeeId'), style: AppFonts.mono(size: 11.5, color: c.textMuted)),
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
          const SizedBox(height: 10),
          CardFieldGrid(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Pill(r.department.isEmpty ? 'Operations' : r.department, color: c.action, dense: true),
              ),
              CardField('Date', h1(r.raw['date'])),
              CardField('Punch In', or('punchIn')),
              CardField('Punch Out', or('punchOut')),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: CardField('Remarks', r.remarks.isEmpty ? '—' : r.remarks)),
              const SizedBox(width: 8),
              StatusMenuPill(
                value: status,
                options: attendanceStatuses,
                colorOf: attendanceColor,
                onChanged: onStatus,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Log / edit attendance (web modal) — POST /hr/attendance, PUT /hr/attendance/:id
// ═══════════════════════════════════════════════════════════════════════════

/// The directory entry an attendance / payroll / incentive row points at:
/// `C.find(t => t._id === v || t.id === v || t.employeeId === v)` for
/// `v = row.employee || row.employeeId`.
Employee? findEmployee(List<Employee> staff, Json row) {
  final ref = idOf(row['employee']);
  final v = ref.isNotEmpty ? ref : str(row, const ['employeeId']);
  if (v.isEmpty) return null;
  return staff.where((e) => e.id == v || e.employeeId == v).firstOrNull;
}

class AttendanceFormScreen extends StatefulWidget {
  const AttendanceFormScreen({super.key, this.initial, this.date, this.missingRecord = false});

  /// Record being edited (passed from the register).
  final AttendanceEntry? initial;

  /// Pre-selected date (`YYYY-MM-DD`) for a new entry: the register's date.
  final String? date;

  /// Opened an edit link without the record (e.g. after a restart).
  final bool missingRecord;

  @override
  State<AttendanceFormScreen> createState() => _AttendanceFormScreenState();
}

class _AttendanceFormScreenState extends State<AttendanceFormScreen> {
  late final Json _row = widget.initial?.raw ?? const {};
  late final _remarks = TextEditingController(text: str(_row, const ['remarks']));
  List<Employee>? _staff;
  Object? _staffError;
  Employee? _employee;

  // Defaults: the web's `K6` with the register's date.
  late DateTime? _date = widget.initial?.dateValue ?? DateTime.tryParse(widget.date ?? '') ?? DateTime.now();
  late String _status = widget.initial == null ? 'Present' : str(_row, const ['status']);
  late String _punchIn = widget.initial == null ? defaultPunchIn : str(_row, const ['punchIn']);
  late String _punchOut = widget.initial == null ? defaultPunchOut : str(_row, const ['punchOut']);
  bool _saving = false;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    if (!widget.missingRecord) WidgetsBinding.instance.addPostFrameCallback((_) => _loadStaff());
  }

  @override
  void dispose() {
    _remarks.dispose();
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

  Future<void> _submit() async {
    final e = _employee;
    final employeeId = e?.effectiveEmployeeId ?? str(_row, const ['employeeId']);
    final employeeName = e?.name ?? str(_row, const ['employeeName']);
    if (employeeName.trim().isEmpty || employeeId.trim().isEmpty) {
      showSnack(context, 'Please select an employee.');
      return;
    }
    final repo = HrRepository.of(context);
    final body = <String, dynamic>{
      if (e != null) 'employee': e.id else if (idOf(_row['employee']).isNotEmpty) 'employee': idOf(_row['employee']),
      'employeeId': employeeId,
      'employeeName': employeeName,
      'department': e == null ? str(_row, const ['department']) : (e.department.isEmpty ? 'Operations' : e.department),
      'date': _date == null ? '' : dateKey(_date!),
      'punchIn': _punchIn,
      'punchOut': _punchOut,
      'status': _status,
      'leaveType': _editing ? str(_row, const ['leaveType'], 'None') : 'None',
      'remarks': _remarks.text,
    };
    setState(() => _saving = true);
    try {
      if (_editing) {
        await repo.updateAttendance(widget.initial!.id, {'id': widget.initial!.id, ...body});
      } else {
        await repo.createAttendance(body);
      }
      if (!mounted) return;
      showSnack(context, _editing ? 'Attendance updated!' : 'Attendance logged!');
      Navigator.of(context).pop(true);
    } catch (err) {
      if (mounted) showWebError(context, err, 'Failed to save attendance');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    final allowed = _editing
        ? p.canUpdate(ModuleKeys.hr, HrKeys.attendance)
        : p.canCreate(ModuleKeys.hr, HrKeys.attendance);
    const newTitle = 'Log Daily Attendance';
    if (widget.missingRecord || !allowed) {
      return Scaffold(
        appBar: AppBar(
          title: LiveTitle(Text(_editing ? 'Edit Attendance' : newTitle)),
          flexibleSpace: const AppBarSkyline(),
        ),
        body: MessageView(
          icon: widget.missingRecord ? Icons.refresh_rounded : Icons.lock_outline_rounded,
          title: widget.missingRecord ? 'Open this record from the register' : 'Access restricted',
          message: widget.missingRecord
              ? 'Go back to Attendance and open the record to edit it.'
              : 'Your role cannot log or edit attendance.',
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(_editing ? 'Edit Attendance (${str(_row, const ['employeeName'])})' : newTitle)),
flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SubmitBar(
        label: _editing ? 'Save Changes' : 'Log Attendance',
        loading: _saving,
        onPressed: _submit,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          FormSection(
            title: 'Attendance',
            icon: Icons.fact_check_outlined,
            children: [
              EmployeePickerField(
                employees: _staff,
                selected: _employee,
                loadError: _staffError,
                onRetry: _loadStaff,
                fallbackLabel: _editing ? str(_row, const ['employeeId']) : '',
                onChanged: (e) => setState(() => _employee = e),
              ),
              PanelDateField(
                label: 'Date',
                value: _date,
                required: true,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
                onChanged: (d) => setState(() => _date = d),
              ),
              PanelDropdown<String>(
                label: 'Attendance Status',
                value: _status,
                items: [...attendanceStatuses, if (!attendanceStatuses.contains(_status)) _status],
                icon: Icons.rule_rounded,
                onChanged: (v) => setState(() => _status = v ?? _status),
              ),
              _ClockField(
                label: 'Punch In Time',
                hint: 'Select punch in time',
                icon: Icons.login_rounded,
                value: _punchIn,
                onChanged: (v) => setState(() => _punchIn = v),
              ),
              _ClockField(
                label: 'Punch Out Time',
                hint: 'Select punch out time',
                icon: Icons.logout_rounded,
                value: _punchOut,
                onChanged: (v) => setState(() => _punchOut = v),
              ),
              PanelTextField(
                controller: _remarks,
                label: 'Remarks / Reason (Optional)',
                hint: 'Add notes, leave reason, or late justification...',
                maxLines: 2,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Read-only field with a 12-hour time picker ("09:30 AM"), clearable like
/// the web's TimePicker.
class _ClockField extends StatelessWidget {
  const _ClockField({
    required this.label,
    required this.hint,
    required this.icon,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final String hint;
  final IconData icon;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    // A stored value the picker cannot read (e.g. "—") shows as empty, as on the web.
    final shown = parseClock(value) == null ? '' : value;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final t = await showTimePicker(
          context: context,
          initialTime: parseClock(value) ?? const TimeOfDay(hour: 9, minute: 30),
        );
        if (t != null) onChanged(formatClock(t));
      },
      child: InputDecorator(
        isEmpty: shown.isEmpty,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          prefixIcon: Icon(icon, size: 20),
          suffixIcon: shown.isEmpty
              ? null
              : IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => onChanged('')),
        ),
        child: Text(shown, style: AppFonts.panel(size: 14.5, color: context.panel.textPrimary)),
      ),
    );
  }
}
