import 'package:flutter/material.dart';

import '../../../../core/utils/json.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import 'attendance_calc.dart';
import 'attendance_models.dart';

// What the web Attendance page loads (RTK queries) and derives from it
// (useMemo): the role, the current employee, shifts and policies, the KPI
// cards, the filters and the monthly summary used by Export.

/// The signed-in user as useAdminAuth exposes it to the page.
class AttendanceUser {
  const AttendanceUser({
    required this.email,
    required this.fullName,
    required this.employeeId,
    required this.branch,
    required this.roleName,
    required this.normDesignation,
    required this.isSuperAdmin,
  });

  final String email;
  final String fullName;
  final String employeeId;
  final String branch;
  final String roleName;
  final String normDesignation;
  final bool isSuperAdmin;

  /// `isLogsViewer`: SuperAdmin, an HR designation or an HR / SuperAdmin role.
  bool get isLogsViewer {
    final role = roleName.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
    return isSuperAdmin ||
        normDesignation == 'HR' ||
        role == 'hr' ||
        role == 'superadmin' ||
        role == 'superadministrator';
  }

  /// useAdminAuth's `roleName`: `role.name` of a populated role, else
  /// `user.roleName`, else a role string that is not an ObjectId.
  static String roleNameOf(Json raw) {
    final role = raw['role'];
    if (role is Map && str(asJson(role), const ['name']).isNotEmpty) {
      return str(asJson(role), const ['name']);
    }
    final explicit = str(raw, const ['roleName']);
    if (explicit.isNotEmpty) return explicit;
    if (role is String && !RegExp(r'^[0-9a-fA-F]{24}$').hasMatch(role)) {
      return role;
    }
    return '';
  }
}

/// Everything the page reads from the API, normalised like its useEffects.
class AttendanceData {
  AttendanceData({
    required this.user,
    required this.isLogsViewer,
    required this.employees,
    required this.dailyRecords,
    required this.leaveRequests,
    required this.permissionRequests,
    required this.assetRequests,
    required this.assetAllocations,
    required this.damagesFines,
    required this.shiftSettings,
    required this.branches,
    required this.holidays,
    required this.leaveSettings,
    required this.permissionSettings,
    required this.fineSettings,
    required this.attendanceConfig,
    required this.deductionConfig,
    required this.customLeaveTypes,
    required this.customAssetCategories,
    this.contextEmployee,
  }) {
    activeShifts = activeShiftsOf(shiftSettings);
    empMap = {for (final e in employees) e['employeeId']: e};
    currentEmployee = _currentEmployee();
    currentShift = currentEmployeeShiftOf(currentEmployee, activeShifts);
  }

  final AttendanceUser user;
  final bool isLogsViewer;
  final List<Json> employees;
  final List<Json> dailyRecords;
  final List<Json> leaveRequests;
  final List<Json> permissionRequests;
  final List<Json> assetRequests;
  final List<Json> assetAllocations;
  final List<Json> damagesFines;
  final List<Json> shiftSettings;
  final List<Json> branches;
  final List<Json> holidays;
  final List<Json> leaveSettings;
  final List<Json> permissionSettings;
  final List<Json> fineSettings;
  final Json attendanceConfig;
  final Json deductionConfig;

  /// `customOptionsResp.data.customLeaveTypes` / `customAssetCategories`.
  final List<String> customLeaveTypes;
  final List<String> customAssetCategories;

  /// GET /attendance/me-context `employee` (non-HR only).
  final Json? contextEmployee;

  late final List<Json> activeShifts;
  late final Map<Object?, Json> empMap;
  late final Json currentEmployee;
  late final Json? currentShift;

  Object? get currentEmployeeId => currentEmployee['employeeId'];

  /// `currentEmployee`: the me-context employee, else the directory entry with
  /// the user's email or full name, else one built from the user.
  Json _currentEmployee() {
    if (!isLogsViewer && contextEmployee != null) return contextEmployee!;
    final email = user.email.trim().toLowerCase();
    final fullName = user.fullName.trim().toLowerCase();
    for (final e in employees) {
      if ((email.isNotEmpty && sOr(e['emailAddress']).trim().toLowerCase() == email) ||
          (fullName.isNotEmpty && '${sOr(e['firstName'])} ${sOr(e['lastName'])}'.trim().toLowerCase() == fullName)) {
        return e;
      }
    }
    final parts = user.fullName.split(' ');
    return {
      'employeeId': user.employeeId,
      'firstName': parts.first,
      'lastName': parts.skip(1).join(' '),
      'name': user.fullName,
      'role': user.roleName.isNotEmpty ? user.roleName : user.normDesignation,
      'designation': user.normDesignation,
      'workShift': '',
      'branch': user.branch,
    };
  }

  /// `currentEmployeeAssets`: the user's Active / Return Pending allocations.
  List<Json> get currentEmployeeAssets => [
    for (final a in assetAllocations)
      if (a['employeeId'] == currentEmployeeId && (a['status'] == 'Active' || a['status'] == 'Return Pending')) a,
  ];

  Json? get currentBranch => resolveEmployeeBranch(currentEmployee, branches);

  Json? get permissionPolicy => activePermissionPolicy(permissionSettings, currentShift);

  CalendarIndex calendar() => CalendarIndex(
    employeeId: currentEmployeeId,
    dailyRecords: dailyRecords,
    leaveRequests: leaveRequests,
    holidays: holidays,
    shiftSettings: shiftSettings,
    currentShift: currentShift,
  );

  /// `currentEmployeeLeaveBalances`.
  List<({Object? leaveType, num quota, num remaining})> get leaveBalances => [
    for (final l in leaveSettings)
      if (l['status'] == 'Active')
        () {
          final used = leaveRequests
              .where(
                (r) =>
                    r['employeeId'] == currentEmployeeId &&
                    r['leaveType'] == l['leaveType'] &&
                    r['approvalStatus'] == 'Approved',
              )
              .fold<num>(0, (s, r) => s + nOr(r['totalLeaveDays']));
          final quota = nOr(l['annualQuota']);
          final left = quota - used;
          return (leaveType: l['leaveType'], quota: quota, remaining: left < 0 ? 0 : left);
        }(),
  ];

  /// `currentEmployeePermUsage` (this month, not Rejected / Cancelled).
  ({num usedHours, num maxHours}) permissionUsage([DateTime? now]) {
    final month = monthKey(now ?? DateTime.now());
    final used = permissionRequests
        .where(
          (p) =>
              p['employeeId'] == currentEmployeeId &&
              p['approvalStatus'] != 'Rejected' &&
              p['approvalStatus'] != 'Cancelled' &&
              startsWithStr(p['permissionDate'], month),
        )
        .fold<num>(0, (s, p) => s + nOr(p['permissionHours']));
    return (usedHours: toFixedNum(used, 2), maxHours: nOr(jsOr(permissionPolicy?['maxHoursPerMonth'], 6)));
  }

  /// The Leave Type options (`activeLeaveTypeOptions`); [sessionLeaveTypes] are
  /// the ones added on this screen.
  List<(String, String)> leaveTypeOptions([List<String> sessionLeaveTypes = const []]) => activeLeaveTypeOptions(
    leaveSettings: leaveSettings,
    isLogsViewer: isLogsViewer,
    currentShift: currentShift,
    customLeaveTypes: [...customLeaveTypes, ...sessionLeaveTypes],
    leaveRequests: leaveRequests,
  );

  // ─── Load (the page's queries) ──────────────────────────────────────────────

  static Future<List<T>> _orEmpty<T>(Future<List<T>> f) async {
    try {
      return await f;
    } catch (_) {
      return <T>[];
    }
  }

  static Future<Json?> _orNull(Future<Json> f) async {
    try {
      return await f;
    } catch (_) {
      return null;
    }
  }

  static List<String> _strings(Object? v) => v is List ? [for (final e in v) sOr(e)] : const [];

  /// HR: /employees, /hr/settings; employee: /attendance/me-context and the
  /// asset allocations / damages. Both: attendance, leaves, permissions, asset
  /// requests and custom options. The attendance list is the page's core
  /// query: its failure is rethrown so the screen can offer a retry.
  static Future<AttendanceData> load(HrRepository repo, AttendanceUser user) async {
    final hr = user.isLogsViewer;
    final attendance = repo.attendanceList();
    final leaves = _orEmpty(repo.leaveRequests());
    final perms = _orEmpty(repo.permissionRequests());
    final assetReqs = _orEmpty(repo.assetRequests());
    final custom = _orNull(repo.hrCustomOptions());
    final employees = hr ? _orEmpty(repo.employees()) : Future.value(const <Employee>[]);
    final settings = hr ? _orNull(repo.hrSettings()) : Future<Json?>.value();
    final context = hr ? Future<Json?>.value() : _orNull(repo.myAttendanceContext());
    final allocations = hr ? Future.value(const <Json>[]) : _orEmpty(repo.assetAllocations());
    final fines = hr ? Future.value(const <Json>[]) : _orEmpty(repo.assetDamagesFines());

    final daily = await attendance;
    final customOptions = await custom ?? const <String, dynamic>{};

    var employeeList = <Json>[for (final e in await employees) e.raw];
    var shiftSettings = <Json>[];
    var branches = <Json>[];
    var holidays = <Json>[];
    var leaveSettings = <Json>[];
    var permissionSettings = <Json>[];
    var fineSettings = <Json>[];
    Json attendanceConfig = hr ? {...initialAttendanceConfig} : {};
    Json deductionConfig = hr ? {...initialDeductionConfig} : {};
    Json? contextEmployee;

    if (hr) {
      final data = await settings;
      if (data != null) {
        if (data['branches'] is List) branches = asJsonList(data['branches']);
        if (data['holidays'] is List) holidays = asJsonList(data['holidays']);
        if (data['leaveSettings'] is List) {
          leaveSettings = asJsonList(data['leaveSettings']);
        }
        if (data['permissionSettings'] is List) {
          permissionSettings = asJsonList(data['permissionSettings']);
        }
        if (data['fineSettings'] is List) {
          fineSettings = asJsonList(data['fineSettings']);
        }
        if (data['attendanceConfig'] is Map) {
          attendanceConfig = asJson(data['attendanceConfig']);
        }
        if (data['deductionConfig'] is Map) {
          deductionConfig = asJson(data['deductionConfig']);
        }
        final templates = data['shiftTemplates'];
        final apiShifts = templates is List && templates.isNotEmpty ? templates : data['shiftSettings'];
        if (apiShifts is List) shiftSettings = asJsonList(apiShifts);
      }
    } else {
      final ctx = await context;
      if (ctx != null) {
        if (ctx['employee'] is Map) {
          contextEmployee = asJson(ctx['employee']);
          employeeList = [contextEmployee];
        }
        if (ctx['branches'] is List) branches = asJsonList(ctx['branches']);
        if (ctx['holidays'] is List) holidays = asJsonList(ctx['holidays']);
        if (ctx['shiftTemplates'] is List) {
          shiftSettings = asJsonList(ctx['shiftTemplates']);
        }
        final shift = ctx['shift'];
        if (shift is Map) {
          final s = asJson(shift);
          if (s['leavePolicies'] is List) {
            leaveSettings = asJsonList(s['leavePolicies']);
          }
          if (truthy(s['permissionPolicy'])) {
            permissionSettings = [asJson(s['permissionPolicy'])];
          }
          if (s['fineSlabs'] is List) fineSettings = asJsonList(s['fineSlabs']);
          if (truthy(s['deductionRules'])) {
            deductionConfig = asJson(s['deductionRules']);
          }
        }
      }
    }

    return AttendanceData(
      user: user,
      isLogsViewer: hr,
      employees: employeeList,
      dailyRecords: [for (final r in daily) normalizeAttendance(r)],
      leaveRequests: [for (final r in await leaves) normalizeLeave(r)],
      permissionRequests: [for (final r in await perms) normalizePermission(r)],
      assetRequests: await assetReqs,
      assetAllocations: await allocations,
      damagesFines: await fines,
      shiftSettings: shiftSettings,
      branches: branches,
      holidays: holidays,
      leaveSettings: leaveSettings,
      permissionSettings: permissionSettings,
      fineSettings: fineSettings,
      attendanceConfig: attendanceConfig,
      deductionConfig: deductionConfig,
      customLeaveTypes: _strings(customOptions['customLeaveTypes']),
      customAssetCategories: _strings(customOptions['customAssetCategories']),
      contextEmployee: contextEmployee,
    );
  }
}

// ─── FilterDataBar conditions ──────────────────────────────────────────────────

/// One advanced condition of FilterDataBar (`{field, value}`).
class FilterCondition {
  FilterCondition(this.field, [this.value = '']);
  String field;
  String value;

  FilterCondition copy() => FilterCondition(field, value);
}

/// A FilterDataBar field: a select with (label, value) options or a date.
class AttFilterField {
  const AttFilterField(this.key, this.label, {this.options = const [], this.isDate = false});
  final String key;
  final String label;
  final List<(String, String)> options;
  final bool isDate;
}

/// The page's `attendanceFilterFields`.
List<AttFilterField> attendanceFilterFields(AttendanceData d, List<(String, String)> leaveTypeOptions) {
  List<(String, String)> plain(Iterable<String> values) => [for (final v in values) (v, v)];
  Iterable<String> distinct(String key) => {
    for (final e in d.employees)
      if (truthy(e[key])) js(e[key]),
  };
  final branchSet = <String>{
    for (final b in d.branches)
      if (b['status'] == 'Active' && truthy(b['branchName'])) js(b['branchName']),
    for (final e in d.employees)
      if (truthy(e['branch'])) js(e['branch']),
  };
  return [
    if (d.isLogsViewer) ...[
      AttFilterField('employeeId', 'Employee', options: employeeOptions(d.employees)),
      AttFilterField('department', 'Department', options: plain(distinct('department'))),
      AttFilterField('branchName', 'Branch', options: plain(branchSet)),
      AttFilterField(
        'shiftName',
        'Shift',
        options: [for (final s in d.activeShifts) (js(s['shiftName']), js(s['shiftName']))],
      ),
    ],
    AttFilterField('designation', 'Designation', options: plain(distinct('designation'))),
    AttFilterField('attendanceStatus', 'Attendance Status', options: plain(attendanceStatuses)),
    AttFilterField('leaveType', 'Leave Type', options: leaveTypeOptions),
    AttFilterField('approvalStatus', 'Approval Status', options: plain(approvalStatuses)),
    const AttFilterField('attendanceDate', 'Date', isDate: true),
  ];
}

/// `matchesFilterConditions`: every condition holds (empty ones pass); select
/// fields compare whole values, case-insensitive.
bool matchesFilterConditions(Json row, List<FilterCondition> conditions, List<AttFilterField> fields) {
  for (final cond in conditions) {
    final val = cond.value.trim().toLowerCase();
    if (cond.field.isEmpty || val.isEmpty) continue;
    AttFilterField? meta;
    for (final f in fields) {
      if (f.key == cond.field) meta = f;
    }
    final cell = row[cond.field];
    if (meta?.isDate ?? false) {
      if (!truthy(cell)) return false;
      final d = parseDay(cell);
      if (d == null || ymd(d) != cond.value.trim()) return false;
      continue;
    }
    final cellStr = (cell == null ? '' : js(cell)).trim().toLowerCase();
    if (meta != null) {
      if (cellStr != val) return false;
    } else if (!cellStr.contains(val)) {
      return false;
    }
  }
  return true;
}

// ─── Filters ──────────────────────────────────────────────────────────────────

/// The shared filters: search, From / To and the applied conditions.
class AttendanceFilters {
  const AttendanceFilters({this.search = '', this.range, this.conditions = const []});
  final String search;
  final DateTimeRange? range;
  final List<FilterCondition> conditions;

  bool get isActive => search.trim().isNotEmpty || range != null || conditions.isNotEmpty;

  bool outside(DateTime? d) =>
      range != null && d != null && (d.isBefore(startOfDay(range!.start)) || d.isAfter(endOfDay(range!.end)));
}

/// `filteredDaily`.
List<Json> filterDaily(AttendanceData d, AttendanceFilters f, List<AttFilterField> fields) {
  final q = f.search.toLowerCase().trim();
  return d.dailyRecords.where((r) {
    if (!d.isLogsViewer && r['employeeId'] != d.currentEmployeeId) return false;
    final emp = d.empMap[r['employeeId']] ?? const <String, dynamic>{};
    final rowShift = sOr(jsOr(r['shiftName'], resolveEmployeeShift(emp, d.shiftSettings)['shiftName']));
    final rowDept = sOr(emp['department'], 'Operations');
    final rowBranch = sOr(jsOr(r['branchName'], emp['branch']));
    if (f.outside(parseDay(r['attendanceDate']))) return false;
    if (q.isNotEmpty) {
      final hay =
          '${sOr(r['employeeId'])} ${sOr(jsOr(r['employeeName'], emp['firstName']))} ${sOr(emp['lastName'])} '
                  '${sOr(r['designation'])} $rowDept $rowBranch ${sOr(r['attendanceStatus'])}'
              .toLowerCase();
      if (!hay.contains(q)) return false;
    }
    if (f.conditions.isNotEmpty &&
        !matchesFilterConditions(
          {...r, 'department': rowDept, 'branchName': rowBranch, 'shiftName': rowShift},
          f.conditions,
          fields,
        )) {
      return false;
    }
    return true;
  }).toList();
}

/// `filteredLeaves`.
List<Json> filterLeaves(AttendanceData d, AttendanceFilters f, List<AttFilterField> fields) {
  final q = f.search.toLowerCase().trim();
  return d.leaveRequests.where((r) {
    if (!d.isLogsViewer && r['employeeId'] != d.currentEmployeeId) return false;
    if (f.range != null) {
      final from = parseDay(r['fromDate']);
      final to = parseDay(r['toDate']);
      if ((to != null && to.isBefore(startOfDay(f.range!.start))) ||
          (from != null && from.isAfter(endOfDay(f.range!.end)))) {
        return false;
      }
    }
    if (q.isNotEmpty) {
      final hay =
          '${sOr(r['employeeId'])} ${sOr(r['employeeName'])} ${sOr(r['leaveType'])} '
                  '${sOr(r['approvalStatus'])} ${sOr(r['designation'])}'
              .toLowerCase();
      if (!hay.contains(q)) return false;
    }
    if (f.conditions.isNotEmpty && !matchesFilterConditions(r, f.conditions, fields)) {
      return false;
    }
    return true;
  }).toList();
}

/// `filteredPermissions` (only the date range applies).
List<Json> filterPermissions(AttendanceData d, AttendanceFilters f) => d.permissionRequests.where((r) {
  if (!d.isLogsViewer && r['employeeId'] != d.currentEmployeeId) {
    return false;
  }
  return !f.outside(parseDay(r['permissionDate']));
}).toList();

/// `irregularityRows` (only the date range applies).
List<Irregularity> irregularityRows(AttendanceData d, AttendanceFilters f) => detectAttendanceIrregularities(
  dailyRecords: d.dailyRecords,
  leaveRequests: d.leaveRequests,
  permissionRequests: d.permissionRequests,
  employees: d.employees,
  shiftSettings: d.shiftSettings,
  attendanceConfig: d.attendanceConfig,
  deductionConfig: d.deductionConfig,
).where((i) => !(f.range != null && truthy(i.date) && f.outside(parseDay(i.date)))).toList();

/// `deductionRows` for a month.
List<DeductionRow> deductionRows(AttendanceData d, DateTime month) => calculateEmployeeDeductionSummary(
  employees: d.employees,
  dailyRecords: d.dailyRecords,
  leaveRequests: d.leaveRequests,
  permissionRequests: d.permissionRequests,
  shiftSettings: d.shiftSettings,
  attendanceConfig: d.attendanceConfig,
  deductionConfig: d.deductionConfig,
  month: monthKey(month),
);

// ─── Overview KPIs ────────────────────────────────────────────────────────────

class AttendanceKpis {
  const AttendanceKpis({
    required this.totalEmployees,
    required this.presentToday,
    required this.absentToday,
    required this.lateArrivals,
    required this.halfDay,
    required this.onLeaveToday,
    required this.weekOffToday,
    required this.holidaysToday,
  });
  final int totalEmployees;
  final int presentToday;
  final int absentToday;
  final int lateArrivals;
  final int halfDay;
  final int onLeaveToday;
  final int weekOffToday;
  final int holidaysToday;
}

/// `dashboardKpis`: today's records, or those in the From / To range.
AttendanceKpis dashboardKpis(AttendanceData d, DateTimeRange? range, [DateTime? now]) {
  final today = ymd(now ?? DateTime.now());
  final scoped = d.dailyRecords.where((r) {
    if (range != null) {
      final day = parseDay(r['attendanceDate']);
      if (day == null) return false;
      return !(day.isBefore(startOfDay(range.start)) || day.isAfter(endOfDay(range.end)));
    }
    return r['attendanceDate'] == today;
  }).toList();
  int count(bool Function(Json r) test) => scoped.where(test).length;
  final isTodayHoliday = range == null && d.holidays.any((h) => h['status'] == 'Active' && h['holidayDate'] == today);
  final holidayRecords = count((r) => r['attendanceStatus'] == 'Holiday');
  return AttendanceKpis(
    totalEmployees: range != null ? {for (final r in scoped) r['employeeId']}.length : d.employees.length,
    presentToday: count((r) => const {'Present', 'Work From Home', 'On Duty'}.contains(r['attendanceStatus'])),
    absentToday: count((r) => r['attendanceStatus'] == 'Absent'),
    lateArrivals: count((r) => truthy(r['isLate'])),
    halfDay: count((r) => r['attendanceStatus'] == 'Half Day'),
    onLeaveToday: count((r) => r['attendanceStatus'] == 'Leave'),
    weekOffToday: count((r) => r['attendanceStatus'] == 'Week Off'),
    holidaysToday: holidayRecords != 0 ? holidayRecords : (isTodayHoliday ? d.employees.length : 0),
  );
}

// ─── Monthly attendance summary (Export on the other tabs) ────────────────────

/// A row of `summaryRows`.
class SummaryRow {
  const SummaryRow({
    required this.employeeId,
    required this.employeeName,
    required this.payrollMonth,
    required this.totalWorkingDays,
    required this.presentDays,
    required this.absentDays,
    required this.halfDays,
    required this.paidLeaveDays,
    required this.unpaidLeaveDays,
    required this.holidays,
    required this.weekOffs,
    required this.totalWorkingHours,
    required this.totalOvertimeHours,
    required this.attendancePercentage,
  });
  final Object? employeeId;
  final String employeeName;
  final String payrollMonth;
  final int totalWorkingDays;
  final int presentDays;
  final int absentDays;
  final int halfDays;
  final num paidLeaveDays;
  final num unpaidLeaveDays;
  final int holidays;
  final int weekOffs;
  final num totalWorkingHours;
  final num totalOvertimeHours;
  final num attendancePercentage;
}

/// `summaryRows` for [month] (HR: every employee; employee: themself).
List<SummaryRow> summaryRows(AttendanceData d, DateTime month) {
  final key = monthKey(month);
  final daysInMonth = DateUtils.getDaysInMonth(month.year, month.month);
  final base = d.isLogsViewer ? d.employees : [d.currentEmployee];
  return [
    for (final emp in base)
      () {
        final id = emp['employeeId'];
        final daily = d.dailyRecords.where((r) => r['employeeId'] == id && startsWithStr(r['attendanceDate'], key));
        final leaves = d.leaveRequests.where(
          (l) =>
              l['employeeId'] == id &&
              l['approvalStatus'] == 'Approved' &&
              (startsWithStr(l['fromDate'], key) || startsWithStr(l['toDate'], key)),
        );
        int count(bool Function(Json r) test) => daily.where(test).length;
        final present = count((r) => const {'Present', 'Work From Home', 'On Duty'}.contains(r['attendanceStatus']));
        final absent = count((r) => r['attendanceStatus'] == 'Absent');
        final half = count((r) => r['attendanceStatus'] == 'Half Day');
        final holidays = count((r) => r['attendanceStatus'] == 'Holiday');
        final weekOffs = count((r) => r['attendanceStatus'] == 'Week Off');
        num paid = 0;
        num unpaid = 0;
        for (final l in leaves) {
          if (unpaidLeaveTypes.contains(l['leaveType'])) {
            unpaid += nOr(l['totalLeaveDays']);
          } else {
            paid += nOr(l['totalLeaveDays']);
          }
        }
        final hours = toFixedNum(daily.fold<num>(0, (s, r) => s + nOr(r['totalWorkingHours'])), 2);
        final ot = toFixedNum(daily.fold<num>(0, (s, r) => s + nOr(r['overtimeHours'])), 2);
        final workingDays = daysInMonth - holidays - weekOffs < 1 ? 1 : daysInMonth - holidays - weekOffs;
        final tracked = present + half * 0.5 + absent + paid + unpaid;
        final effective = present + half * 0.5;
        final denom = tracked > 0 ? tracked : workingDays;
        final pct = toFixedNum((effective / (denom < 1 ? 1 : denom)) * 100, 1);
        return SummaryRow(
          employeeId: id,
          employeeName: employeeFullName(emp),
          payrollMonth: monthTitle(month),
          totalWorkingDays: workingDays,
          presentDays: present,
          absentDays: absent,
          halfDays: half,
          paidLeaveDays: paid,
          unpaidLeaveDays: unpaid,
          holidays: holidays,
          weekOffs: weekOffs,
          totalWorkingHours: hours,
          totalOvertimeHours: ot,
          attendancePercentage: pct > 100 ? 100 : pct,
        );
      }(),
  ];
}
