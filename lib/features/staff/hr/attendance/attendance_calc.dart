import 'package:flutter/material.dart';

import '../../../../core/utils/json.dart';
import 'attendance_models.dart';

// The calculations of data/attendancedata.js and utils/attendanceCalculations.js
// plus the page's shift / leave / permission helpers, ported one to one.

// ─── data/attendancedata.js ───────────────────────────────────────────────────

/// `calculateWorkingAndOvertimeHours`.
({num totalWorkingHours, num overtimeHours}) calculateWorkingAndOvertimeHours(
  String checkIn,
  String checkOut, [
  Object? breakMinutes = 0,
  Object? standardShiftHours = 8,
]) {
  const zero = (totalWorkingHours: 0, overtimeHours: 0);
  if (checkIn.isEmpty || checkOut.isEmpty) return zero;
  final start = parseTimeOfDay(checkIn);
  final end = parseTimeOfDay(checkOut);
  if (start == null || end == null) return zero;
  var diff = minutesOf(end) - minutesOf(start);
  if (diff < 0) diff += 24 * 60;
  final net = diff - nOr(breakMinutes);
  final total = toFixedNum((net < 0 ? 0 : net) / 60, 2);
  final std = nOr(standardShiftHours);
  final shiftHrs = std == 0 ? 8 : std;
  final ot = total - shiftHrs;
  return (totalWorkingHours: total, overtimeHours: toFixedNum(ot < 0 ? 0 : ot, 2));
}

/// `calculateLeaveDays`: inclusive days, halved for a half day; 0 when reversed.
num calculateLeaveDays(DateTime? from, DateTime? to, [String duration = 'Full Day']) {
  if (from == null || to == null) return 0;
  final start = DateTime.utc(from.year, from.month, from.day);
  final end = DateTime.utc(to.year, to.month, to.day);
  if (end.isBefore(start)) return 0;
  final days = end.difference(start).inDays + 1;
  if (duration == 'Half Day') return toFixedNum(days * 0.5, 1);
  return days;
}

/// `recalculatePermHours`: minutes between the two times (+24 h when reversed).
num permissionHoursBetween(TimeOfDay? from, TimeOfDay? to) {
  if (from == null || to == null) return 0;
  var diff = minutesOf(to) - minutesOf(from);
  if (diff < 0) diff += 24 * 60;
  return toFixedNum(diff / 60, 2);
}

// ─── Shifts and branches ──────────────────────────────────────────────────────

final _dayShift = RegExp(r'day\s*shift', caseSensitive: false);

/// `shiftSettings.filter((s) => s.status === 'Active')`.
List<Json> activeShiftsOf(List<Json> shifts) => shifts.where((s) => s['status'] == 'Active').toList();

const _defaultShift = <String, dynamic>{
  'shiftId': 'SHF-DEFAULT',
  'shiftName': 'Day Shift',
  'startTime': '09:00',
  'endTime': '18:00',
  'graceTimeMinutes': 15,
  'breakDurationMinutes': 45,
  'standardWorkingHours': 8,
  'halfDayThresholdHours': 4,
};

bool _matchesEmployeeShift(String raw, Json s) {
  final name = sOr(s['shiftName']).trim().toLowerCase();
  final tpl = sOr(s['templateName']).trim().toLowerCase();
  final code = sOr(s['shiftCode']).trim().toLowerCase();
  return (tpl.isNotEmpty && raw == tpl) ||
      (code.isNotEmpty && raw == code) ||
      (name.isNotEmpty && (raw == name || raw.contains(name)));
}

/// `resolveEmployeeShift`: the employee's `workShift`, else a "Day Shift",
/// else the first shift, else the built-in Day Shift.
Json resolveEmployeeShift(Json? employee, List<Json> shiftSettings) {
  final active = activeShiftsOf(shiftSettings);
  final pool = active.isNotEmpty ? active : shiftSettings;
  final raw = sOr(employee?['workShift']).trim().toLowerCase();
  if (raw.isNotEmpty) {
    for (final s in pool) {
      if (_matchesEmployeeShift(raw, s)) return s;
    }
  }
  for (final s in pool) {
    if (_dayShift.hasMatch(sOr(s['shiftName']))) return s;
  }
  return pool.isNotEmpty ? pool.first : _defaultShift;
}

/// `currentEmployeeShift` (null without active shifts).
Json? currentEmployeeShiftOf(Json employee, List<Json> activeShifts) {
  final raw = sOr(employee['workShift']).trim().toLowerCase();
  if (raw.isNotEmpty) {
    for (final s in activeShifts) {
      if (_matchesEmployeeShift(raw, s)) return s;
    }
  }
  for (final s in activeShifts) {
    if (_dayShift.hasMatch(sOr(s['shiftName']))) return s;
  }
  return activeShifts.isNotEmpty ? activeShifts.first : null;
}

/// `resolveEmployeeBranch`: the branch whose name or id is the employee's
/// `branch` (or `workLocation`), with a district fallback.
Json? resolveEmployeeBranch(Json employee, List<Json> branches) {
  final raw = truthy(employee['branch']) ? employee['branch'] : employee['workLocation'];
  if (!truthy(raw)) return null;
  final key = js(raw).trim().toLowerCase();
  for (final b in branches) {
    if (sOr(b['branchName']).trim().toLowerCase() == key || sOr(b['branchId']).trim().toLowerCase() == key) {
      return b;
    }
  }
  for (final b in branches) {
    if (sOr(b['district']).trim().toLowerCase() == key) {
      return b;
    }
  }
  return null;
}

/// `shiftSettings.find((s) => s.shiftId === rec.shiftId || s.shiftName === rec.shiftName)`.
Json? shiftOfRecord(Json rec, List<Json> shiftSettings) {
  for (final s in shiftSettings) {
    if (s['shiftId'] == rec['shiftId'] || s['shiftName'] == rec['shiftName']) {
      return s;
    }
  }
  return null;
}

// ─── utils/attendanceCalculations.js ──────────────────────────────────────────

const _workingStatuses = {'Present', 'Half Day', 'Work From Home', 'On Duty'};

class RecordMetrics {
  const RecordMetrics(this.lateMinutes, this.earlyLogoutMinutes, this.missingPunchIn, this.missingPunchOut);
  final num lateMinutes;
  final num earlyLogoutMinutes;
  final bool missingPunchIn;
  final bool missingPunchOut;
}

/// `computeRecordMetrics`.
RecordMetrics computeRecordMetrics(Json record, Json? shift, Json attendanceConfig) {
  final status = sOr(record['attendanceStatus'], 'Present');
  final working = _workingStatuses.contains(status);
  final startStr = sOr(shift?['startTime'], '09:00');
  final endStr = sOr(shift?['endTime'], '18:00');
  final grace = jsNumberOf(shift?['graceTimeMinutes'] ?? attendanceConfig['gracePeriodMinutes'] ?? 15);
  final earlyThreshold = jsNumberOf(attendanceConfig['earlyLogoutThresholdMinutes'] ?? 15);

  var lateMin = nOr(record['lateMinutes']);
  if (working && truthy(record['checkInTime']) && lateMin == 0) {
    final start = parseTimeOfDay(startStr);
    final checkIn = parseTimeOfDay(record['checkInTime']);
    if (start != null && checkIn != null) {
      final diff = minutesOf(checkIn) - minutesOf(start);
      if (diff > grace) lateMin = diff;
    }
  }

  num early = 0;
  if (working && truthy(record['checkOutTime'])) {
    final end = parseTimeOfDay(endStr);
    final checkOut = parseTimeOfDay(record['checkOutTime']);
    if (end != null && checkOut != null) {
      final diff = minutesOf(end) - minutesOf(checkOut);
      if (diff > earlyThreshold) early = diff;
    }
  }

  return RecordMetrics(
    lateMin,
    early,
    working && !truthy(record['checkInTime']),
    working && truthy(record['checkInTime']) && !truthy(record['checkOutTime']),
  );
}

class SalaryInfo {
  const SalaryInfo(this.monthlySalary, this.workingDays, this.dailySalary, this.hourlySalary);
  final num monthlySalary;
  final int workingDays;
  final num dailySalary;
  final num hourlySalary;
}

/// `getEmployeeSalaryInfo` without salary structures (the web reads those from
/// browser storage): `basicSalary || salary || 30000`.
SalaryInfo employeeSalaryInfo(Json employee, Json? shift, Json deductionConfig) {
  final monthly = nOr(jsOr(jsOr(employee['basicSalary'], employee['salary']), 30000));
  final days = deductionConfig['dailySalaryMethod'] == 'Monthly / 30 Calendar Days' ? 30 : 26;
  final daily = toFixedNum(monthly / days, 2);
  final shiftHours = nOr(jsOr(shift?['standardWorkingHours'], 8));
  final hourly = toFixedNum(daily / (shiftHours < 1 ? 1 : shiftHours), 2);
  return SalaryInfo(monthly, days, daily, hourly);
}

/// A row of the Attendance Irregularities table.
class Irregularity {
  const Irregularity({
    required this.key,
    required this.employeeId,
    required this.employeeName,
    required this.department,
    required this.designation,
    required this.date,
    required this.issueType,
    required this.durationLabel,
    required this.deductionImpact,
  });
  final String key;
  final Object? employeeId;
  final String employeeName;
  final String department;
  final String designation;
  final Object? date;
  final String issueType;
  final String durationLabel;
  final num deductionImpact;
}

Map<Object?, Json> _byEmployeeId(List<Json> employees) => {for (final e in employees) e['employeeId']: e};

/// `detectAttendanceIrregularities` (newest first).
List<Irregularity> detectAttendanceIrregularities({
  required List<Json> dailyRecords,
  required List<Json> leaveRequests,
  required List<Json> permissionRequests,
  required List<Json> employees,
  required List<Json> shiftSettings,
  required Json attendanceConfig,
  required Json deductionConfig,
}) {
  final empMap = _byEmployeeId(employees);
  final items = <Irregularity>[];
  final missingRule = attendanceConfig['missingPunchRule'];

  for (final rec in dailyRecords) {
    final emp = empMap[rec['employeeId']] ?? const <String, dynamic>{};
    final shift = shiftOfRecord(rec, shiftSettings) ?? resolveEmployeeShift(emp, shiftSettings);
    final salary = employeeSalaryInfo(emp, shift, deductionConfig);
    final m = computeRecordMetrics(rec, shift, attendanceConfig);
    final id = js(rec['id']);

    Irregularity item(String suffix, String issue, String label, num impact) => Irregularity(
      key: '$id-$suffix',
      employeeId: rec['employeeId'],
      employeeName: sOr(rec['employeeName'], '${sOr(emp['firstName'])} ${sOr(emp['lastName'])}'.trim()),
      department: sOr(emp['department'], 'Operations'),
      designation: sOr(jsOr(rec['designation'], emp['designation']), '—'),
      date: rec['attendanceDate'],
      issueType: issue,
      durationLabel: label,
      deductionImpact: impact,
    );

    num missingImpact() => missingRule == 'Mark Absent'
        ? salary.dailySalary
        : missingRule == 'Mark Half Day'
        ? toFixedNum(salary.dailySalary * 0.5, 2)
        : 0;

    if (m.missingPunchIn) {
      items.add(item('mpi', 'Missing Punch In', 'No Check-in', missingImpact()));
    }
    if (m.missingPunchOut) {
      items.add(item('mpo', 'Missing Punch Out', 'In: ${js(rec['checkInTime'])}', missingImpact()));
    }
    if (m.lateMinutes > 0) {
      final fine = nOr(rec['fineAmount']);
      items.add(
        item(
          'late',
          'Late Arrival',
          '${jsNum(m.lateMinutes)} mins',
          fine > 0
              ? fine
              : deductionConfig['lateArrivalDeductionMode'] == 'Pro-rata Hourly'
              ? toFixedNum((m.lateMinutes / 60) * salary.hourlySalary, 2)
              : 0,
        ),
      );
    }
    if (m.earlyLogoutMinutes > 0) {
      final mode = deductionConfig['earlyLogoutDeductionMode'];
      items.add(
        item(
          'early',
          'Early Logout',
          '${jsNum(m.earlyLogoutMinutes)} mins',
          mode == 'Fixed Fine'
              ? nOr(jsOr(deductionConfig['earlyLogoutFixedFine'], 100))
              : mode == 'Pro-rata Hourly'
              ? toFixedNum((m.earlyLogoutMinutes / 60) * salary.hourlySalary, 2)
              : 0,
        ),
      );
    }
    if (rec['attendanceStatus'] == 'Absent') {
      final covered = leaveRequests.any(
        (l) =>
            l['employeeId'] == rec['employeeId'] &&
            l['approvalStatus'] == 'Approved' &&
            strGte(rec['attendanceDate'], l['fromDate']) &&
            strLte(rec['attendanceDate'], l['toDate']),
      );
      if (!covered) {
        final mult = jsNumberOf(deductionConfig['fullDayAbsenceMultiplier'] ?? 1);
        items.add(item('abs', 'Unauthorised Absence', '1 Day', toFixedNum(salary.dailySalary * mult, 2)));
      }
    }
  }

  for (final lv in leaveRequests) {
    if (lv['approvalStatus'] != 'Pending') continue;
    final emp = empMap[lv['employeeId']] ?? const <String, dynamic>{};
    final salary = employeeSalaryInfo(emp, resolveEmployeeShift(emp, shiftSettings), deductionConfig);
    final mult = jsNumberOf(deductionConfig['unapprovedLeaveDeductionMultiplier'] ?? 1);
    items.add(
      Irregularity(
        key: '${js(lv['id'])}-ulv',
        employeeId: lv['employeeId'],
        employeeName: sOr(lv['employeeName']),
        department: sOr(emp['department'], 'Operations'),
        designation: sOr(jsOr(lv['designation'], emp['designation']), '—'),
        date: lv['fromDate'],
        issueType: 'Unapproved Leave',
        durationLabel: '${js(lv['totalLeaveDays'])} day(s) (${js(lv['leaveType'])})',
        deductionImpact: toFixedNum(nOr(lv['totalLeaveDays']) * salary.dailySalary * mult, 2),
      ),
    );
  }

  for (final pm in permissionRequests) {
    final status = pm['approvalStatus'];
    if (status != 'Pending' && status != 'Rejected') continue;
    final emp = empMap[pm['employeeId']] ?? const <String, dynamic>{};
    final salary = employeeSalaryInfo(emp, resolveEmployeeShift(emp, shiftSettings), deductionConfig);
    final hrs = nOr(pm['permissionHours']);
    final mode = deductionConfig['unapprovedPermissionDeductionMode'];
    items.add(
      Irregularity(
        key: '${js(pm['id'])}-upm',
        employeeId: pm['employeeId'],
        employeeName: sOr(pm['employeeName']),
        department: sOr(emp['department'], 'Operations'),
        designation: sOr(jsOr(pm['designation'], emp['designation']), '—'),
        date: pm['permissionDate'],
        issueType: 'Unapproved Permission',
        durationLabel: '${jsNum(hrs)} hrs (${js(status)})',
        deductionImpact: mode == 'Fixed Fine'
            ? nOr(jsOr(deductionConfig['unapprovedPermissionFixedFine'], 150))
            : mode == 'Pro-rata Hourly'
            ? toFixedNum(hrs * salary.hourlySalary, 2)
            : 0,
      ),
    );
  }

  // Array.prototype.sort is stable: equal dates keep their order.
  final indexed = items.indexed.toList()
    ..sort((a, b) {
      final c = sOr(b.$2.date).compareTo(sOr(a.$2.date));
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed) e.$2];
}

/// One line of the deduction breakdown modal.
class DeductionLine {
  const DeductionLine(this.label, this.formula, this.amount);
  final String label;
  final String formula;
  final num amount;
}

/// A row of the Deduction Summary table.
class DeductionRow {
  const DeductionRow({
    required this.employeeId,
    required this.employeeName,
    required this.department,
    required this.designation,
    required this.monthlySalary,
    required this.totalWorkingDays,
    required this.dailySalary,
    required this.hourlySalary,
    required this.approvedLeaveDays,
    required this.rejectedLeaveDays,
    required this.unapprovedAbsenceDays,
    required this.approvedPermHours,
    required this.unapprovedPermHours,
    required this.lateMinutesTotal,
    required this.earlyLogoutMinutesTotal,
    required this.totalEstimatedDeduction,
    required this.estimatedNetSalary,
    required this.breakdown,
  });
  final Object? employeeId;
  final String employeeName;
  final String department;
  final String designation;
  final num monthlySalary;
  final int totalWorkingDays;
  final num dailySalary;
  final num hourlySalary;
  final num approvedLeaveDays;
  final num rejectedLeaveDays;
  final int unapprovedAbsenceDays;
  final num approvedPermHours;
  final num unapprovedPermHours;
  final num lateMinutesTotal;
  final num earlyLogoutMinutesTotal;
  final num totalEstimatedDeduction;
  final num estimatedNetSalary;
  final List<DeductionLine> breakdown;
}

num _sum(Iterable<Json> rows, String key) => rows.fold<num>(0, (s, r) => s + nOr(r[key]));

/// `calculateEmployeeDeductionSummary` for one month (`YYYY-MM`).
List<DeductionRow> calculateEmployeeDeductionSummary({
  required List<Json> employees,
  required List<Json> dailyRecords,
  required List<Json> leaveRequests,
  required List<Json> permissionRequests,
  required List<Json> shiftSettings,
  required Json attendanceConfig,
  required Json deductionConfig,
  required String month,
}) {
  final dc = deductionConfig;
  return [
    for (final emp in employees)
      () {
        final shift = resolveEmployeeShift(emp, shiftSettings);
        final s = employeeSalaryInfo(emp, shift, dc);
        final id = emp['employeeId'];
        final daily = dailyRecords.where((d) => d['employeeId'] == id && startsWithStr(d['attendanceDate'], month));
        final leaves = leaveRequests.where((l) => l['employeeId'] == id && startsWithStr(l['fromDate'], month));
        final perms = permissionRequests.where(
          (p) => p['employeeId'] == id && startsWithStr(p['permissionDate'], month),
        );

        final approvedLeaveDays = _sum(leaves.where((l) => l['approvalStatus'] == 'Approved'), 'totalLeaveDays');
        final unpaidDays = _sum(
          leaves.where((l) => l['approvalStatus'] == 'Approved' && unpaidLeaveTypes.contains(l['leaveType'])),
          'totalLeaveDays',
        );
        final rejectedLeaveDays = _sum(leaves.where((l) => l['approvalStatus'] == 'Rejected'), 'totalLeaveDays');
        final absenceDays = daily.where((d) {
          if (d['attendanceStatus'] != 'Absent') return false;
          return !leaves.any(
            (l) =>
                l['approvalStatus'] == 'Approved' &&
                strGte(d['attendanceDate'], l['fromDate']) &&
                strLte(d['attendanceDate'], l['toDate']),
          );
        }).length;
        final halfDays = daily.where((d) => d['attendanceStatus'] == 'Half Day').length;
        final approvedPerm = _sum(perms.where((p) => p['approvalStatus'] == 'Approved'), 'permissionHours');
        final unapprovedPerm = _sum(
          perms.where((p) => p['approvalStatus'] == 'Pending' || p['approvalStatus'] == 'Rejected'),
          'permissionHours',
        );

        num lateTotal = 0;
        num earlyTotal = 0;
        num lateFines = 0;
        var lateCount = 0;
        final freeLate = jsNumberOf(dc['freeLateArrivalsPerMonth'] ?? 2);
        for (final d in daily) {
          final m = computeRecordMetrics(d, shift, attendanceConfig);
          if (m.lateMinutes > 0) {
            lateCount += 1;
            lateTotal += m.lateMinutes;
            if (lateCount > freeLate) lateFines += nOr(d['fineAmount']);
          }
          earlyTotal += m.earlyLogoutMinutes;
        }

        final absenceMult = dc['fullDayAbsenceMultiplier'] ?? 1;
        final halfMult = dc['halfDayDeductionMultiplier'] ?? 0.5;
        final unpaidDed = toFixedNum(unpaidDays * s.dailySalary, 2);
        final absenceDed = toFixedNum(absenceDays * s.dailySalary * jsNumberOf(absenceMult), 2);
        final halfDed = toFixedNum(halfDays * s.dailySalary * jsNumberOf(halfMult), 2);
        final rejectedDed = truthy(dc['rejectedLeaveAutoDeduct'])
            ? toFixedNum(rejectedLeaveDays * s.dailySalary, 2)
            : 0;
        final permMode = dc['unapprovedPermissionDeductionMode'];
        final permDed = permMode == 'Fixed Fine' && unapprovedPerm > 0
            ? nOr(jsOr(dc['unapprovedPermissionFixedFine'], 150))
            : permMode == 'Pro-rata Hourly'
            ? toFixedNum(unapprovedPerm * s.hourlySalary, 2)
            : 0;
        final lateDed = dc['lateArrivalDeductionMode'] == 'Pro-rata Hourly'
            ? toFixedNum((lateTotal / 60) * s.hourlySalary, 2)
            : toFixedNum(lateFines, 2);
        final earlyMode = dc['earlyLogoutDeductionMode'];
        final earlyDed = earlyMode == 'Fixed Fine' && earlyTotal > 0
            ? nOr(jsOr(dc['earlyLogoutFixedFine'], 100))
            : earlyMode == 'Pro-rata Hourly'
            ? toFixedNum((earlyTotal / 60) * s.hourlySalary, 2)
            : 0;

        final total = toFixedNum(unpaidDed + absenceDed + halfDed + rejectedDed + permDed + lateDed + earlyDed, 2);
        final net = toFixedNum(s.monthlySalary - total < 0 ? 0 : s.monthlySalary - total, 2);
        final day = jsNum(s.dailySalary);

        return DeductionRow(
          employeeId: id,
          employeeName: employeeFullName(emp),
          department: sOr(emp['department'], 'Operations'),
          designation: sOr(emp['designation'], '—'),
          monthlySalary: s.monthlySalary,
          totalWorkingDays: s.workingDays,
          dailySalary: s.dailySalary,
          hourlySalary: s.hourlySalary,
          approvedLeaveDays: approvedLeaveDays,
          rejectedLeaveDays: rejectedLeaveDays,
          unapprovedAbsenceDays: absenceDays,
          approvedPermHours: approvedPerm,
          unapprovedPermHours: unapprovedPerm,
          lateMinutesTotal: lateTotal,
          earlyLogoutMinutesTotal: earlyTotal,
          totalEstimatedDeduction: total,
          estimatedNetSalary: net,
          breakdown: [
            DeductionLine('Unpaid Approved Leave (LWP)', '${jsNum(unpaidDays)} day(s) × ₹$day', unpaidDed),
            DeductionLine('Unapproved Absence', '$absenceDays day(s) × ₹$day × ${js(absenceMult)}', absenceDed),
            DeductionLine('Half-Day Deductions', '$halfDays half-day(s) × ₹$day × ${js(halfMult)}', halfDed),
            DeductionLine(
              'Rejected Leave Policy',
              truthy(dc['rejectedLeaveAutoDeduct'])
                  ? '${jsNum(rejectedLeaveDays)} day(s) × ₹$day'
                  : 'Not auto-deducted per policy',
              rejectedDed,
            ),
            DeductionLine('Unapproved Permission', '${jsNum(unapprovedPerm)} hr(s) (${js(permMode)})', permDed),
            DeductionLine(
              'Late Arrival Deduction',
              '${jsNum(lateTotal)} mins ($lateCount late, ${jsNum(freeLate)} free)',
              lateDed,
            ),
            DeductionLine('Early Logout Deduction', '${jsNum(earlyTotal)} mins (${js(earlyMode)})', earlyDed),
          ],
        );
      }(),
  ];
}

// ─── Page helpers (Attendance.jsx) ─────────────────────────────────────────────

/// `activeLeaveTypeOptions`: active leave settings (shift-filtered for an
/// employee) as "type (Nd/yr)", else LEAVE_TYPES; then the saved custom types
/// and every type used in a request.
List<(String, String)> activeLeaveTypeOptions({
  required List<Json> leaveSettings,
  required bool isLogsViewer,
  required Json? currentShift,
  required List<String> customLeaveTypes,
  required List<Json> leaveRequests,
}) {
  final shiftName = sOr(currentShift?['shiftName']);
  final active = leaveSettings.where((l) {
    if (l['status'] != 'Active') return false;
    if (!isLogsViewer && shiftName.isNotEmpty) {
      final app = sOr(l['applicableShift'], 'All Shifts');
      return app == 'All Shifts' || app.toLowerCase() == shiftName.toLowerCase();
    }
    return true;
  }).toList();
  final options = active.isEmpty
      ? [for (final t in leaveTypes) (t, t)]
      : [for (final l in active) ('${js(l['leaveType'])} (${js(l['annualQuota'])}d/yr)', js(l['leaveType']))];
  final known = {for (final o in options) o.$2.toLowerCase()};
  for (final value in [...customLeaveTypes, ...leaveRequests.map((r) => r['leaveType'])]) {
    final type = sOr(value).trim();
    if (type.isNotEmpty && known.add(type.toLowerCase())) {
      options.add((type, type));
    }
  }
  return options;
}

/// `handleAddLeaveType`'s check: a configured type needs no custom option.
bool isConfiguredLeaveType(String type, List<Json> leaveSettings) {
  final configured = {
    for (final v in [...leaveTypes, ...leaveSettings.map((s) => s['leaveType'])]) sOr(v).trim().toLowerCase(),
  };
  return configured.contains(type.trim().toLowerCase());
}

/// `assetCategoryOptions`: ASSET_CATEGORIES, the saved custom categories and
/// the categories of existing requests (not "Other").
List<String> assetCategoryOptions(List<String> customCategories, List<Json> assetRequests) {
  final existing = [
    for (final r in assetRequests)
      if (sOr(r['assetCategory']).trim().isNotEmpty && sOr(r['assetCategory']).trim().toLowerCase() != 'other')
        sOr(r['assetCategory']).trim(),
  ];
  final seen = <String>{};
  return [
    for (final c in [...assetCategories, ...customCategories, ...existing])
      if (seen.add(c)) c,
  ];
}

/// `activePermissionPolicy`: the shift's policy, else the "All Shifts" one,
/// else the first active, else the first.
Json? activePermissionPolicy(List<Json> permissionSettings, Json? currentShift) {
  final shiftName = sOr(currentShift?['shiftName']);
  final active = permissionSettings.where((p) => p['status'] == 'Active').toList();
  if (shiftName.isNotEmpty) {
    for (final p in active) {
      if (sOr(p['applicableShift']).toLowerCase() == shiftName.toLowerCase()) {
        return p;
      }
    }
  }
  for (final p in active) {
    if (sOr(p['applicableShift'], 'All Shifts') == 'All Shifts') return p;
  }
  if (active.isNotEmpty) return active.first;
  return permissionSettings.isNotEmpty ? permissionSettings.first : null;
}

/// `liveLateFineInfo`: the matching late-arrival fine slab for a check-in.
class LateFineInfo {
  const LateFineInfo(this.lateMinutes, this.ruleName, this.message);
  final int lateMinutes;
  final Object? ruleName;
  final String message;
}

LateFineInfo? liveLateFineInfo({
  required TimeOfDay? checkIn,
  required String? shiftId,
  required String? status,
  required List<Json> activeShifts,
  required List<Json> fineSettings,
}) {
  if (checkIn == null || nonWorkingStatuses.contains(status)) return null;
  Json? shift;
  for (final s in activeShifts) {
    if (shiftKey(s) == shiftId) {
      shift = s;
      break;
    }
  }
  shift ??= activeShifts.isNotEmpty ? activeShifts.first : null;
  final start = parseTimeOfDay(sOr(shift?['startTime'], '09:30'));
  if (start == null) return null;
  final lateMin = minutesOf(checkIn) - minutesOf(start);
  if (lateMin <= 0) return null;

  final fines =
      fineSettings
          .where(
            (f) =>
                f['status'] == 'Active' &&
                (f['applicableShift'] == 'All Shifts' || f['applicableShift'] == shift?['shiftName']),
          )
          .indexed
          .toList()
        ..sort((a, b) {
          final c = jsNumberOf(a.$2['lateFromMinutes']).compareTo(jsNumberOf(b.$2['lateFromMinutes']));
          return c != 0 ? c : a.$1.compareTo(b.$1);
        });
  final sorted = [for (final f in fines) f.$2];
  Json? matched;
  for (final f in sorted) {
    if (lateMin >= jsNumberOf(f['lateFromMinutes']) && lateMin <= jsNumberOf(f['lateToMinutes'])) {
      matched = f;
      break;
    }
  }
  if (matched == null) {
    for (final f in sorted.reversed) {
      if (lateMin >= jsNumberOf(f['lateFromMinutes'])) {
        matched = f;
        break;
      }
    }
  }
  if (matched == null) return null;
  final type = matched['fineType'];
  final fineText = type == 'Fixed Amount'
      ? 'Fine: ₹${js(matched['fineAmount'])}'
      : type == 'Percentage of Daily Salary'
      ? 'Fine: ${js(matched['fineAmount'])}% of Daily Salary'
      : 'Fine: Half-Day Deduction';
  return LateFineInfo(lateMin, matched['ruleName'], 'Late by $lateMin mins — $fineText (${js(matched['ruleName'])})');
}

/// `getCalendarDayInfo(date)` for the signed-in employee.
class CalendarDayInfo {
  const CalendarDayInfo({
    required this.record,
    required this.leave,
    required this.holiday,
    required this.statusLabel,
    required this.badgeStatus,
    required this.tagColor,
    required this.shift,
  });
  final Json? record;
  final Json? leave;
  final Json? holiday;
  final String? statusLabel;

  /// antd Badge status (success / warning / processing / error / default).
  final String badgeStatus;

  /// antd Tag colour of the selected day's status.
  final String tagColor;
  final Json? shift;

  bool get hasDetails => record != null || leave != null || holiday != null;
}

class CalendarIndex {
  CalendarIndex({
    required Object? employeeId,
    required List<Json> dailyRecords,
    required List<Json> leaveRequests,
    required List<Json> holidays,
    required this.shiftSettings,
    required this.currentShift,
  }) {
    for (final r in dailyRecords) {
      if (r['employeeId'] == employeeId && truthy(r['attendanceDate'])) {
        _daily[js(r['attendanceDate'])] = r;
      }
    }
    _leaves = [
      for (final l in leaveRequests)
        if (l['employeeId'] == employeeId && l['approvalStatus'] == 'Approved') l,
    ];
    for (final h in holidays) {
      if (h['status'] == 'Active' && truthy(h['holidayDate'])) {
        _holidays[js(h['holidayDate'])] = h;
      }
    }
  }

  final List<Json> shiftSettings;
  final Json? currentShift;
  final _daily = <String, Json>{};
  late final List<Json> _leaves;
  final _holidays = <String, Json>{};

  CalendarDayInfo dayInfo(DateTime date) {
    final key = ymd(date);
    final rec = _daily[key];
    Json? leave;
    for (final l in _leaves) {
      if (strGte(key, l['fromDate']) && strLte(key, l['toDate'])) {
        leave = l;
        break;
      }
    }
    final holiday = _holidays[key];

    String? label;
    var badge = 'default';
    var tag = 'default';
    if (rec != null) {
      final st = rec['attendanceStatus'];
      if (truthy(rec['isLate'])) {
        (label, badge, tag) = ('Late', 'warning', 'orange');
      } else if (st == 'Present' || st == 'Work From Home' || st == 'On Duty') {
        (label, badge, tag) = (st as String, 'success', 'green');
      } else if (st == 'Half Day') {
        (label, badge, tag) = ('Half Day', 'processing', 'cyan');
      } else if (st == 'Absent') {
        (label, badge, tag) = ('Absent', 'error', 'red');
      } else if (st == 'Leave') {
        (label, badge, tag) = ('Leave', 'warning', 'purple');
      } else if (st == 'Holiday') {
        (label, badge, tag) = ('Holiday', 'default', 'geekblue');
      } else {
        label = st == null ? null : js(st);
      }
    } else if (leave != null) {
      (label, badge, tag) = ('Leave', 'warning', 'purple');
    } else if (holiday != null) {
      (label, badge, tag) = ('Holiday', 'default', 'geekblue');
    }

    Json? shift;
    if (rec != null && (truthy(rec['shiftId']) || truthy(rec['shiftName']))) {
      shift = shiftOfRecord(rec, shiftSettings);
    }
    return CalendarDayInfo(
      record: rec,
      leave: leave,
      holiday: holiday,
      statusLabel: label,
      badgeStatus: badge,
      tagColor: tag,
      shift: shift ?? currentShift,
    );
  }
}
