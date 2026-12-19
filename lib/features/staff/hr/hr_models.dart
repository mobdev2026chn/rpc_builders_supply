import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';

// Light wrappers over the HR documents returned by the Express backend
// (models/employee, attendance, payroll, incentive). Every getter is
// defensive: the web panel sends whole rows back, so fields may be missing,
// strings, or populated refs.

/// Permission submodule keys of `hr-management` (same as the web routes).
class HrKeys {
  HrKeys._();
  static const dashboard = 'hr-dashboard';
  static const staff = 'hr-staff';
  static const attendance = 'hr-attendance';
  static const payroll = 'hr-payroll';
  static const incentives = 'hr-incentives';
}

// ─── Option lists (live web bundle: V6, G6, Q6, U9 and the form defaults) ──────

/// `V6` without "All": the department select of the staff page.
const hrDepartments = [
  'Sales',
  'Accounts',
  'HR',
  'Purchase',
  'Dispatch',
  'Inventory',
  'Operations',
  'Management',
];
const employeeStatuses = ['Active', 'On Leave', 'Inactive', 'Resigned', 'Terminated'];
const attendanceStatuses = ['Present', 'Late', 'Absent', 'Leave', 'Half Day'];
const leaveTypes = ['None', 'Casual', 'Sick', 'Paid', 'Unpaid'];
const payrollStatuses = ['Paid', 'Approved', 'Pending Approval', 'Hold'];
const payrollPaymentModes = ['Bank Transfer', 'Cheque', 'UPI', 'Cash'];
const incentiveStatuses = ['Approved', 'Pending Approval', 'Disbursed', 'Rejected'];
const incentiveMetricTypes = ['Sales Volume', 'Closed Leads', 'Collections', 'On-time Delivery', 'Custom'];
const incentiveRateTypes = ['Percentage', 'Fixed Amount', 'Tiered'];

/// Standard shift used by "Mark All Present" and new attendance entries.
const defaultPunchIn = '09:30 AM';
const defaultPunchOut = '06:00 PM';

/// The payroll and incentive pages fall back to this month (hardcoded on the
/// web) when the month filter is "All": Run Monthly Payroll, new payroll entry,
/// new incentive claim.
const webDefaultMonth = 'Aug 2026';

/// Month filter of the payroll and incentive pages:
/// `['All', 'Aug 2026', 'Sep 2026', 'Oct 2026', ...months of the loaded rows]`.
List<String> webMonthOptions(Iterable<String> loadedMonths) {
  final out = <String>['All', 'Aug 2026', 'Sep 2026', 'Oct 2026'];
  for (final m in loadedMonths) {
    if (m.isNotEmpty && !out.contains(m)) out.add(m);
  }
  return out;
}

// ─── Status colours: the web's EditableStatusSelect tone maps. `info` has no
// colour in that map, so those statuses show as the neutral grey tag. ─────────

const _green = Color(0xFF16A34A);
const _amber = Color(0xFFCA8A04);
const _red = Color(0xFFDC2626);
const _slate = Color(0xFF64748B);

/// S0e: Present success, Late warning, Absent danger, Leave neutral, Half Day info.
Color attendanceColor(String status) => switch (status.toLowerCase()) {
  'present' => _green,
  'late' => _amber,
  'absent' => _red,
  _ => _slate,
};

/// Z6: Paid success, Approved info, Pending Approval warning, Hold danger.
Color payrollStatusColor(String status) => switch (status) {
  'Paid' => _green,
  'Pending Approval' => _amber,
  'Hold' => _red,
  _ => _slate,
};

/// u6e: Approved success, Disbursed info, Pending Approval warning, Rejected danger.
Color incentiveStatusColor(String status) => switch (status) {
  'Approved' => _green,
  'Pending Approval' => _amber,
  'Rejected' => _red,
  _ => _slate,
};

Color employeeStatusColor(String status) => switch (status) {
  'Active' => _green,
  'On Leave' => _amber,
  'Terminated' => _red,
  _ => _slate,
};

/// h0e: Verified success, Pending warning.
Color bankStatusColor(bool verified) => verified ? _green : _amber;

// ─── Web formatters ──────────────────────────────────────────────────────────

/// `m1`: `—` for a missing value, else `₹` + `toLocaleString('en-IN')`.
String m1(Object? v) {
  if (v == null || v == '') return '—';
  return Fmt.inr(v is num ? v : num.tryParse('$v') ?? 0);
}

/// `h1`: `—` for a missing date, else `DD MMM YYYY`; an unparsable value is shown as is.
String h1(Object? v) {
  if (v == null || v == '') return '—';
  final d = v is DateTime ? v : DateTime.tryParse('$v');
  return d == null ? '$v' : Fmt.date(d.isUtc ? d.toLocal() : d);
}

/// JS `Number(x) || 0` for a form field.
num jsNumber(String text) => num.tryParse(text.replaceAll(',', '').trim()) ?? 0;

// ─── Date / time helpers ───────────────────────────────────────────────────────

final _monthFmt = DateFormat('MMM yyyy');
final _dateKeyFmt = DateFormat('yyyy-MM-dd');
final _clockFmt = DateFormat('hh:mm a');

/// "Aug 2026" — the month key payroll and incentive records use.
String monthLabel(DateTime d) => _monthFmt.format(d);

DateTime? parseMonthLabel(String s) {
  final v = s.trim();
  if (v.isEmpty) return null;
  try {
    return _monthFmt.parseStrict(v);
  } catch (_) {
    final iso = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(v);
    if (iso != null) return DateTime(int.parse(iso[1]!), int.parse(iso[2]!));
    return null;
  }
}

/// Recent months (two ahead, twelve back) plus any month found in the data,
/// newest first — replaces the web's fixed "Aug / Sep / Oct 2026" options.
List<String> monthOptions(Iterable<String> existing) {
  final now = DateTime.now();
  final set = <String>{};
  for (var i = -2; i < 12; i++) {
    set.add(monthLabel(DateTime(now.year, now.month - i)));
  }
  set.addAll(existing.map((m) => m.trim()).where((m) => m.isNotEmpty));
  final list = set.toList()
    ..sort((a, b) {
      final da = parseMonthLabel(a), db = parseMonthLabel(b);
      if (da == null || db == null) return a.compareTo(b);
      return db.compareTo(da);
    });
  return list;
}

/// Attendance dates are stored as `YYYY-MM-DD` strings.
String dateKey(DateTime d) => _dateKeyFmt.format(d);

/// "09:30 AM" — the punch time format the web TimePicker writes.
String formatClock(TimeOfDay t) => _clockFmt.format(DateTime(2000, 1, 1, t.hour, t.minute));

String nowClock() => formatClock(TimeOfDay.now());

TimeOfDay? parseClock(String s) {
  final m = RegExp(r'(\d{1,2}):(\d{2})\s*([AaPp][Mm])?').firstMatch(s);
  if (m == null) return null;
  var h = int.parse(m[1]!);
  final min = int.parse(m[2]!);
  final period = m[3]?.toUpperCase();
  if (period == 'PM' && h < 12) h += 12;
  if (period == 'AM' && h == 12) h = 0;
  if (h > 23 || min > 59) return null;
  return TimeOfDay(hour: h, minute: min);
}

/// Hours between two punch times, as the backend computes them.
double? hoursBetween(String inTime, String outTime) {
  final a = parseClock(inTime), b = parseClock(outTime);
  if (a == null || b == null) return null;
  final mins = (b.hour * 60 + b.minute) - (a.hour * 60 + a.minute);
  if (mins <= 0) return null;
  return double.parse((mins / 60).toStringAsFixed(1));
}

String _clockOrEmpty(dynamic v) {
  final s = v is String ? v.trim() : '';
  return s == '—' || s == '-' ? '' : s;
}

/// `basicSalary || salary` — a stored 0 falls through like JS `||`.
num _firstPositive(Json raw, List<String> paths) {
  for (final p in paths) {
    final v = numOrNull(raw, [p]);
    if (v != null && v != 0) return v;
  }
  return 0;
}

// ─── Models ───────────────────────────────────────────────────────────────────

class Employee {
  Employee(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get employeeId => str(raw, const ['employeeId']);
  String get name => str(raw, const ['name', 'fullName'], 'Employee');
  String get designation => str(raw, const ['designation', 'role']);
  String get department => str(raw, const ['department']);
  String get mobile => str(raw, const ['mobile', 'phone']);
  String get email => str(raw, const ['email']);
  String get address => str(raw, const ['address']);
  String get experience => str(raw, const ['experience']);
  DateTime? get joiningDate => dateOrNull(raw, const ['joiningDate']);
  num get salary => _firstPositive(raw, const ['basicSalary', 'salary']);
  num get allowances => numOr(raw, const ['allowances']);
  num? get target {
    final t = numOrNull(raw, const ['target']);
    return t == null || t == 0 ? null : t;
  }

  String get incentiveRule => str(raw, const ['incentiveRule']);
  bool get bankVerified => boolOr(raw, const ['bankVerified']);
  String bank(String key) => str(raw, ['bankDetails.$key']);
  String get status => str(raw, const ['status'], 'Active');
  String get photo => str(raw, const ['employeephoto', 'image']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);

  /// Option label of the attendance and payroll "Select Staff Member" selects:
  /// `${name} (${employeeId||'EMP'}) — ${designation||department||'Staff'}`.
  String get pickerLabel {
    final d = str(raw, const ['designation']);
    final role = d.isNotEmpty ? d : (department.isNotEmpty ? department : 'Staff');
    return '${str(raw, const ['name'])} (${employeeId.isEmpty ? 'EMP' : employeeId}) — $role';
  }

  /// Option label of the incentive claim select: `— ${department||'Staff'}`.
  String get incentivePickerLabel =>
      '${str(raw, const ['name'])} (${employeeId.isEmpty ? 'EMP' : employeeId}) — '
      '${department.isEmpty ? 'Staff' : department}';

  /// `matched.employeeId || EMP-<last 4 of _id>` exactly like the web forms.
  String get effectiveEmployeeId {
    if (employeeId.isNotEmpty) return employeeId;
    final src = id.isEmpty ? '1001' : id;
    return 'EMP-${src.substring(src.length > 4 ? src.length - 4 : 0)}';
  }
}

class AttendanceEntry {
  AttendanceEntry(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get employeeRef => idOf(raw['employee']);
  String get employeeId => str(raw, const ['employeeId']);
  String get employeeName => str(raw, const ['employeeName', 'employee.name'], 'Employee');
  String get department => str(raw, const ['department']);
  String get date => str(raw, const ['date']);
  DateTime? get dateValue => DateTime.tryParse(date);
  String get punchIn => _clockOrEmpty(raw['punchIn']);
  String get punchOut => _clockOrEmpty(raw['punchOut']);
  num? get totalHours {
    final h = numOrNull(raw, const ['totalHours']);
    return h == null || h == 0 ? null : h;
  }

  String get status => str(raw, const ['status'], 'Present');
  String get leaveType => str(raw, const ['leaveType'], 'None');
  String get remarks => str(raw, const ['remarks']);
}

class PayrollEntry {
  PayrollEntry(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get employeeRef => idOf(raw['employee']);
  String get employeeId => str(raw, const ['employeeId']);
  String get employeeName => str(raw, const ['employeeName'], 'Staff');
  String get department => str(raw, const ['department']);
  String get designation => str(raw, const ['designation']);
  String get month => str(raw, const ['month']);
  num get basic => numOr(raw, const ['basic']);
  num get allowances => numOr(raw, const ['allowances']);
  num get incentive => numOr(raw, const ['incentive']);
  num get deductions => numOr(raw, const ['deductions']);
  num get pf => numOr(raw, const ['deductionsBreakdown.pf']);
  num get tax => numOr(raw, const ['deductionsBreakdown.tax']);
  num get leaveDeduction => numOr(raw, const ['deductionsBreakdown.leaveDeduction']);
  num get otherDeduction => numOr(raw, const ['deductionsBreakdown.other']);
  num get netPay => numOr(raw, const ['netPay']);
  String get status => str(raw, const ['status'], 'Pending Approval');
  DateTime? get paymentDate => dateOrNull(raw, const ['paymentDate']);
  String get paymentMode => str(raw, const ['paymentMode']);
  String get transactionRef => str(raw, const ['transactionRef']);
  String get notes => str(raw, const ['notes']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);

  /// Paid + Approved + Pending are "in the cycle"; Hold is parked.
  bool get isPending => status == 'Pending Approval' || status == 'Approved';
}

class IncentiveClaim {
  IncentiveClaim(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get employeeRef => idOf(raw['employee']);
  String get employeeId => str(raw, const ['employeeId']);
  String get employeeName => str(raw, const ['employeeName'], 'Staff');
  String get department => str(raw, const ['department']);
  String get month => str(raw, const ['month']);
  String get ruleName => str(raw, const ['ruleName']);
  num get targetAssigned => numOr(raw, const ['targetAssigned']);
  num get targetAchieved => numOr(raw, const ['targetAchieved']);

  /// `r.achievementPercentage || 100` like the web column.
  num get achievementPercentage {
    final p = numOrNull(raw, const ['achievementPercentage']);
    return p == null || p == 0 ? 100 : p;
  }

  num get incentiveAmount => numOr(raw, const ['incentiveAmount']);
  String get status => str(raw, const ['status'], 'Pending Approval');
  String get notes => str(raw, const ['notes']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
}

class IncentiveRule {
  IncentiveRule(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get name => str(raw, const ['name'], 'Scheme');
  String get department => str(raw, const ['department'], 'All');
  String get applicableRole => str(raw, const ['applicableRole'], 'All');
  String get metricType => str(raw, const ['metricType'], 'Sales Volume');
  String get rateType => str(raw, const ['rateType'], 'Percentage');
  num get rateValue => numOr(raw, const ['rateValue']);
  num get minTarget => numOr(raw, const ['minTarget']);
  String get description => str(raw, const ['description']);
  bool get isActive => boolOr(raw, const ['isActive'], true);

  /// `1.5%` or `₹1500`, as the web's "Reward Rate" column.
  String get rateLabel {
    final v = rateValue % 1 == 0 ? rateValue.toInt().toString() : rateValue.toString();
    return rateType == 'Percentage' ? '$v%' : '₹$v';
  }

  /// Suggested payout for an achieved value (Percentage of achieved, or the
  /// fixed amount once the minimum target is met). Null for tiered schemes.
  num? suggestedPayout(num achieved) {
    if (achieved < minTarget) return 0;
    return switch (rateType) {
      'Percentage' => (achieved * rateValue / 100).round(),
      'Fixed Amount' => rateValue,
      _ => null,
    };
  }
}

/// GET /hr/dashboard/stats (services/hrDashboard.service.js).
class HrStats {
  HrStats(this.raw);
  final Json raw;

  int get totalEmployees => numOr(raw, const ['totalEmployees']).toInt();
  int get verifiedCount => numOr(raw, const ['verifiedCount']).toInt();
  int get presentCount => numOr(raw, const ['presentCount']).toInt();
  int get absentCount => numOr(raw, const ['absentCount']).toInt();
  num get attendanceRate => numOr(raw, const ['attendanceRate']);
  num get totalPayrollCost => numOr(raw, const ['totalPayrollCost']);
  String get payrollMonth => str(raw, const ['payrollMonth']);
  List<Json> get departmentData => asJsonList(raw['departmentData']);
  /// `n.attendanceStatusData` (Present / Absent / Leave with their colours).
  List<Json> get attendanceStatusData => asJsonList(raw['attendanceStatusData']);
  List<Json> get weeklyAttendanceData => asJsonList(raw['weeklyAttendanceData']);
  List<Json> get deptSalaryData => asJsonList(raw['deptSalaryData']);
  List<Employee> get activeStaffPreview => asJsonList(raw['activeStaffPreview']).map(Employee.new).toList();
  int get compliancePercent => totalEmployees > 0 ? (verifiedCount / totalEmployees * 100).round() : 0;
}
