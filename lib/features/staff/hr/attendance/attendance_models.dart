import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/json.dart';

// The web Attendance page (pages/panel/hrmanagement/Attendance.jsx) keeps its
// rows as plain JS objects. The mobile port does the same with [Json] maps so
// every `a || b`, `a ?? b` and `===` of the web reads the same here. This file
// holds the constants of data/attendancedata.js + data/assetdata.js, the JS
// value helpers, the API row normalisers and the web's formatters.

// ─── Constants (data/attendancedata.js, data/assetdata.js) ──────────────────

const attendanceStatuses = [
  'Present',
  'Absent',
  'Half Day',
  'Leave',
  'Week Off',
  'Holiday',
  'Work From Home',
  'On Duty',
];

const leaveTypes = [
  'Casual Leave (CL)',
  'Sick Leave (SL)',
  'Earned Leave (EL)',
  'Paid Leave',
  'Unpaid Leave (LWP)',
  'Maternity Leave',
  'Paternity Leave',
  'Compensatory Off',
];

const unpaidLeaveTypes = {'Unpaid Leave (LWP)'};

const approvalStatuses = ['Pending', 'Approved', 'Rejected', 'Cancelled'];

const leaveDurations = ['Full Day', 'Half Day'];

const assetCategories = [
  'Laptop',
  'Desktop',
  'Mobile Phone',
  'SIM Card',
  'Tablet',
  'Monitor',
  'Keyboard',
  'Mouse',
  'Headset',
  'ID Card',
  'Access Card',
  'Company Vehicle',
];

const returnReasons = [
  'Work Completed',
  'Employee Resignation',
  'Employee Termination',
  'Asset Replacement',
  'Asset Upgrade',
  'Employee Transfer',
  'Other',
];

const returnConditions = ['Good', 'Fair', 'Damaged', 'Not Working', 'Missing'];

const assetPriorities = ['Low', 'Medium', 'High'];

/// Statuses that zero the hours (`recalculateDailyHours`, `liveLateFineInfo`).
const nonWorkingStatuses = {'Absent', 'Leave', 'Week Off', 'Holiday'};

/// `INITIAL_ATTENDANCE_CONFIG` (data/hrsettingsdata.js): the HR store's value
/// until GET /hr/settings returns an `attendanceConfig` object.
const initialAttendanceConfig = <String, dynamic>{
  'calculationMethod': 'Fixed',
  'minimumWorkingHours': 4,
  'fullDayWorkingHours': 8,
  'halfDayWorkingHours': 4,
  'lateArrivalThresholdMinutes': 15,
  'earlyLogoutThresholdMinutes': 15,
  'missingPunchRule': 'Flag for Regularisation',
  'gracePeriodMinutes': 15,
  'showOvertime': true,
  'overtimeThresholdMinutes': 30,
  'allowRegularisation': true,
  'regularisationMaxDaysBack': 7,
};

/// `INITIAL_DEDUCTION_CONFIG` (data/hrsettingsdata.js).
const initialDeductionConfig = <String, dynamic>{
  'dailySalaryMethod': 'Monthly / Working Days',
  'fullDayAbsenceMultiplier': 1,
  'halfDayDeductionMultiplier': 0.5,
  'lateArrivalDeductionMode': 'Slab / Fixed Fine',
  'lateArrivalFixedFine': 100,
  'earlyLogoutDeductionMode': 'Pro-rata Hourly',
  'earlyLogoutFixedFine': 100,
  'unapprovedPermissionDeductionMode': 'Hourly Salary Deduction',
  'unapprovedPermissionFixedFine': 150,
  'rejectedLeaveAutoDeduct': false,
  'gracePeriodMinutes': 15,
  'freeLateArrivalsPerMonth': 2,
};

// ─── JS value helpers ─────────────────────────────────────────────────────────

/// JS truthiness of a JSON value.
bool truthy(Object? v) {
  if (v == null) return false;
  if (v is bool) return v;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

/// `a || b`.
Object? jsOr(Object? a, Object? b) => truthy(a) ? a : b;

/// A number as JS prints it (`8` not `8.0`).
String jsNum(num v) {
  if (v is int) return '$v';
  if (v.isNaN) return 'NaN';
  if (v.isInfinite) return v > 0 ? 'Infinity' : '-Infinity';
  if (v == v.truncateToDouble() && v.abs() < 1e21) return v.toInt().toString();
  return v.toString();
}

/// A value inside a JS template literal (`${v}`); a missing value prints
/// `undefined` like the web.
String js(Object? v) {
  if (v == null) return 'undefined';
  if (v is num) return jsNum(v);
  if (v is List) return v.map((e) => e == null ? '' : js(e)).join(',');
  if (v is Map) return '[object Object]';
  return '$v';
}

/// `String(v || fallback)`.
String sOr(Object? v, [String fallback = '']) => truthy(v) ? js(v) : fallback;

/// `Number(v || 0)` (a non-numeric string reads as 0).
num nOr(Object? v) {
  if (!truthy(v)) return 0;
  if (v is num) return v;
  if (v is bool) return 1;
  return num.tryParse('$v'.trim()) ?? 0;
}

/// `Number(v)` for a value already defaulted with `??`.
num jsNumberOf(Object? v) {
  if (v is num) return v;
  if (v is bool) return v ? 1 : 0;
  if (v == null) return 0;
  final t = '$v'.trim();
  return t.isEmpty ? 0 : num.tryParse(t) ?? 0;
}

/// `Number(v.toFixed(digits))`.
num toFixedNum(num v, int digits) => num.parse(v.toStringAsFixed(digits));

/// `dayjs(v)` of a stored date ("2026-12-22" or an ISO time); null when invalid.
DateTime? parseDay(Object? v) {
  if (v == null) return null;
  final s = '$v'.trim();
  if (s.isEmpty) return null;
  final d = DateTime.tryParse(s);
  if (d == null) return null;
  return d.isUtc ? d.toLocal() : d;
}

/// Inclusive day bounds of a From / To filter (`startOf('day')`, `endOf('day')`).
DateTime startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime endOfDay(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59, 59, 999);

/// JS `a >= b` / `a <= b` on two stored date strings (false when either is missing).
bool strGte(Object? a, Object? b) => a is String && b is String && a.compareTo(b) >= 0;
bool strLte(Object? a, Object? b) => a is String && b is String && a.compareTo(b) <= 0;

/// `String(v || '').startsWith(prefix)`.
bool startsWithStr(Object? v, String prefix) => sOr(v).startsWith(prefix);

final _ymFmt = DateFormat('yyyy-MM');
final _ymdFmt = DateFormat('yyyy-MM-dd');

/// `dayjs(d).format('YYYY-MM')`.
String monthKey(DateTime d) => _ymFmt.format(d);

/// `dayjs(d).format('YYYY-MM-DD')`.
String ymd(DateTime d) => _ymdFmt.format(d);

/// `HH:mm` of a picked time (the web's `format('HH:mm')`).
String hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// `dayjs(v, 'HH:mm')` of a stored time ("09:30", "9:30", "09:30 AM").
TimeOfDay? parseTimeOfDay(Object? v) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([AaPp][Mm])?$').firstMatch(sOr(v).trim());
  if (m == null) return null;
  var h = int.parse(m[1]!);
  final min = int.parse(m[2]!);
  final period = m[4]?.toUpperCase();
  if (period != null) {
    if (h < 1 || h > 12) return null;
    if (period == 'PM' && h < 12) h += 12;
    if (period == 'AM' && h == 12) h = 0;
  }
  if (h > 23 || min > 59) return null;
  return TimeOfDay(hour: h, minute: min);
}

int minutesOf(TimeOfDay t) => t.hour * 60 + t.minute;

// ─── Web formatters ───────────────────────────────────────────────────────────

final _clock12 = DateFormat('hh:mm a');
final _webDate = DateFormat('dd MMM yyyy');
final _inrNumber = NumberFormat('#,##,##0.###', 'en_IN');

/// `formatTime12h`: "09:30" → "09:30 AM"; empty or "—" → "—"; unparsable as is.
String formatTime12h(Object? v) {
  final raw = sOr(v).trim();
  if (raw.isEmpty || raw == '—') return '—';
  final t = parseTimeOfDay(raw);
  if (t == null) return raw;
  return _clock12.format(DateTime(2000, 1, 1, t.hour, t.minute));
}

/// erpFormat `formatDate`: "22 Dec 2026"; missing → "—"; unparsable as is.
String formatDateWeb(Object? v) {
  if (!truthy(v)) return '—';
  final d = parseDay(v);
  return d == null ? js(v) : _webDate.format(d);
}

/// erpFormat `formatCurrency`: `₹` + `toLocaleString('en-IN')`; null / '' → "—".
String formatCurrencyWeb(Object? v) {
  if (v == null || v == '') return '—';
  return '₹${_inrNumber.format(nOr(v))}';
}

/// `DD MMM YYYY` of a day (the calendar's selected date).
String dayLabel(DateTime d) => _webDate.format(d);

/// `MMM YYYY` (the deduction month picker).
String monthTitle(DateTime d) => DateFormat('MMM yyyy').format(d);

// ─── antd tag colours ─────────────────────────────────────────────────────────

/// Colour of an antd Tag / Badge preset (`success`, `error`, `purple`…).
Color antColor(String name, PanelColors c) => switch (name) {
  'success' || 'green' => const Color(0xFF16A34A),
  'error' || 'red' => const Color(0xFFDC2626),
  'warning' || 'gold' => const Color(0xFFD97706),
  'processing' || 'blue' => const Color(0xFF2563EB),
  'purple' => const Color(0xFF7C3AED),
  'cyan' => const Color(0xFF0891B2),
  'geekblue' => const Color(0xFF4F46E5),
  'orange' => const Color(0xFFEA580C),
  _ => c.textMuted,
};

/// `ATTENDANCE_STATUS_COLOR`.
const attendanceStatusTag = {
  'Present': 'success',
  'Absent': 'error',
  'Half Day': 'warning',
  'Leave': 'purple',
  'Week Off': 'default',
  'Holiday': 'cyan',
  'Work From Home': 'blue',
  'On Duty': 'geekblue',
};

/// `APPROVAL_STATUS_COLOR`.
const approvalStatusTag = {'Pending': 'warning', 'Approved': 'success', 'Rejected': 'error', 'Cancelled': 'default'};

// ─── API row normalisers (the page's useEffects) ──────────────────────────────

/// GET /attendance row → the page's daily record.
Json normalizeAttendance(Json r) {
  final inLoc = asJson(r['punchInLocation']);
  final outLoc = asJson(r['punchOutLocation']);
  Object? punch(String key) {
    final v = r[key];
    return truthy(v) && v != '—' ? v : '';
  }

  return {
    ...r,
    'id': jsOr(r['_id'], r['id']),
    'attendanceDate': jsOr(r['attendanceDate'], r['date']),
    'checkInTime': truthy(r['checkInTime']) ? r['checkInTime'] : punch('punchIn'),
    'checkOutTime': truthy(r['checkOutTime']) ? r['checkOutTime'] : punch('punchOut'),
    'totalWorkingHours': r['totalWorkingHours'] ?? r['totalHours'] ?? 0,
    'attendanceStatus': jsOr(jsOr(r['attendanceStatus'], r['status']), 'Present'),
    'punchInLocationAddress': jsOr(jsOr(inLoc['address'], r['punchInLocationAddress']), ''),
    'punchInDistanceMeters': inLoc['distanceMeters'] ?? r['punchInDistanceMeters'],
    'punchOutLocationAddress': jsOr(jsOr(outLoc['address'], r['punchOutLocationAddress']), ''),
    'punchOutDistanceMeters': outLoc['distanceMeters'] ?? r['punchOutDistanceMeters'],
  };
}

/// GET /attendance/leaves row → the page's leave request.
Json normalizeLeave(Json r) => {
  ...r,
  'id': jsOr(r['_id'], r['id']),
  'totalLeaveDays': r['totalLeaveDays'] ?? r['totalDays'] ?? 0,
  'approvedByName': jsOr(jsOr(r['approvedByName'], r['approvedBy']), ''),
  'approvalRemarks': jsOr(jsOr(r['approvalRemarks'], r['rejectionRemarks']), ''),
};

/// GET /attendance/permissions row → the page's permission request.
Json normalizePermission(Json r) => {
  ...r,
  'id': jsOr(r['_id'], r['id']),
  'permissionId': jsOr(r['permissionId'], r['permissionRequestId']),
  'permissionHours': r['permissionHours'] ?? r['durationHours'] ?? 0,
  'approvedByName': jsOr(jsOr(r['approvedByName'], r['approvedBy']), ''),
  'approvalRemarks': jsOr(jsOr(r['approvalRemarks'], r['rejectionRemarks']), ''),
};

/// `r._id || r.id` — the id the mutations use.
String recordId(Json r) => sOr(jsOr(r['_id'], r['id']));

// ─── Employees (GET /employees rows, me-context employee) ─────────────────────

/// `${e.firstName || ''} ${e.lastName || ''}`.trim() || e.name.
String employeeFullName(Json e) {
  final full = '${sOr(e['firstName'])} ${sOr(e['lastName'])}'.trim();
  return full.isNotEmpty ? full : sOr(e['name']);
}

/// `employeeSelectOptions` label: `${employeeId} — ${firstName} ${lastName}`.
String employeeOptionLabel(Json e) => '${js(e['employeeId'])} — ${js(e['firstName'])} ${js(e['lastName'])}';

/// `employeeSelectOptions` as (label, value) pairs.
List<(String, String)> employeeOptions(List<Json> employees) => [
  for (final e in employees) (employeeOptionLabel(e), sOr(e['employeeId'])),
];

/// Value of a shift template in the daily form's "Shift (HR Settings)" select.
/// The web reads `s.shiftId`, which templates do not have; the backend matches
/// a template on `templateId` / `id` (resolveHrContext), so those stand in.
String shiftKey(Json s) => sOr(jsOr(jsOr(s['shiftId'], s['templateId']), s['id']));
