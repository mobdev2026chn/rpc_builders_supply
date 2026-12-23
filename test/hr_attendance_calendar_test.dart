import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/hr/attendance/attendance_data.dart';
import 'package:rpc_builders_supply/features/staff/hr/attendance/attendance_models.dart';
import 'package:rpc_builders_supply/features/staff/hr/attendance/attendance_tabs.dart';

// The employee's Attendance Calendar: month totals per status, the day grid
// and the chosen day's attendance.

const _user = AttendanceUser(
  email: 'staff@example.com',
  fullName: 'Sam Kumar',
  employeeId: 'EMP-2',
  branch: '',
  roleName: 'Sales Executive',
  normDesignation: 'Sales',
  isSuperAdmin: false,
);

AttendanceData _data() => AttendanceData(
  user: _user,
  isLogsViewer: false,
  employees: const [],
  dailyRecords: [
    for (final r in <Json>[
      {
        'employeeId': 'EMP-2',
        'date': '2026-12-01',
        'status': 'Present',
        'isLate': true,
        'checkInTime': '09:40',
        'checkOutTime': '18:05',
        'punchInLocation': {'address': 'Brough Road', 'distanceMeters': 12},
        'breakDuration': 20,
        'breaks': [
          {'startTime': '13:00', 'endTime': '13:20', 'durationMinutes': 20},
        ],
        'totalWorkingHours': 8,
        'overtimeHours': 0.5,
        'fineAmount': 50,
        'lateMinutes': 40,
        'fineRuleName': 'Late 31-60',
        'locationValidationStatus': 'Inside Branch',
      },
      {'employeeId': 'EMP-2', 'date': '2026-12-02', 'status': 'Present', 'checkInTime': '09:00'},
      {'employeeId': 'EMP-2', 'date': '2026-12-03', 'status': 'Half Day', 'checkInTime': '09:00'},
    ])
      normalizeAttendance(r),
  ],
  leaveRequests: [
    normalizeLeave(const {
      'employeeId': 'EMP-2',
      'approvalStatus': 'Approved',
      'fromDate': '2026-12-10',
      'toDate': '2026-12-11',
      'leaveType': 'Casual Leave',
    }),
  ],
  permissionRequests: const [],
  assetRequests: const [],
  assetAllocations: const [],
  damagesFines: const [],
  shiftSettings: const [],
  branches: const [],
  holidays: const [
    {'status': 'Active', 'holidayDate': '2026-12-25', 'holidayName': 'Christmas'},
  ],
  leaveSettings: const [],
  permissionSettings: const [],
  fineSettings: const [],
  attendanceConfig: initialAttendanceConfig,
  deductionConfig: initialDeductionConfig,
  customLeaveTypes: const [],
  customAssetCategories: const [],
  contextEmployee: const {'employeeId': 'EMP-2', 'firstName': 'Sam', 'lastName': 'Kumar', 'workShift': 'Day Shift'},
);

/// The tab with the screen's month and chosen-day state.
class _Harness extends StatefulWidget {
  const _Harness(this.data);
  final AttendanceData data;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  DateTime month = DateTime(2026, 12);
  DateTime selected = DateTime(2026, 12, 1);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: CalendarTab(
      data: widget.data,
      month: month,
      selected: selected,
      onRefresh: () async {},
      onMonth: (m) => setState(() => month = m),
      onSelect: (d) => setState(() {
        selected = d;
        month = DateTime(d.year, d.month);
      }),
    ),
  );
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  for (final dark in [false, true]) {
    testWidgets('month totals, the day grid and the chosen day (${dark ? 'dark' : 'light'})', (tester) async {
      tester.view.physicalSize = const Size(360, 800) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.panel(dark: dark), home: _Harness(_data())));
      await tester.pump();

      expect(find.textContaining('December', findRichText: true), findsOneWidget);

      // The totals: one tile per status, its count last.
      String total(String label) {
        final tile = find.ancestor(of: find.text(label), matching: find.byType(Row)).first;
        return tester.widgetList<Text>(find.descendant(of: tile, matching: find.byType(Text))).last.data!;
      }

      expect(total('Present'), '1');
      expect(total('Absent'), '0');
      expect(total('Half Day'), '1');
      expect(total('Leave'), '2');
      expect(total('Holiday'), '1');

      // 1 Dec: late, with both punches, a break, working hours and the fine.
      expect(find.text('Tuesday'), findsOneWidget);
      expect(find.text('01 Dec 2026'), findsOneWidget);
      expect(find.text('09:40 AM'), findsOneWidget);
      expect(find.text('06:05 PM'), findsOneWidget);
      expect(find.text('Brough Road (12m from branch)'), findsOneWidget);
      expect(find.text('20 / 45 mins'), findsOneWidget);
      expect(find.text('01:00 PM – 01:20 PM'), findsOneWidget);
      expect(find.text('8 hrs'), findsOneWidget);
      expect(find.text('+0.5 hrs OT'), findsOneWidget);
      expect(find.textContaining('Late fine'), findsOneWidget);
      expect(find.text('40 mins late · Late 31-60'), findsOneWidget);
      expect(find.text('Day Shift'), findsOneWidget);
      expect(find.text('Inside Branch'), findsOneWidget);

      // A holiday has no punches, only the holiday.
      await tester.tap(find.text('25'));
      await tester.pump();
      expect(find.text('Friday'), findsOneWidget);
      expect(find.text('Holiday: Christmas'), findsOneWidget);
      expect(find.text('Punch In'), findsNothing);

      // A day with nothing recorded.
      await tester.tap(find.text('26'));
      await tester.pump();
      expect(find.text('No attendance record found for 26 Dec 2026'), findsOneWidget);

      // The arrows change the month; Today comes back to today.
      await tester.tap(find.byTooltip('Next month'));
      await tester.pump();
      expect(find.textContaining('January', findRichText: true), findsOneWidget);
      await tester.tap(find.text('Today'));
      await tester.pump();
      expect(find.text('Today'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
