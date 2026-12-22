import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/hr/attendance/attendance_calc.dart';
import 'package:rpc_builders_supply/features/staff/hr/attendance/attendance_data.dart';
import 'package:rpc_builders_supply/features/staff/hr/attendance/attendance_models.dart';
import 'package:rpc_builders_supply/features/staff/hr/attendance/attendance_payloads.dart';

const _hrUser = AttendanceUser(
  email: 'hr@example.com',
  fullName: 'Hema Rao',
  employeeId: '',
  branch: '',
  roleName: 'HR',
  normDesignation: 'HR',
  isSuperAdmin: false,
);

const _staffUser = AttendanceUser(
  email: 'staff@example.com',
  fullName: 'Sam Kumar',
  employeeId: 'EMP-2',
  branch: '',
  roleName: 'Sales Executive',
  normDesignation: 'Sales',
  isSuperAdmin: false,
);

AttendanceData _data({
  AttendanceUser user = _hrUser,
  List<Json> employees = const [],
  List<Json> daily = const [],
  List<Json> leaves = const [],
  List<Json> perms = const [],
  List<Json> shifts = const [],
  List<Json> holidays = const [],
  List<Json> leaveSettings = const [],
  List<Json> permissionSettings = const [],
  Json attendanceConfig = initialAttendanceConfig,
  Json deductionConfig = initialDeductionConfig,
  Json? contextEmployee,
}) => AttendanceData(
  user: user,
  isLogsViewer: user.isLogsViewer,
  employees: employees,
  dailyRecords: [for (final r in daily) normalizeAttendance(r)],
  leaveRequests: [for (final r in leaves) normalizeLeave(r)],
  permissionRequests: [for (final r in perms) normalizePermission(r)],
  assetRequests: const [],
  assetAllocations: const [],
  damagesFines: const [],
  shiftSettings: shifts,
  branches: const [],
  holidays: holidays,
  leaveSettings: leaveSettings,
  permissionSettings: permissionSettings,
  fineSettings: const [],
  attendanceConfig: attendanceConfig,
  deductionConfig: deductionConfig,
  customLeaveTypes: const [],
  customAssetCategories: const [],
  contextEmployee: contextEmployee,
);

const _emp1 = <String, dynamic>{
  'employeeId': 'EMP-1',
  'firstName': 'Asha',
  'lastName': 'Nair',
  'emailAddress': 'asha@example.com',
  'department': 'Sales',
  'designation': 'Sales Executive',
};
const _emp2 = <String, dynamic>{
  'employeeId': 'EMP-2',
  'firstName': 'Sam',
  'lastName': 'Kumar',
  'emailAddress': 'staff@example.com',
  'designation': 'Driver',
};

void main() {
  group('JS helpers and formatters', () {
    test('jsNum prints numbers like JavaScript', () {
      expect(jsNum(8.0), '8');
      expect(jsNum(8.25), '8.25');
      expect(jsNum(3), '3');
      expect(js(null), 'undefined');
      expect(sOr('', '—'), '—');
      expect(nOr('12.5'), 12.5);
      expect(nOr(null), 0);
    });

    test('formatTime12h / formatDateWeb / formatCurrencyWeb', () {
      expect(formatTime12h('09:05'), '09:05 AM');
      expect(formatTime12h('18:30'), '06:30 PM');
      expect(formatTime12h('—'), '—');
      expect(formatTime12h(''), '—');
      expect(formatTime12h('9:30 PM'), '09:30 PM');
      expect(formatDateWeb('2026-12-22'), '22 Dec 2026');
      expect(formatDateWeb(null), '—');
      expect(formatCurrencyWeb(123456.5), '₹1,23,456.5');
      expect(formatCurrencyWeb(0), '₹0');
      expect(formatCurrencyWeb(null), '—');
    });

    test('normalizeAttendance mirrors the page useEffect', () {
      final r = normalizeAttendance({
        '_id': 'a1',
        'date': '2026-12-22',
        'punchIn': '09:30 AM',
        'punchOut': '—',
        'totalHours': 7.5,
        'status': 'Half Day',
        'punchInLocation': {'address': 'Main Rd', 'distanceMeters': 12},
      });
      expect(r['id'], 'a1');
      expect(r['attendanceDate'], '2026-12-22');
      expect(r['checkInTime'], '09:30 AM');
      expect(r['checkOutTime'], '');
      expect(r['totalWorkingHours'], 7.5);
      expect(r['attendanceStatus'], 'Half Day');
      expect(r['punchInLocationAddress'], 'Main Rd');
      expect(r['punchInDistanceMeters'], 12);
      expect(r['punchOutDistanceMeters'], isNull);
      expect(normalizeAttendance({})['attendanceStatus'], 'Present');
    });

    test('normalizeLeave / normalizePermission', () {
      final l = normalizeLeave({'_id': 'l1', 'totalDays': 2, 'approvedBy': 'HR Admin', 'rejectionRemarks': 'No'});
      expect(l['totalLeaveDays'], 2);
      expect(l['approvedByName'], 'HR Admin');
      expect(l['approvalRemarks'], 'No');
      final p = normalizePermission({'_id': 'p1', 'permissionRequestId': 'PRM-001', 'durationHours': 1.5});
      expect(p['permissionId'], 'PRM-001');
      expect(p['permissionHours'], 1.5);
    });
  });

  group('Hours and day calculations', () {
    test('calculateWorkingAndOvertimeHours', () {
      final a = calculateWorkingAndOvertimeHours('09:00', '18:00', 45, 8);
      expect(a.totalWorkingHours, 8.25);
      expect(a.overtimeHours, 0.25);
      final night = calculateWorkingAndOvertimeHours('22:00', '06:00', 0, 8);
      expect(night.totalWorkingHours, 8);
      expect(night.overtimeHours, 0);
      final none = calculateWorkingAndOvertimeHours('09:00', '', 45, 8);
      expect(none.totalWorkingHours, 0);
      // A break longer than the shift floors at zero; a 0 standard means 8.
      expect(calculateWorkingAndOvertimeHours('09:00', '09:30', 60, 0).totalWorkingHours, 0);
      expect(calculateWorkingAndOvertimeHours('08:00', '19:00', 0, null).overtimeHours, 3);
    });

    test('calculateLeaveDays', () {
      expect(calculateLeaveDays(DateTime(2026, 12, 22), DateTime(2026, 12, 22)), 1);
      expect(calculateLeaveDays(DateTime(2026, 12, 22), DateTime(2026, 12, 24)), 3);
      expect(calculateLeaveDays(DateTime(2026, 12, 22), DateTime(2026, 12, 24), 'Half Day'), 1.5);
      expect(calculateLeaveDays(DateTime(2026, 12, 24), DateTime(2026, 12, 22)), 0);
      expect(calculateLeaveDays(null, DateTime(2026, 12, 22)), 0);
      // Across a DST-free month boundary.
      expect(calculateLeaveDays(DateTime(2026, 1, 30), DateTime(2026, 2, 2)), 4);
    });

    test('permissionHoursBetween wraps past midnight', () {
      expect(permissionHoursBetween(const TimeOfDay(hour: 16, minute: 30), const TimeOfDay(hour: 18, minute: 0)), 1.5);
      expect(permissionHoursBetween(const TimeOfDay(hour: 23, minute: 0), const TimeOfDay(hour: 1, minute: 0)), 2);
      expect(permissionHoursBetween(null, const TimeOfDay(hour: 1, minute: 0)), 0);
    });
  });

  group('Shifts and record metrics', () {
    final day = {'shiftName': 'Day Shift', 'status': 'Active', 'startTime': '09:00', 'endTime': '18:00'};
    final night = {'shiftName': 'Night Shift', 'status': 'Active', 'startTime': '21:00', 'endTime': '06:00'};

    test('resolveEmployeeShift', () {
      expect(resolveEmployeeShift({'workShift': 'Night Shift (21-06)'}, [day, night])['shiftName'], 'Night Shift');
      expect(resolveEmployeeShift({}, [night, day])['shiftName'], 'Day Shift');
      expect(resolveEmployeeShift({}, const [])['shiftId'], 'SHF-DEFAULT');
      expect(currentEmployeeShiftOf({}, const []), isNull);
    });

    test('computeRecordMetrics: late past grace, early logout, missing punch out', () {
      final shift = {'startTime': '09:00', 'endTime': '18:00', 'graceTimeMinutes': 10};
      final m = computeRecordMetrics(
        {'attendanceStatus': 'Present', 'checkInTime': '09:25', 'checkOutTime': '17:30'},
        shift,
        const {},
      );
      expect(m.lateMinutes, 25);
      expect(m.earlyLogoutMinutes, 30);
      expect(m.missingPunchOut, isFalse);
      final within = computeRecordMetrics({'attendanceStatus': 'Present', 'checkInTime': '09:05'}, shift, const {});
      expect(within.lateMinutes, 0);
      expect(within.missingPunchOut, isTrue);
      // A stored lateMinutes wins; non-working statuses have no metrics.
      expect(computeRecordMetrics({'lateMinutes': 7, 'checkInTime': '09:00'}, shift, const {}).lateMinutes, 7);
      expect(computeRecordMetrics({'attendanceStatus': 'Absent'}, shift, const {}).missingPunchIn, isFalse);
    });

    test('employeeSalaryInfo falls back to 30000 / 26 days', () {
      final s = employeeSalaryInfo(const {}, const {'standardWorkingHours': 8}, const {});
      expect(s.monthlySalary, 30000);
      expect(s.workingDays, 26);
      expect(s.dailySalary, 1153.85);
      expect(s.hourlySalary, 144.23);
      final calendar = employeeSalaryInfo(
        const {'basicSalary': 31000},
        null,
        const {'dailySalaryMethod': 'Monthly / 30 Calendar Days'},
      );
      expect(calendar.dailySalary, 1033.33);
    });
  });

  group('Irregularities and deductions', () {
    test('detectAttendanceIrregularities', () {
      final items = detectAttendanceIrregularities(
        dailyRecords: [
          normalizeAttendance({'_id': 'a1', 'employeeId': 'EMP-1', 'date': '2026-12-20', 'status': 'Absent'}),
          normalizeAttendance({'_id': 'a2', 'employeeId': 'EMP-1', 'date': '2026-12-21', 'status': 'Absent'}),
          normalizeAttendance({
            '_id': 'a3',
            'employeeId': 'EMP-1',
            'date': '2026-12-22',
            'checkInTime': '09:40',
            'status': 'Present',
            'fineAmount': 100,
          }),
        ],
        leaveRequests: [
          normalizeLeave({
            '_id': 'l1',
            'employeeId': 'EMP-1',
            'approvalStatus': 'Approved',
            'fromDate': '2026-12-21',
            'toDate': '2026-12-21',
          }),
          normalizeLeave({
            '_id': 'l2',
            'employeeId': 'EMP-1',
            'approvalStatus': 'Pending',
            'fromDate': '2026-12-19',
            'totalDays': 2,
            'leaveType': 'Sick Leave (SL)',
          }),
        ],
        permissionRequests: [
          normalizePermission({
            '_id': 'p1',
            'employeeId': 'EMP-1',
            'approvalStatus': 'Rejected',
            'permissionDate': '2026-12-18',
            'durationHours': 2,
          }),
        ],
        employees: [_emp1],
        shiftSettings: const [],
        attendanceConfig: initialAttendanceConfig,
        deductionConfig: const {'unapprovedPermissionDeductionMode': 'Fixed Fine'},
      );
      // Same-day items keep the web's push order (punch-out check before late).
      expect(
        [for (final i in items) i.issueType],
        ['Missing Punch Out', 'Late Arrival', 'Unauthorised Absence', 'Unapproved Leave', 'Unapproved Permission'],
      );
      final absence = items.firstWhere((i) => i.issueType == 'Unauthorised Absence');
      expect(absence.date, '2026-12-20');
      expect(absence.deductionImpact, 1153.85);
      expect(items.firstWhere((i) => i.issueType == 'Late Arrival').deductionImpact, 100);
      expect(items.firstWhere((i) => i.issueType == 'Late Arrival').durationLabel, '40 mins');
      expect(items.firstWhere((i) => i.issueType == 'Unapproved Leave').durationLabel, '2 day(s) (Sick Leave (SL))');
      expect(items.firstWhere((i) => i.issueType == 'Unapproved Leave').deductionImpact, 2307.7);
      expect(items.firstWhere((i) => i.issueType == 'Unapproved Permission').deductionImpact, 150);
      expect(items.first.date, '2026-12-22');
      expect(items.last.date, '2026-12-18');
    });

    test('calculateEmployeeDeductionSummary', () {
      final rows = calculateEmployeeDeductionSummary(
        employees: [_emp1],
        dailyRecords: [
          normalizeAttendance({'_id': 'a1', 'employeeId': 'EMP-1', 'date': '2026-12-02', 'status': 'Absent'}),
          normalizeAttendance({'_id': 'a2', 'employeeId': 'EMP-1', 'date': '2026-12-03', 'status': 'Half Day'}),
        ],
        leaveRequests: [
          normalizeLeave({
            '_id': 'l1',
            'employeeId': 'EMP-1',
            'approvalStatus': 'Approved',
            'leaveType': 'Unpaid Leave (LWP)',
            'fromDate': '2026-12-10',
            'toDate': '2026-12-10',
            'totalDays': 1,
          }),
        ],
        permissionRequests: const [],
        shiftSettings: const [],
        attendanceConfig: initialAttendanceConfig,
        deductionConfig: initialDeductionConfig,
        month: '2026-12',
      );
      final r = rows.single;
      expect(r.employeeName, 'Asha Nair');
      expect(r.unapprovedAbsenceDays, 1);
      expect(r.approvedLeaveDays, 1);
      // LWP 1153.85 + absence 1153.85 + half day 576.92 (JS (576.925).toFixed(2)).
      expect(r.breakdown[0].amount, 1153.85);
      expect(r.breakdown[1].amount, 1153.85);
      expect(r.breakdown[2].amount, 576.92);
      expect(r.breakdown[2].formula, '1 half-day(s) × ₹1153.85 × 0.5');
      expect(r.breakdown[3].formula, 'Not auto-deducted per policy');
      expect(r.totalEstimatedDeduction, 2884.62);
      expect(r.estimatedNetSalary, 27115.38);
    });
  });

  group('Overview KPIs, filters and options', () {
    final today = DateTime(2026, 12, 22);
    final records = [
      {'_id': 'a1', 'employeeId': 'EMP-1', 'employeeName': 'Asha Nair', 'date': '2026-12-22', 'status': 'Present'},
      {
        '_id': 'a2',
        'employeeId': 'EMP-2',
        'employeeName': 'Sam Kumar',
        'date': '2026-12-22',
        'status': 'Absent',
        'isLate': true,
      },
      {'_id': 'a3', 'employeeId': 'EMP-2', 'employeeName': 'Sam Kumar', 'date': '2026-12-21', 'status': 'Leave'},
    ];

    test('dashboardKpis: today vs a date range', () {
      final d = _data(employees: [_emp1, _emp2], daily: records);
      final k = dashboardKpis(d, null, today);
      expect(k.totalEmployees, 2);
      expect(k.presentToday, 1);
      expect(k.absentToday, 1);
      expect(k.lateArrivals, 1);
      expect(k.onLeaveToday, 0);
      final ranged = dashboardKpis(d, DateTimeRange(start: DateTime(2026, 12, 21), end: DateTime(2026, 12, 21)), today);
      expect(ranged.totalEmployees, 1);
      expect(ranged.onLeaveToday, 1);
      final holiday = _data(
        employees: [_emp1, _emp2],
        holidays: const [
          {'status': 'Active', 'holidayDate': '2026-12-22'},
        ],
      );
      expect(dashboardKpis(holiday, null, today).holidaysToday, 2);
    });

    test('filterDaily: search, range, conditions and employee scope', () {
      final d = _data(employees: [_emp1, _emp2], daily: records);
      final fields = attendanceFilterFields(d, d.leaveTypeOptions());
      expect(filterDaily(d, const AttendanceFilters(search: 'asha'), fields).length, 1);
      expect(filterDaily(d, const AttendanceFilters(search: 'sales'), fields).length, 1);
      expect(
        filterDaily(
          d,
          AttendanceFilters(
            range: DateTimeRange(start: DateTime(2026, 12, 21), end: DateTime(2026, 12, 21)),
          ),
          fields,
        ).length,
        1,
      );
      expect(
        filterDaily(d, AttendanceFilters(conditions: [FilterCondition('attendanceStatus', 'absent')]), fields).length,
        1,
      );
      expect(
        filterDaily(d, AttendanceFilters(conditions: [FilterCondition('attendanceDate', '2026-12-21')]), fields).length,
        1,
      );
      // Rows without a department fall back to "Operations".
      expect(
        filterDaily(d, AttendanceFilters(conditions: [FilterCondition('department', 'Operations')]), fields).length,
        2,
      );
      // A leave-only field empties the daily rows (they have no leaveType).
      expect(
        filterDaily(d, AttendanceFilters(conditions: [FilterCondition('leaveType', 'Paid Leave')]), fields),
        isEmpty,
      );
      final staff = _data(user: _staffUser, employees: [_emp2], daily: records, contextEmployee: _emp2);
      expect(filterDaily(staff, const AttendanceFilters(), fields).length, 2);
    });

    test('filterLeaves overlaps the date range', () {
      final d = _data(
        leaves: [
          {
            '_id': 'l1',
            'employeeId': 'EMP-1',
            'fromDate': '2026-12-20',
            'toDate': '2026-12-23',
            'leaveType': 'Paid Leave',
          },
          {
            '_id': 'l2',
            'employeeId': 'EMP-1',
            'fromDate': '2026-11-01',
            'toDate': '2026-11-02',
            'leaveType': 'Paid Leave',
          },
        ],
      );
      final range = DateTimeRange(start: DateTime(2026, 12, 22), end: DateTime(2026, 12, 31));
      expect(filterLeaves(d, AttendanceFilters(range: range), const []).single['id'], 'l1');
      expect(filterLeaves(d, const AttendanceFilters(search: 'paid'), const []).length, 2);
    });

    test('currentEmployee: context employee, directory match, user fallback', () {
      expect(_data(user: _staffUser, contextEmployee: _emp2).currentEmployeeId, 'EMP-2');
      expect(
        _data(
          employees: [
            _emp1,
            {..._emp2, 'emailAddress': 'hr@example.com'},
          ],
        ).currentEmployeeId,
        'EMP-2',
      );
      final fallback = _data(employees: [_emp1]).currentEmployee;
      expect(fallback['firstName'], 'Hema');
      expect(fallback['lastName'], 'Rao');
      expect(fallback['role'], 'HR');
    });

    test('isLogsViewer', () {
      expect(_hrUser.isLogsViewer, isTrue);
      expect(_staffUser.isLogsViewer, isFalse);
      expect(
        const AttendanceUser(
          email: '',
          fullName: '',
          employeeId: '',
          branch: '',
          roleName: 'Super_Admin',
          normDesignation: '',
          isSuperAdmin: false,
        ).isLogsViewer,
        isTrue,
      );
      expect(AttendanceUser.roleNameOf({'role': '64b7f3c2a1b2c3d4e5f60718'}), '');
      expect(
        AttendanceUser.roleNameOf({
          'role': {'name': 'HR'},
        }),
        'HR',
      );
      expect(AttendanceUser.roleNameOf({'roleName': 'Accounts'}), 'Accounts');
    });

    test('activeLeaveTypeOptions', () {
      final fallback = activeLeaveTypeOptions(
        leaveSettings: const [],
        isLogsViewer: true,
        currentShift: null,
        customLeaveTypes: const ['Bereavement Leave', 'paid leave'],
        leaveRequests: const [
          {'leaveType': 'Study Leave'},
        ],
      );
      expect(fallback.length, leaveTypes.length + 2);
      expect(fallback.last, ('Study Leave', 'Study Leave'));
      final configured = activeLeaveTypeOptions(
        leaveSettings: const [
          {'leaveType': 'Casual Leave', 'annualQuota': 12, 'status': 'Active', 'applicableShift': 'Night Shift'},
          {'leaveType': 'Sick Leave', 'annualQuota': 6, 'status': 'Active'},
          {'leaveType': 'Old Leave', 'annualQuota': 1, 'status': 'Inactive'},
        ],
        isLogsViewer: false,
        currentShift: const {'shiftName': 'Day Shift'},
        customLeaveTypes: const [],
        leaveRequests: const [],
      );
      expect(configured, [('Sick Leave (6d/yr)', 'Sick Leave')]);
      expect(isConfiguredLeaveType(' sick leave (sl) ', const []), isTrue);
      expect(isConfiguredLeaveType('Study Leave', const []), isFalse);
    });

    test('activePermissionPolicy and usage', () {
      final policies = [
        {'policyName': 'All', 'status': 'Active', 'applicableShift': 'All Shifts', 'maxHoursPerMonth': 4},
        {'policyName': 'Night', 'status': 'Active', 'applicableShift': 'Night Shift'},
      ];
      expect(activePermissionPolicy(policies, const {'shiftName': 'Night Shift'})?['policyName'], 'Night');
      expect(activePermissionPolicy(policies, null)?['policyName'], 'All');
      expect(activePermissionPolicy(const [], null), isNull);
      final d = _data(
        user: _staffUser,
        contextEmployee: _emp2,
        permissionSettings: [policies.first],
        perms: const [
          {'_id': 'p1', 'employeeId': 'EMP-2', 'permissionDate': '2026-12-02', 'durationHours': 1.5},
          {
            '_id': 'p2',
            'employeeId': 'EMP-2',
            'permissionDate': '2026-12-05',
            'durationHours': 2,
            'approvalStatus': 'Rejected',
          },
          {'_id': 'p3', 'employeeId': 'EMP-1', 'permissionDate': '2026-12-05', 'durationHours': 2},
        ],
      );
      final usage = d.permissionUsage(DateTime(2026, 12, 22));
      expect(usage.usedHours, 1.5);
      expect(usage.maxHours, 4);
    });

    test('leaveBalances count approved days of the employee', () {
      final d = _data(
        user: _staffUser,
        contextEmployee: _emp2,
        leaveSettings: const [
          {'leaveType': 'Casual Leave', 'annualQuota': 2, 'status': 'Active'},
        ],
        leaves: const [
          {
            '_id': 'l1',
            'employeeId': 'EMP-2',
            'leaveType': 'Casual Leave',
            'approvalStatus': 'Approved',
            'totalDays': 3,
          },
        ],
      );
      final b = d.leaveBalances.single;
      expect(b.quota, 2);
      expect(b.remaining, 0);
    });

    test('summaryRows attendance %', () {
      final d = _data(
        employees: [_emp1],
        daily: const [
          {'employeeId': 'EMP-1', 'date': '2026-12-01', 'status': 'Present', 'totalWorkingHours': 8},
          {'employeeId': 'EMP-1', 'date': '2026-12-02', 'status': 'Half Day', 'totalWorkingHours': 4},
          {'employeeId': 'EMP-1', 'date': '2026-12-03', 'status': 'Absent'},
        ],
      );
      final row = summaryRows(d, DateTime(2026, 12)).single;
      expect(row.presentDays, 1);
      expect(row.halfDays, 1);
      expect(row.totalWorkingDays, 31);
      expect(row.totalWorkingHours, 12);
      expect(row.attendancePercentage, 60);
      expect(row.payrollMonth, 'Dec 2026');
    });
  });

  group('Calendar and late fines', () {
    test('CalendarIndex day info', () {
      final index = CalendarIndex(
        employeeId: 'EMP-2',
        dailyRecords: [
          normalizeAttendance({'employeeId': 'EMP-2', 'date': '2026-12-01', 'status': 'Present', 'isLate': true}),
          normalizeAttendance({'employeeId': 'EMP-2', 'date': '2026-12-02', 'status': 'Half Day'}),
        ],
        leaveRequests: const [
          {'employeeId': 'EMP-2', 'approvalStatus': 'Approved', 'fromDate': '2026-12-10', 'toDate': '2026-12-11'},
        ],
        holidays: const [
          {'status': 'Active', 'holidayDate': '2026-12-25', 'holidayName': 'Christmas'},
        ],
        shiftSettings: const [],
        currentShift: const {'shiftName': 'Day Shift'},
      );
      expect(index.dayInfo(DateTime(2026, 12, 1)).statusLabel, 'Late');
      expect(index.dayInfo(DateTime(2026, 12, 2)).badgeStatus, 'processing');
      expect(index.dayInfo(DateTime(2026, 12, 11)).statusLabel, 'Leave');
      expect(index.dayInfo(DateTime(2026, 12, 25)).tagColor, 'geekblue');
      final empty = index.dayInfo(DateTime(2026, 12, 26));
      expect(empty.hasDetails, isFalse);
      expect(empty.shift?['shiftName'], 'Day Shift');
    });

    test('liveLateFineInfo picks the matching slab', () {
      final shifts = [
        {'templateId': 'TPL-1', 'shiftName': 'Day Shift', 'status': 'Active', 'startTime': '09:00'},
      ];
      final fines = [
        {
          'status': 'Active',
          'applicableShift': 'All Shifts',
          'lateFromMinutes': 31,
          'lateToMinutes': 60,
          'fineType': 'Fixed Amount',
          'fineAmount': 200,
          'ruleName': 'Slab 2',
        },
        {
          'status': 'Active',
          'applicableShift': 'All Shifts',
          'lateFromMinutes': 1,
          'lateToMinutes': 30,
          'fineType': 'Percentage of Daily Salary',
          'fineAmount': 10,
          'ruleName': 'Slab 1',
        },
      ];
      final info = liveLateFineInfo(
        checkIn: const TimeOfDay(hour: 9, minute: 20),
        shiftId: 'TPL-1',
        status: 'Present',
        activeShifts: shifts,
        fineSettings: fines,
      );
      expect(info?.message, 'Late by 20 mins — Fine: 10% of Daily Salary (Slab 1)');
      final beyond = liveLateFineInfo(
        checkIn: const TimeOfDay(hour: 11, minute: 0),
        shiftId: 'TPL-1',
        status: 'Present',
        activeShifts: shifts,
        fineSettings: fines,
      );
      expect(beyond?.message, 'Late by 120 mins — Fine: ₹200 (Slab 2)');
      expect(
        liveLateFineInfo(
          checkIn: const TimeOfDay(hour: 11, minute: 0),
          shiftId: 'TPL-1',
          status: 'Absent',
          activeShifts: shifts,
          fineSettings: fines,
        ),
        isNull,
      );
    });
  });

  group('Payloads', () {
    final now = DateTime(2026, 12, 22);

    test('dailyAttendancePayload drops hidden check-out / break fields', () {
      final open = dailyAttendancePayload(
        attendanceId: 'ATT-001',
        employeeId: 'EMP-1',
        attendanceDate: now,
        checkIn: const TimeOfDay(hour: 9, minute: 5),
        checkOut: null,
        checkOutShown: false,
        breakDuration: '45',
        attendanceStatus: 'Present',
        shiftId: null,
        remarks: '',
      );
      expect(open, {
        'attendanceId': 'ATT-001',
        'employeeId': 'EMP-1',
        'attendanceDate': '2026-12-22',
        'checkInTime': '09:05',
        'checkOutTime': '',
        'breakDuration': 0,
        'attendanceStatus': 'Present',
        'shiftId': '',
        'remarks': '',
      });
      final closed = dailyAttendancePayload(
        attendanceId: 'ATT-001',
        employeeId: 'EMP-1',
        attendanceDate: now,
        checkIn: const TimeOfDay(hour: 9, minute: 5),
        checkOut: const TimeOfDay(hour: 18, minute: 0),
        checkOutShown: true,
        breakDuration: '30',
        attendanceStatus: 'Present',
        shiftId: 'TPL-1',
        remarks: 'ok',
      );
      expect(closed['checkOutTime'], '18:00');
      expect(closed['breakDuration'], 30);
      expect(closed['shiftId'], 'TPL-1');
    });

    test('leavePayload', () {
      final mine = leavePayload(
        employeeId: null,
        currentEmployeeId: 'EMP-2',
        leaveType: 'Paid Leave',
        fromDate: now,
        toDate: now,
        leaveDuration: 'Full Day',
        reason: 'Trip',
        hrEdit: false,
      );
      expect(mine, {
        'employeeId': 'EMP-2',
        'leaveType': 'Paid Leave',
        'fromDate': '2026-12-22',
        'toDate': '2026-12-22',
        'leaveDuration': 'Full Day',
        'reason': 'Trip',
        'attachmentUrl': '',
      });
      final hr = leavePayload(
        employeeId: 'EMP-1',
        currentEmployeeId: '',
        leaveType: 'Paid Leave',
        fromDate: now,
        toDate: now,
        leaveDuration: 'Half Day',
        reason: 'x',
        hrEdit: true,
        approvalStatus: 'Approved',
        approvedBy: null,
      );
      expect(hr['employeeId'], 'EMP-1');
      expect(hr['approvalStatus'], 'Approved');
      expect(hr['approvedBy'], '');
      expect(hr['approvalRemarks'], '');
    });

    test('permissionPayload resolves the approver name', () {
      final p = permissionPayload(
        employeeId: 'EMP-2',
        currentEmployeeId: '',
        permissionDate: now,
        fromTime: const TimeOfDay(hour: 16, minute: 30),
        toTime: const TimeOfDay(hour: 18, minute: 0),
        reason: 'Bank',
        hrEdit: true,
        employees: [_emp1],
        approvalStatus: 'Approved',
        approvedBy: 'EMP-1',
      );
      expect(p['fromTime'], '16:30');
      expect(p['toTime'], '18:00');
      expect(p['approvedBy'], 'Asha Nair');
      final raw = permissionPayload(
        employeeId: null,
        currentEmployeeId: 'EMP-2',
        permissionDate: now,
        fromTime: null,
        toTime: null,
        reason: '',
        hrEdit: false,
        employees: const [],
      );
      expect(raw.containsKey('approvedBy'), isFalse);
      expect(raw['employeeId'], 'EMP-2');
    });

    test('permissionLimitWarning', () {
      final policy = {'maxHoursPerPermission': 2, 'maxHoursPerMonth': 4};
      final requests = [
        normalizePermission({'_id': 'p1', 'employeeId': 'EMP-2', 'permissionDate': '2026-12-02', 'durationHours': 3}),
        normalizePermission({
          '_id': 'p2',
          'employeeId': 'EMP-2',
          'permissionDate': '2026-12-03',
          'durationHours': 2,
          'approvalStatus': 'Rejected',
        }),
      ];
      expect(
        permissionLimitWarning(
          policy: policy,
          hours: 2.5,
          employeeId: 'EMP-2',
          editingId: null,
          permissionRequests: requests,
          permissionDate: now,
        ),
        'Requested 2.5 hrs exceeds HR Settings limit (2 hrs per permission).',
      );
      expect(
        permissionLimitWarning(
          policy: policy,
          hours: 1.5,
          employeeId: 'EMP-2',
          editingId: null,
          permissionRequests: requests,
          permissionDate: now,
        ),
        'Monthly permission limit exceeded (4.5 hrs > 4 hrs/month allowed by HR Settings).',
      );
      // Editing p1 excludes it from the month's usage.
      expect(
        permissionLimitWarning(
          policy: policy,
          hours: 1.5,
          employeeId: 'EMP-2',
          editingId: 'p1',
          permissionRequests: requests,
          permissionDate: now,
        ),
        isNull,
      );
      expect(
        permissionLimitWarning(
          policy: null,
          hours: 9,
          employeeId: null,
          editingId: null,
          permissionRequests: requests,
          permissionDate: now,
        ),
        isNull,
      );
    });

    test('asset request / return payloads', () {
      expect(
        assetRequestPayload(
          employeeId: 'EMP-2',
          assetName: 'Laptop',
          assetCategory: 'Laptop',
          priority: 'Medium',
          reason: 'New',
        ),
        {
          'employeeId': 'EMP-2',
          'assetName': 'Laptop',
          'assetCategory': 'Laptop',
          'priority': 'Medium',
          'reason': 'New',
        },
      );
      expect(
        assetReturnPayload(
          allocation: const {'_id': 'x1', 'allocationId': 'ALC-001'},
          returnReason: 'Work Completed',
          returnCondition: 'Good',
          accessoriesReturned: 'Charger',
          now: now,
        ),
        {
          'allocationId': 'ALC-001',
          'returnDate': '2026-12-22',
          'returnReason': 'Work Completed',
          'returnCondition': 'Good',
          'accessoriesReturned': 'Charger',
        },
      );
      expect(
        assetCategoryOptions(
          const ['Printer'],
          const [
            {'assetCategory': 'Other'},
            {'assetCategory': 'Chair'},
            {'assetCategory': 'Laptop'},
          ],
        ).sublist(assetCategories.length),
        ['Printer', 'Chair'],
      );
    });
  });
}
