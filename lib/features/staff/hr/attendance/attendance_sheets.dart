import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import '../../../../widgets/common.dart';
import '../../widgets/panel_form.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'attendance_calc.dart';
import 'attendance_cards.dart';
import 'attendance_data.dart';
import 'attendance_models.dart';
import 'attendance_payloads.dart';
import 'attendance_widgets.dart';

// The page's modals and drawer as bottom sheets / dialogs: Edit Attendance,
// Leave and Permission requests, Reject, Request Asset, Return Asset, the
// attendance history drawer, the deduction breakdown and FilterDataBar's
// "Filter Data" conditions. A sheet returns true when it saved.

Widget _buttons(BuildContext context, {required String label, required bool saving, required VoidCallback onSave}) {
  final c = context.panel;
  return Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Row(
      children: [
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: c.action,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(46),
            ),
            onPressed: saving ? null : onSave,
            child: saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                  )
                : Text(label),
          ),
        ),
      ],
    ),
  );
}

const _gap = SizedBox(height: 12);

// ═══════════════════════════════════════════════════════════════════════════
// Edit Attendance (the daily modal; the web opens it only in 'edit' mode)
// ═══════════════════════════════════════════════════════════════════════════

Future<bool> showDailyEditSheet(BuildContext context, AttendanceData data, Json record) async {
  final saved = await showPanelSheet<bool>(
    context,
    title: 'Edit Attendance — ${sOr(record['attendanceId'])}',
    builder: (_) => _DailyEditForm(data: data, record: record),
  );
  return saved ?? false;
}

class _DailyEditForm extends StatefulWidget {
  const _DailyEditForm({required this.data, required this.record});
  final AttendanceData data;
  final Json record;

  @override
  State<_DailyEditForm> createState() => _DailyEditFormState();
}

class _DailyEditFormState extends State<_DailyEditForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: sOr(widget.record['employeeName']));
  late final _role = TextEditingController(text: sOr(widget.record['role']));
  late final _designation = TextEditingController(text: sOr(widget.record['designation']));
  late final _break = TextEditingController();
  late final _remarks = TextEditingController(text: sOr(widget.record['remarks']));
  String? _employeeId;
  String? _shiftId;
  DateTime? _date;
  TimeOfDay? _checkIn;
  TimeOfDay? _checkOut;
  num _total = 0;
  num _overtime = 0;
  String? _status;
  bool _saving = false;

  List<Json> get _shifts => widget.data.activeShifts;
  bool get _checkOutShown => truthy(widget.record['checkOutTime']);

  Json? _shift(String? id) {
    for (final s in _shifts) {
      if (shiftKey(s) == id) return s;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final r = widget.record;
    final defaultShift = _shifts.isNotEmpty ? _shifts.first : null;
    _employeeId = sOr(r['employeeId']);
    _checkIn = truthy(r['checkInTime']) ? parseTimeOfDay(r['checkInTime']) : null;
    _checkOut = truthy(r['checkOutTime']) ? parseTimeOfDay(r['checkOutTime']) : null;
    final breakMins = r['breakDuration'] ?? defaultShift?['breakDurationMinutes'] ?? 45;
    _break.text = js(breakMins);
    final shift = _shift(sOr(r['shiftId'])) ?? defaultShift;
    if (_checkIn != null && _checkOut != null) {
      final calc = calculateWorkingAndOvertimeHours(
        hhmm(_checkIn!),
        hhmm(_checkOut!),
        breakMins,
        jsOr(shift?['standardWorkingHours'], 8),
      );
      _total = calc.totalWorkingHours;
      _overtime = calc.overtimeHours;
    } else {
      _total = jsNumberOf(r['totalWorkingHours'] ?? 0);
      _overtime = jsNumberOf(r['overtimeHours'] ?? 0);
    }
    final key = sOr(jsOr(r['shiftId'], defaultShift == null ? null : shiftKey(defaultShift)));
    _shiftId = key.isEmpty ? null : key;
    _date = truthy(r['attendanceDate']) ? parseDay(r['attendanceDate']) : DateTime.now();
    _status = sOr(r['attendanceStatus'], 'Present');
  }

  @override
  void dispose() {
    for (final c in [_name, _role, _designation, _break, _remarks]) {
      c.dispose();
    }
    super.dispose();
  }

  /// `handleDailyEmployeeChange`.
  void _onEmployee(String? id) {
    setState(() => _employeeId = id);
    final emp = widget.data.empMap[id];
    if (emp == null) return;
    _name.text = employeeFullName(emp);
    _role.text = sOr(emp['role']);
    _designation.text = sOr(emp['designation']);
  }

  /// `handleDailyShiftChange` (edit mode).
  void _onShift(String? id) {
    setState(() => _shiftId = id);
    final shift = _shift(id);
    if (shift == null) return;
    final calc = _checkIn != null && _checkOut != null
        ? calculateWorkingAndOvertimeHours(
            hhmm(_checkIn!),
            hhmm(_checkOut!),
            shift['breakDurationMinutes'],
            shift['standardWorkingHours'],
          )
        : (totalWorkingHours: 0, overtimeHours: 0);
    setState(() {
      _break.text = js(shift['breakDurationMinutes']);
      _total = calc.totalWorkingHours;
      _overtime = calc.overtimeHours;
    });
  }

  /// `recalculateDailyHours`.
  void _recalculate() {
    if (nonWorkingStatuses.contains(_status)) {
      setState(() {
        _total = 0;
        _overtime = 0;
      });
      return;
    }
    final calc = calculateWorkingAndOvertimeHours(
      _checkIn == null ? '' : hhmm(_checkIn!),
      _checkOut == null ? '' : hhmm(_checkOut!),
      nOr(_break.text.trim()),
      jsOr(_shift(_shiftId)?['standardWorkingHours'], 8),
    );
    setState(() {
      _total = calc.totalWorkingHours;
      _overtime = calc.overtimeHours;
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final payload = dailyAttendancePayload(
      attendanceId: widget.record['attendanceId'],
      employeeId: _employeeId,
      attendanceDate: _date,
      checkIn: _checkIn,
      checkOut: _checkOut,
      checkOutShown: _checkOutShown,
      breakDuration: _break.text,
      attendanceStatus: _status,
      shiftId: _shiftId,
      remarks: _remarks.text,
    );
    setState(() => _saving = true);
    try {
      await HrRepository.of(context).updateAttendance(recordId(widget.record), payload);
      if (!mounted) return;
      showSnack(context, 'Attendance ${js(payload['attendanceId'])} updated.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to save attendance.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final fine = liveLateFineInfo(
      checkIn: _checkIn,
      shiftId: _shiftId,
      status: _status,
      activeShifts: _shifts,
      fineSettings: d.fineSettings,
    );
    final today = DateUtils.dateOnly(DateTime.now());
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AttReadOnlyField(
            value: sOr(widget.record['attendanceId']),
            label: 'Attendance ID',
            requiredMessage: 'Attendance ID is required',
          ),
          _gap,
          AttSelectField(
            label: 'Employee ID',
            hint: 'Select employee',
            value: _employeeId,
            options: employeeOptions(d.employees),
            requiredMessage: 'Select employee',
            onChanged: _onEmployee,
          ),
          _gap,
          AttTextField(
            controller: _name,
            label: 'Employee Name',
            readOnly: true,
            requiredMessage: 'Employee Name is required',
          ),
          _gap,
          AttTextField(controller: _role, label: 'Role', readOnly: true, requiredMessage: 'Role is required'),
          _gap,
          AttTextField(
            controller: _designation,
            label: 'Designation',
            readOnly: true,
            requiredMessage: 'Designation is required',
          ),
          _gap,
          AttSelectField(
            label: 'Shift (HR Settings)',
            hint: 'Select shift',
            value: _shiftId,
            clearable: true,
            options: [
              for (final s in _shifts)
                ('${js(s['shiftName'])} (${js(s['startTime'])}–${js(s['endTime'])})', shiftKey(s)),
            ],
            onChanged: _onShift,
          ),
          _gap,
          AttDateField(
            label: 'Attendance Date',
            value: _date,
            firstDate: today,
            lastDate: today,
            requiredMessage: 'Select date',
            onChanged: (v) => setState(() => _date = v),
          ),
          _gap,
          AttTimeField(
            label: 'Check-in Time',
            value: _checkIn,
            help: fine?.message,
            onChanged: (t) {
              _checkIn = t;
              _recalculate();
            },
          ),
          if (_checkOutShown) ...[
            _gap,
            AttTimeField(
              label: 'Check-out Time',
              value: _checkOut,
              onChanged: (t) {
                _checkOut = t;
                _recalculate();
              },
            ),
            _gap,
            TextFormField(
              controller: _break,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Break Duration (Mins)', hintText: 'Enter break mins'),
              validator: (v) {
                final n = num.tryParse((v ?? '').trim());
                if ((v ?? '').trim().isEmpty || n == null) return null;
                return n < 0 || n > 240 ? 'Break Duration (Mins) must be between 0 and 240' : null;
              },
              onChanged: (_) => _recalculate(),
            ),
            _gap,
            AttReadOnlyField(value: jsNum(_total), label: 'Total Working Hours', requiredMessage: 'Required'),
            _gap,
            AttReadOnlyField(value: jsNum(_overtime), label: 'Overtime Hours'),
          ],
          _gap,
          PanelDropdown<String>(
            label: 'Attendance Status',
            hint: 'Select attendance status',
            value: _status,
            items: attendanceStatuses,
            required: true,
            requiredMessage: 'Select status',
            onChanged: (v) {
              _status = v;
              _recalculate();
            },
          ),
          _gap,
          AttTextField(controller: _remarks, label: 'Remarks', hint: 'Optional remarks...', maxLines: 2),
          _buttons(context, label: 'Update Attendance', saving: _saving, onSave: _save),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Leave request (Create / HR edit)
// ═══════════════════════════════════════════════════════════════════════════

/// [onAddLeaveType] is the page's `handleAddLeaveType` (HR's SelectWithAdd).
Future<bool> showLeaveSheet(
  BuildContext context, {
  required AttendanceData data,
  required List<(String, String)> leaveTypeOptions,
  required ValueChanged<String> onAddLeaveType,
  Json? record,
}) async {
  final saved = await showPanelSheet<bool>(
    context,
    title: record != null ? 'Edit Leave Request — ${sOr(record['leaveRequestId'])}' : 'Create Leave Request',
    builder: (_) => _LeaveForm(data: data, record: record, options: leaveTypeOptions, onAdd: onAddLeaveType),
  );
  return saved ?? false;
}

class _LeaveForm extends StatefulWidget {
  const _LeaveForm({required this.data, required this.record, required this.options, required this.onAdd});
  final AttendanceData data;
  final Json? record;
  final List<(String, String)> options;
  final ValueChanged<String> onAdd;

  @override
  State<_LeaveForm> createState() => _LeaveFormState();
}

class _LeaveFormState extends State<_LeaveForm> {
  final _form = GlobalKey<FormState>();
  late final _reason = TextEditingController(text: sOr(widget.record?['reason']));
  late final _remarks = TextEditingController(text: sOr(widget.record?['approvalRemarks']));
  final _added = <(String, String)>[];
  String? _employeeId;
  String? _leaveType;
  DateTime? _from;
  DateTime? _to;
  String? _duration;
  num _days = 1;
  String? _approvalStatus;
  String? _approvedBy;
  bool _saving = false;

  bool get _hr => widget.data.isLogsViewer;

  @override
  void initState() {
    super.initState();
    final r = widget.record;
    final now = DateTime.now();
    if (r != null) {
      _employeeId = sOr(r['employeeId']);
      _leaveType = r['leaveType'] == null ? null : js(r['leaveType']);
      _from = truthy(r['fromDate']) ? parseDay(r['fromDate']) : now;
      _to = truthy(r['toDate']) ? parseDay(r['toDate']) : now;
      _days = jsNumberOf(r['totalLeaveDays'] ?? 1);
      _duration = sOr(r['leaveDuration'], 'Full Day');
      _approvalStatus = sOr(r['approvalStatus'], 'Pending');
      _approvedBy = truthy(r['approvedBy']) ? js(r['approvedBy']) : null;
    } else {
      if (!_hr) _employeeId = sOr(widget.data.currentEmployeeId);
      _from = now;
      _to = now;
      _days = 1;
      _duration = 'Full Day';
      _approvalStatus = 'Pending';
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    _remarks.dispose();
    super.dispose();
  }

  /// SelectWithAdd: the options plus the ones added here (deduplicated).
  List<(String, String)> get _options {
    final seen = <String>{};
    return [
      for (final o in [...widget.options, ..._added])
        if (o.$2.trim().isNotEmpty && seen.add(o.$2.trim().toLowerCase())) o,
    ];
  }

  void _recalculate() => setState(() => _days = calculateLeaveDays(_from, _to, _duration ?? 'Full Day'));

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final editing = widget.record;
    final payload = leavePayload(
      employeeId: _hr ? _employeeId : null,
      currentEmployeeId: widget.data.currentEmployeeId,
      leaveType: _leaveType,
      fromDate: _from,
      toDate: _to,
      leaveDuration: _duration,
      reason: _reason.text,
      hrEdit: _hr && editing != null,
      approvalStatus: _approvalStatus,
      approvedBy: _approvedBy,
      approvalRemarks: _remarks.text,
    );
    setState(() => _saving = true);
    final repo = HrRepository.of(context);
    try {
      if (editing != null) {
        await repo.updateLeaveRequest(recordId(editing), payload);
        if (!mounted) return;
        showSnack(context, 'Leave request ${sOr(editing['leaveRequestId'])} updated.');
      } else {
        await repo.createLeaveRequest(payload);
        if (!mounted) return;
        showSnack(context, 'Leave request submitted.');
      }
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to save leave request.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final employees = employeeOptions(d.employees);
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_hr) ...[
            AttSelectField(
              label: 'Employee',
              hint: 'Select employee',
              value: _employeeId,
              options: employees,
              requiredMessage: 'Select employee',
              onChanged: (v) => setState(() => _employeeId = v),
            ),
            _gap,
          ],
          AttSelectField(
            label: 'Leave Type',
            hint: _hr ? 'Select or add leave type' : 'Select leave type',
            value: _leaveType,
            options: _options,
            requiredMessage: 'Select leave type',
            onAdd: _hr
                ? (v) {
                    widget.onAdd(v);
                    setState(() => _added.add((v, v)));
                  }
                : null,
            onChanged: (v) => setState(() => _leaveType = v),
          ),
          _gap,
          AttDateField(
            label: 'From Date',
            value: _from,
            requiredMessage: 'Select from date',
            onChanged: (v) {
              _from = v;
              _recalculate();
            },
          ),
          _gap,
          AttDateField(
            label: 'To Date',
            value: _to,
            requiredMessage: 'Select to date',
            onChanged: (v) {
              _to = v;
              _recalculate();
            },
          ),
          _gap,
          PanelDropdown<String>(
            label: 'Leave Duration',
            hint: 'Select leave duration',
            value: _duration,
            items: leaveDurations,
            required: true,
            requiredMessage: 'Select duration',
            onChanged: (v) {
              _duration = v;
              _recalculate();
            },
          ),
          _gap,
          AttReadOnlyField(value: jsNum(_days), label: 'Total Leave Days', requiredMessage: 'Required'),
          if (_hr) ...[
            _gap,
            PanelDropdown<String>(
              label: 'Approval Status',
              hint: 'Select approval status',
              value: _approvalStatus,
              items: approvalStatuses,
              required: true,
              requiredMessage: 'Select approval status',
              onChanged: (v) => setState(() => _approvalStatus = v),
            ),
            _gap,
            AttSelectField(
              label: 'Approved By',
              hint: 'Select approver',
              value: _approvedBy,
              options: employees,
              clearable: true,
              onChanged: (v) => setState(() => _approvedBy = v),
            ),
          ],
          _gap,
          AttTextField(
            controller: _reason,
            label: 'Reason for Leave',
            hint: 'Reason for leave request...',
            maxLines: 2,
            requiredMessage: 'Enter reason for leave',
          ),
          if (_hr) ...[
            _gap,
            AttTextField(
              controller: _remarks,
              label: 'Approval Remarks',
              hint: 'Approver remarks (optional)...',
              maxLines: 2,
            ),
          ],
          _buttons(
            context,
            label: widget.record != null ? 'Update Leave Request' : 'Submit Leave Request',
            saving: _saving,
            onSave: _save,
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Permission request (Apply / HR edit)
// ═══════════════════════════════════════════════════════════════════════════

Future<bool> showPermissionSheet(BuildContext context, {required AttendanceData data, Json? record}) async {
  final saved = await showPanelSheet<bool>(
    context,
    title: record != null ? 'Edit Permission — ${sOr(record['permissionId'])}' : 'Apply Hourly Permission',
    builder: (_) => _PermissionForm(data: data, record: record),
  );
  return saved ?? false;
}

class _PermissionForm extends StatefulWidget {
  const _PermissionForm({required this.data, required this.record});
  final AttendanceData data;
  final Json? record;

  @override
  State<_PermissionForm> createState() => _PermissionFormState();
}

class _PermissionFormState extends State<_PermissionForm> {
  final _form = GlobalKey<FormState>();
  late final _reason = TextEditingController(text: sOr(widget.record?['reason']));
  String? _employeeId;
  DateTime? _date;
  TimeOfDay? _from;
  TimeOfDay? _to;
  num _hours = 1.5;
  String? _approvalStatus;
  String? _approvedBy;
  bool _saving = false;

  bool get _hr => widget.data.isLogsViewer;

  @override
  void initState() {
    super.initState();
    final r = widget.record;
    const start = TimeOfDay(hour: 16, minute: 30);
    const end = TimeOfDay(hour: 18, minute: 0);
    if (r != null) {
      _employeeId = sOr(r['employeeId']);
      _date = truthy(r['permissionDate']) ? parseDay(r['permissionDate']) : DateTime.now();
      _from = truthy(r['fromTime']) ? parseTimeOfDay(r['fromTime']) : start;
      _to = truthy(r['toTime']) ? parseTimeOfDay(r['toTime']) : end;
      _hours = jsNumberOf(r['permissionHours']);
      _approvalStatus = r['approvalStatus'] == null ? null : js(r['approvalStatus']);
      _approvedBy = truthy(r['approvedBy']) ? js(r['approvedBy']) : null;
    } else {
      if (!_hr) _employeeId = sOr(widget.data.currentEmployeeId);
      _date = DateTime.now();
      _from = start;
      _to = end;
      _hours = 1.5;
      _approvalStatus = 'Pending';
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _recalculate() => setState(() => _hours = permissionHoursBetween(_from, _to));

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final d = widget.data;
    final editing = widget.record;
    final warning = permissionLimitWarning(
      policy: d.permissionPolicy,
      hours: _hours,
      employeeId: _hr || editing != null ? _employeeId : null,
      editingId: editing?['id'],
      permissionRequests: d.permissionRequests,
      permissionDate: _date,
    );
    if (warning != null) {
      showSnack(context, warning);
      return;
    }
    final payload = permissionPayload(
      employeeId: _hr ? _employeeId : null,
      currentEmployeeId: d.currentEmployeeId,
      permissionDate: _date,
      fromTime: _from,
      toTime: _to,
      reason: _reason.text,
      hrEdit: _hr && editing != null,
      employees: d.employees,
      approvalStatus: _approvalStatus,
      approvedBy: _approvedBy,
    );
    setState(() => _saving = true);
    final repo = HrRepository.of(context);
    try {
      if (editing != null) {
        await repo.updatePermissionRequest(recordId(editing), payload);
        if (!mounted) return;
        showSnack(context, 'Permission ${sOr(editing['permissionId'])} updated.');
      } else {
        await repo.createPermissionRequest(payload);
        if (!mounted) return;
        showSnack(context, 'Permission submitted.');
      }
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        showWebError(context, e, 'Failed to save permission request.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final policy = d.permissionPolicy;
    final employees = employeeOptions(d.employees);
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (policy != null) ...[
            AttAlert(
              message:
                  'Policy: Max ${js(policy['maxHoursPerPermission'])} hrs/request · '
                  'Max ${js(policy['maxHoursPerMonth'])} hrs/month',
            ),
            _gap,
          ],
          if (_hr) ...[
            AttSelectField(
              label: 'Employee',
              hint: 'Select employee',
              value: _employeeId,
              options: employees,
              requiredMessage: 'Select employee',
              onChanged: (v) => setState(() => _employeeId = v),
            ),
            _gap,
          ],
          AttDateField(
            label: 'Permission Date',
            value: _date,
            requiredMessage: 'Select date',
            onChanged: (v) => setState(() => _date = v),
          ),
          _gap,
          AttTimeField(
            label: 'From Time',
            value: _from,
            use12Hours: true,
            requiredMessage: 'Select start time',
            onChanged: (t) {
              _from = t;
              _recalculate();
            },
          ),
          _gap,
          AttTimeField(
            label: 'To Time',
            value: _to,
            use12Hours: true,
            requiredMessage: 'Select end time',
            onChanged: (t) {
              _to = t;
              _recalculate();
            },
          ),
          _gap,
          AttReadOnlyField(
            value: jsNum(_hours),
            label: 'Permission Hours',
            requiredMessage: 'Permission Hours is required',
          ),
          if (_hr) ...[
            _gap,
            PanelDropdown<String>(
              label: 'Approval Status',
              hint: 'Select approval status',
              value: _approvalStatus,
              items: approvalStatuses,
              required: true,
              requiredMessage: 'Approval Status is required',
              onChanged: (v) => setState(() => _approvalStatus = v),
            ),
            _gap,
            AttSelectField(
              label: 'Approved By',
              hint: 'Select approver',
              value: _approvedBy,
              options: employees,
              clearable: true,
              onChanged: (v) => setState(() => _approvedBy = v),
            ),
          ],
          _gap,
          AttTextField(
            controller: _reason,
            label: 'Reason',
            hint: 'Enter reason for hourly permission...',
            maxLines: 2,
            requiredMessage: 'Enter reason',
          ),
          _buttons(
            context,
            label: widget.record != null ? 'Update Permission' : 'Submit Permission',
            saving: _saving,
            onSave: _save,
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Reject (HR Rejection Remarks modal)
// ═══════════════════════════════════════════════════════════════════════════

/// [leave] picks the leave or the permission reject call.
Future<bool> showRejectDialog(BuildContext context, {required bool leave, required Json record}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _RejectDialog(leave: leave, record: record),
  );
  return ok ?? false;
}

class _RejectDialog extends StatefulWidget {
  const _RejectDialog({required this.leave, required this.record});
  final bool leave;
  final Json record;

  @override
  State<_RejectDialog> createState() => _RejectDialogState();
}

class _RejectDialogState extends State<_RejectDialog> {
  final _remarks = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _reject() async {
    final remarks = _remarks.text.trim();
    if (remarks.isEmpty) {
      showSnack(context, 'Please enter rejection remarks.');
      return;
    }
    setState(() => _saving = true);
    final repo = HrRepository.of(context);
    final r = widget.record;
    try {
      if (widget.leave) {
        await repo.rejectLeaveRequest(recordId(r), {'rejectionRemarks': remarks});
        if (!mounted) return;
        showSnack(context, '${js(r['leaveRequestId'])} rejected.');
      } else {
        await repo.rejectPermissionRequest(recordId(r), {'rejectionRemarks': remarks});
        if (!mounted) return;
        showSnack(context, '${js(r['permissionId'])} rejected.');
      }
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to reject request.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return AlertDialog(
      title: Text('Reject ${widget.leave ? 'Leave' : 'Permission'} Request'),
      content: TextField(
        controller: _remarks,
        maxLines: 3,
        decoration: const InputDecoration(
          labelText: 'Rejection Remarks *',
          hintText: 'Enter reason for rejecting this request...',
          alignLabelWithHint: true,
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.danger, foregroundColor: Colors.white),
          onPressed: _saving ? null : _reject,
          child: const Text('Confirm Reject'),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Request Asset (employee) and Return Asset
// ═══════════════════════════════════════════════════════════════════════════

Future<bool> showAssetRequestSheet(BuildContext context, {required AttendanceData data}) async {
  final saved = await showPanelSheet<bool>(
    context,
    title: 'Request Asset',
    builder: (_) => _AssetRequestForm(data: data),
  );
  return saved ?? false;
}

class _AssetRequestForm extends StatefulWidget {
  const _AssetRequestForm({required this.data});
  final AttendanceData data;

  @override
  State<_AssetRequestForm> createState() => _AssetRequestFormState();
}

class _AssetRequestFormState extends State<_AssetRequestForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _reason = TextEditingController();
  String? _category = 'Laptop';
  String? _priority = 'Medium';
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await HrRepository.of(context).createAssetRequest(
        assetRequestPayload(
          employeeId: widget.data.currentEmployeeId,
          assetName: _name.text,
          assetCategory: _category,
          priority: _priority,
          reason: _reason.text,
        ),
      );
      if (!mounted) return;
      showSnack(context, 'Asset request submitted.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to save asset request.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AttTextField(
            controller: _name,
            label: 'Asset Name / Requirement',
            hint: 'e.g. Laptop, Mobile Phone, Sim Card',
            requiredMessage: 'Enter asset name',
          ),
          _gap,
          PanelDropdown<String>(
            label: 'Category',
            hint: 'Select category',
            value: _category,
            items: assetCategoryOptions(d.customAssetCategories, d.assetRequests),
            required: true,
            requiredMessage: 'Select category',
            onChanged: (v) => setState(() => _category = v),
          ),
          _gap,
          PanelDropdown<String>(
            label: 'Priority',
            value: _priority,
            items: assetPriorities,
            required: true,
            requiredMessage: 'Select priority',
            onChanged: (v) => setState(() => _priority = v),
          ),
          _gap,
          AttTextField(
            controller: _reason,
            label: 'Reason',
            hint: 'Explain why this asset is needed...',
            maxLines: 3,
            requiredMessage: 'Enter reason for asset request',
          ),
          _buttons(context, label: 'Submit Request', saving: _saving, onSave: _save),
        ],
      ),
    );
  }
}

Future<bool> showReturnAssetSheet(BuildContext context, {required Json allocation}) async {
  final saved = await showPanelSheet<bool>(
    context,
    title: 'Return Asset — ${sOr(allocation['assetName'])}',
    builder: (_) => _ReturnAssetForm(allocation: allocation),
  );
  return saved ?? false;
}

class _ReturnAssetForm extends StatefulWidget {
  const _ReturnAssetForm({required this.allocation});
  final Json allocation;

  @override
  State<_ReturnAssetForm> createState() => _ReturnAssetFormState();
}

class _ReturnAssetFormState extends State<_ReturnAssetForm> {
  final _form = GlobalKey<FormState>();
  late final _accessories = TextEditingController(text: sOr(widget.allocation['accessoriesProvided']));
  String? _reason = 'Work Completed';
  String? _condition = 'Good';
  bool _saving = false;

  @override
  void dispose() {
    _accessories.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await HrRepository.of(context).submitAssetReturn(
        assetReturnPayload(
          allocation: widget.allocation,
          returnReason: _reason,
          returnCondition: _condition,
          accessoriesReturned: _accessories.text,
        ),
      );
      if (!mounted) return;
      showSnack(context, 'Asset return submitted for HR verification.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to submit asset return.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelDropdown<String>(
            label: 'Return Reason',
            value: _reason,
            items: returnReasons,
            required: true,
            requiredMessage: 'Return Reason is required',
            onChanged: (v) => setState(() => _reason = v),
          ),
          _gap,
          PanelDropdown<String>(
            label: 'Asset Condition',
            value: _condition,
            items: returnConditions,
            required: true,
            requiredMessage: 'Asset Condition is required',
            onChanged: (v) => setState(() => _condition = v),
          ),
          _gap,
          AttTextField(controller: _accessories, label: 'Accessories Returned', hint: 'e.g. Charger, Mouse, Bag'),
          _buttons(context, label: 'Submit Return', saving: _saving, onSave: _save),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Attendance history drawer and deduction breakdown modal
// ═══════════════════════════════════════════════════════════════════════════

Widget _descriptions(BuildContext context, List<(String, String)> items) {
  final c = context.panel;
  return Container(
    decoration: BoxDecoration(
      border: Border.all(color: c.borderCard),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      children: [
        for (var i = 0; i < items.length; i++)
          Container(
            decoration: BoxDecoration(
              border: i == 0 ? null : Border(top: BorderSide(color: c.borderCard)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 120,
                  child: Text(items[i].$1, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                ),
                Expanded(
                  child: Text(
                    items[i].$2,
                    style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// `historyDrawerEmp` = `{employeeId, employeeName, ...employee}`.
Future<void> showHistorySheet(BuildContext context, {required AttendanceData data, required Json employee}) {
  final records = [
    for (final r in data.dailyRecords)
      if (r['employeeId'] == employee['employeeId']) r,
  ];
  return showPanelSheet<void>(
    context,
    title: '${js(employee['employeeName'])} (${js(employee['employeeId'])}) — Attendance History',
    builder: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _descriptions(ctx, [
          ('Department', sOr(employee['department'], 'Operations')),
          ('Designation', sOr(employee['designation'], '—')),
          ('Assigned Shift', sOr(resolveEmployeeShift(employee, data.shiftSettings)['shiftName'], 'Day Shift')),
        ]),
        const SizedBox(height: 14),
        InlinePager<Json>(
          items: records,
          pageSize: 8,
          empty: const TableEmpty(icon: Icons.inbox_outlined, title: 'No data'),
          itemBuilder: (_, r) => DailyCard(record: r, data: data, showEmployee: false),
        ),
      ],
    ),
  );
}

Future<void> showDeductionBreakdownSheet(BuildContext context, DeductionRow row) {
  return showPanelSheet<void>(
    context,
    title: 'Estimated Deduction Breakdown — ${row.employeeName}',
    builder: (ctx) {
      final c = ctx.panel;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _descriptions(ctx, [
            ('Monthly Salary', formatCurrencyWeb(row.monthlySalary)),
            ('Working Days', '${row.totalWorkingDays}'),
            ('Daily Salary', formatCurrencyWeb(row.dailySalary)),
            ('Hourly Salary', formatCurrencyWeb(row.hourlySalary)),
          ]),
          const SizedBox(height: 14),
          for (final line in row.breakdown)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 9),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.borderCard)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          line.label,
                          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                        ),
                        Text(line.formula, style: AppFonts.panel(size: 12, color: c.textMuted)),
                      ],
                    ),
                  ),
                  Text(
                    formatCurrencyWeb(line.amount),
                    style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          AmountLine(
            'Total Estimated Deduction:',
            formatCurrencyWeb(row.totalEstimatedDeduction),
            color: const Color(0xFFDC2626),
            bold: true,
          ),
          AmountLine(
            'Estimated Net Salary:',
            formatCurrencyWeb(row.estimatedNetSalary),
            color: const Color(0xFF16A34A),
            bold: true,
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}

// ═══════════════════════════════════════════════════════════════════════════
// FilterDataBar "Filter Data" conditions
// ═══════════════════════════════════════════════════════════════════════════

/// Returns the applied conditions (empty after Clear), or null when dismissed.
Future<List<FilterCondition>?> showConditionsSheet(
  BuildContext context, {
  required List<FilterCondition> applied,
  required List<AttFilterField> fields,
}) {
  return showModalBottomSheet<List<FilterCondition>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (_) => _ConditionsSheet(initial: [for (final c in applied) c.copy()], fields: fields),
  );
}

class _ConditionsSheet extends StatefulWidget {
  const _ConditionsSheet({required this.initial, required this.fields});
  final List<FilterCondition> initial;
  final List<AttFilterField> fields;

  @override
  State<_ConditionsSheet> createState() => _ConditionsSheetState();
}

class _ConditionsSheetState extends State<_ConditionsSheet> {
  late final List<FilterCondition> _draft = widget.initial;

  AttFilterField _meta(String key) => widget.fields.firstWhere((f) => f.key == key, orElse: () => widget.fields.first);

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: Row(
                children: [
                  Icon(Icons.filter_alt_outlined, color: c.action, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Filter Data',
                    style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                children: [
                  if (_draft.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Column(
                        children: [
                          Icon(Icons.filter_alt_outlined, size: 32, color: c.textSubtle),
                          const SizedBox(height: 10),
                          Text(
                            'No filters added yet',
                            style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Add a condition below to filter attendance records',
                            textAlign: TextAlign.center,
                            style: AppFonts.panel(size: 12.5, color: c.textMuted),
                          ),
                        ],
                      ),
                    )
                  else
                    for (final cond in _draft) _condition(cond),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _draft.add(FilterCondition(widget.fields.first.key))),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: c.action,
                      backgroundColor: c.actionSoft,
                      side: BorderSide(color: c.actionBorder),
                      minimumSize: const Size.fromHeight(42),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Filter Condition'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(context, <FilterCondition>[]),
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                          child: const Text('Clear Filters'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => Navigator.pop(context, [
                            for (final c in _draft)
                              if (c.field.isNotEmpty && c.value.trim().isNotEmpty) c,
                          ]),
                          style: FilledButton.styleFrom(
                            backgroundColor: c.action,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(42),
                          ),
                          child: const Text('Apply'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _condition(FilterCondition cond) {
    final c = context.panel;
    final meta = _meta(cond.field);
    return Container(
      key: ObjectKey(cond),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 12),
      decoration: BoxDecoration(
        color: c.bgSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: PanelDropdown<String>(
                  label: 'Field',
                  value: meta.key,
                  items: [for (final f in widget.fields) f.key],
                  itemLabel: (k) => _meta(k).label,
                  onChanged: (k) {
                    if (k == null || k == cond.field) return;
                    setState(() {
                      cond.field = k;
                      cond.value = '';
                    });
                  },
                ),
              ),
              IconButton(
                tooltip: 'Remove',
                icon: Icon(Icons.close_rounded, size: 18, color: c.danger),
                onPressed: () => setState(() => _draft.remove(cond)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: meta.isDate
                ? AttDateField(
                    key: ValueKey('date-${cond.field}'),
                    label: 'Value',
                    value: parseDay(cond.value),
                    onChanged: (v) => setState(() => cond.value = ymd(v)),
                  )
                : AttSelectField(
                    key: ValueKey('sel-${cond.field}'),
                    label: 'Value',
                    hint: 'Select ${meta.label}',
                    value: cond.value.isEmpty ? null : cond.value,
                    options: meta.options,
                    onChanged: (v) => setState(() => cond.value = v ?? ''),
                  ),
          ),
        ],
      ),
    );
  }
}
