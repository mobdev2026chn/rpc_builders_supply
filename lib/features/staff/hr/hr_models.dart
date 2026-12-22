import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';

// Shared HR pieces: permission keys, the web's formatters and the employee
// wrapper used by every HR screen and the staff pickers. Each screen area
// (employees/, interviews/, attendance/, assets/, settings/) keeps its own
// models next to its screens.

/// Permission submodule keys of `hr-management` (data/permissionHierarchy.js
/// and the web's ERP_NAV_ITEMS children).
class HrKeys {
  HrKeys._();
  static const dashboard = 'hr-dashboard';
  static const staff = 'hr-staff';
  static const interviews = 'hr-interviews';
  static const attendance = 'hr-attendance';
  static const request = 'hr-request';
  static const payroll = 'hr-payroll';
  static const assets = 'hr-assets';
  static const settings = 'hr-settings';
}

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

/// "Aug 2026".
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

/// `YYYY-MM-DD`, the date key the attendance and request records use.
String dateKey(DateTime d) => _dateKeyFmt.format(d);

/// "09:30 AM".
String formatClock(TimeOfDay t) => _clockFmt.format(DateTime(2000, 1, 1, t.hour, t.minute));

String nowClock() => formatClock(TimeOfDay.now());

/// Parses "09:30 AM", "9:30" or "21:05" into a time of day.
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

/// `basicSalary || salary` — a stored 0 falls through like JS `||`.
num _firstPositive(Json raw, List<String> paths) {
  for (final p in paths) {
    final v = numOrNull(raw, [p]);
    if (v != null && v != 0) return v;
  }
  return 0;
}

// ─── Employee ─────────────────────────────────────────────────────────────────

/// A row of GET /employees (models/employee.model.js). The employees screens
/// add their own getters through extensions; this holds what the staff
/// pickers and the other HR pages read.
class Employee {
  Employee(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get employeeId => str(raw, const ['employeeId']);
  String get name {
    final n = str(raw, const ['name', 'fullName']);
    if (n.isNotEmpty) return n;
    final full = '${str(raw, const ['firstName'])} ${str(raw, const ['lastName'])}'.trim();
    return full.isEmpty ? 'Employee' : full;
  }

  String get designation => str(raw, const ['designation', 'role']);
  String get department => str(raw, const ['department']);
  String get mobile => str(raw, const ['mobileNumber', 'mobile', 'phone']);
  String get email => str(raw, const ['emailAddress', 'email']);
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
  String get status => str(raw, const ['employmentStatus', 'status'], 'Active');
  String get photo => str(raw, const ['employeephoto', 'image']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);

  /// `${name} (${employeeId||'EMP'}) — ${designation||department||'Staff'}`.
  String get pickerLabel {
    final d = str(raw, const ['designation']);
    final role = d.isNotEmpty ? d : (department.isNotEmpty ? department : 'Staff');
    return '$name (${employeeId.isEmpty ? 'EMP' : employeeId}) — $role';
  }

  /// `matched.employeeId || EMP-<last 4 of _id>`.
  String get effectiveEmployeeId {
    if (employeeId.isNotEmpty) return employeeId;
    final src = id.isEmpty ? '1001' : id;
    return 'EMP-${src.substring(src.length > 4 ? src.length - 4 : 0)}';
  }
}
