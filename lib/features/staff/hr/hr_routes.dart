import 'package:go_router/go_router.dart';

import '../../../core/utils/json.dart';
import 'assets/assets_screen.dart';
import 'attendance/attendance_screen.dart';
import 'employees/employee_detail_screen.dart';
import 'employees/employee_form_screen.dart';
import 'employees/employees_screen.dart';
import 'face/face_attendance_screen.dart';
import 'hr_dashboard_screen.dart';
import 'interviews/interview_form_screen.dart';
import 'interviews/interviews_screen.dart';
import 'salary/salary_screen.dart';
import 'settings/hr_settings_screen.dart';
import 'settings/incentive_template_form_screen.dart';
import 'settings/shift_template_form_screen.dart';

/// Routes under /staff owned by HR Management — the web's `erp/hr/*` routes
/// (AppRoutes.jsx). Static segments (`new`, `templates`) come before `:id`.
final List<RouteBase> hrRoutes = [
  GoRoute(
    path: 'hr',
    builder: (_, _) => const HrDashboardScreen(),
    routes: [
      GoRoute(
        path: 'employees',
        builder: (_, _) => const EmployeesScreen(),
        routes: [
          // `state: {fromInterview, interviewId, candidate}` of Interviews.jsx.
          GoRoute(
            path: 'new',
            builder: (_, state) => EmployeeFormScreen(interviewPrefill: state.extra is Json ? state.extra as Json : null),
          ),
          GoRoute(
            path: ':id',
            builder: (_, state) => EmployeeDetailScreen(employeeId: state.pathParameters['id']!),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (_, state) => EmployeeFormScreen(employeeId: state.pathParameters['id']),
              ),
            ],
          ),
        ],
      ),
      // `erp/hr/staff` redirects to the employees page on the web.
      GoRoute(path: 'staff', redirect: (_, _) => '/staff/hr/employees'),
      GoRoute(
        path: 'interviews',
        builder: (_, _) => const InterviewsScreen(),
        routes: [
          GoRoute(path: 'new', builder: (_, _) => const InterviewFormScreen()),
          GoRoute(
            path: ':id/edit',
            builder: (_, state) => InterviewFormScreen(interviewId: state.pathParameters['id']),
          ),
        ],
      ),
      // `?tab=` stands in for the web's `location.state.tab`.
      GoRoute(
        path: 'attendance',
        builder: (_, state) => AttendanceScreen(initialTab: state.uri.queryParameters['tab']),
      ),
      GoRoute(
        path: 'requests',
        builder: (_, state) => AttendanceScreen(initialTab: state.uri.queryParameters['tab'] ?? 'leaves'),
      ),
      GoRoute(
        path: 'salary',
        builder: (_, state) => SalaryScreen(initialTab: state.uri.queryParameters['tab']),
      ),
      GoRoute(path: 'assets', builder: (_, _) => const AssetsScreen()),
      // Mobile only: face registration, and for HR the selfie log and registered faces.
      GoRoute(
        path: 'face-attendance',
        builder: (_, state) => FaceAttendanceScreen(initialTab: state.uri.queryParameters['tab']),
      ),
      GoRoute(
        path: 'settings',
        builder: (_, state) => HrSettingsScreen(initialTab: state.uri.queryParameters['tab']),
        routes: [
          GoRoute(path: 'templates/new', builder: (_, _) => const ShiftTemplateFormScreen()),
          GoRoute(
            path: 'templates/:id/edit',
            builder: (_, state) => ShiftTemplateFormScreen(templateId: state.pathParameters['id']),
          ),
          GoRoute(path: 'incentives/new', builder: (_, _) => const IncentiveTemplateFormScreen()),
          GoRoute(
            path: 'incentives/:id/edit',
            builder: (_, state) => IncentiveTemplateFormScreen(incentiveId: state.pathParameters['id']),
          ),
        ],
      ),
    ],
  ),
];
