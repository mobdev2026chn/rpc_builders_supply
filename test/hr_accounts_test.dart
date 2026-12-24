import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/data/models/app_user.dart';
import 'package:rpc_builders_supply/data/models/staff_models.dart';
import 'package:rpc_builders_supply/data/repositories/staff_repository.dart';
import 'package:rpc_builders_supply/features/staff/accounts/accounts_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/accounts/accounts_manage_screen.dart';
import 'package:rpc_builders_supply/features/staff/accounts/accounts_models.dart';
import 'package:rpc_builders_supply/features/staff/accounts/accounts_repository.dart';
import 'package:rpc_builders_supply/features/staff/accounts/payment_approvals_tab.dart';
import 'package:rpc_builders_supply/features/staff/permissions.dart';
import 'package:rpc_builders_supply/features/staff/widgets/date_preset_filter.dart';
import 'package:rpc_builders_supply/features/staff/hr/employee_punch_card.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_models.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_repository.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_widgets.dart' show StatGrid;
import 'package:rpc_builders_supply/features/staff/widgets/chart_kit.dart' show CartesianChart, ChartTipCard;
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/notification_center.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';

// ─── Sample data shaped like the backend responses ─────────────────────────────

// The HR dashboard's lists: most rows dated today (the default Today filter)
// and one of each from last year, which the filter leaves out.
final _todayKey = dateKey(DateTime.now());
final _lastYearKey = dateKey(DateTime(DateTime.now().year - 1, 6, 1));

/// GET /employees.
final _employees = <Json>[
  {
    '_id': 'e1',
    'employeeId': 'EMP-1001',
    'firstName': 'Priya',
    'lastName': 'Raman',
    'designation': 'Sales Manager',
    'employmentStatus': 'Active',
    'dateOfJoining': _todayKey,
  },
  {
    '_id': 'e2',
    'employeeId': 'EMP-1002',
    'firstName': 'Karthik',
    'lastName': 'Selvam',
    'designation': 'Accountant',
    'employmentStatus': 'On Leave',
    'dateOfJoining': _todayKey,
  },
  {
    '_id': 'e3',
    'employeeId': 'EMP-0990',
    'firstName': 'Old',
    'lastName': 'Timer',
    'designation': 'Driver',
    'employmentStatus': 'Active',
    'dateOfJoining': _lastYearKey,
  },
];

/// GET /interviews.
final _interviews = <Json>[
  {'_id': 'i1', 'candidateName': 'Divya', 'status': 'Selected', 'interviewDate': _todayKey},
  {'_id': 'i2', 'candidateName': 'Mohan', 'status': 'Scheduled', 'interviewDate': _todayKey},
  {'_id': 'i3', 'candidateName': 'Anu', 'interviewDate': _todayKey},
  {'_id': 'i4', 'candidateName': 'Old Pick', 'status': 'Selected', 'interviewDate': _lastYearKey},
];

/// GET /attendance.
final _attendance = <Json>[
  {
    '_id': 'a1',
    'employeeId': 'EMP-1001',
    'employeeName': 'Priya Raman',
    'date': _todayKey,
    'status': 'Present',
    'checkInTime': '09:12',
    'punchInLocation': {'address': 'Brough Road, Erode - 638004'},
  },
  {'_id': 'a2', 'employeeId': 'EMP-1002', 'date': _todayKey, 'status': 'Late'},
  {'_id': 'a3', 'employeeId': 'EMP-1003', 'date': _todayKey, 'status': 'Absent'},
  {'_id': 'a4', 'employeeId': 'EMP-1004', 'date': _todayKey, 'status': 'Half Day'},
  {'_id': 'a5', 'employeeId': 'EMP-1005', 'date': _todayKey, 'status': 'Leave'},
  {'_id': 'a6', 'employeeId': 'EMP-1006', 'attendanceDate': _todayKey, 'attendanceStatus': 'PRESENT'},
  {'_id': 'a7', 'employeeId': 'EMP-1001', 'date': _lastYearKey, 'status': 'Present'},
];

/// GET /attendance/leaves.
final _leaves = <Json>[
  {
    '_id': 'l1',
    'employeeName': 'Karthik Selvam',
    'leaveType': 'Casual Leave',
    'fromDate': _todayKey,
    'approvalStatus': 'Pending',
  },
  {
    '_id': 'l2',
    'employeeName': 'Old Timer',
    'leaveType': 'Sick Leave',
    'fromDate': _lastYearKey,
    'approvalStatus': 'Pending',
  },
];

/// GET /attendance/permissions (the undated row is never in a range).
final _permissionRequests = <Json>[
  {'_id': 'p1', 'permissionDate': _todayKey, 'approvalStatus': 'Pending'},
  {'_id': 'p2', 'permissionDate': _todayKey, 'approvalStatus': 'Approved'},
  {'_id': 'p3', 'approvalStatus': 'Pending'},
];

/// GET /hr/assets (never date-filtered).
final _assets = <Json>[
  {'_id': 'as1', 'assetName': 'Dell Latitude', 'assetStatus': 'Allocated'},
  {'_id': 'as2', 'assetName': 'HP Printer', 'assetStatus': 'Available'},
  {'_id': 'as3', 'assetName': 'Spare Phone'},
];

/// GET /hr/assets/requests.
final _assetRequests = <Json>[
  {'_id': 'ar1', 'employeeName': 'Priya Raman', 'assetName': 'Laptop', 'status': 'Pending', 'requestDate': _todayKey},
];

/// GET /hr/assets/returns.
final _assetReturns = <Json>[
  {'_id': 'rt1', 'verificationStatus': 'Pending Verification', 'returnDate': _todayKey},
];

/// GET /attendance/me-context for EMP-1001.
final _meContext = <String, dynamic>{
  'employee': _employees.first,
  'branch': {'branchName': 'Erode', 'latitude': 11.341, 'longitude': 77.7172, 'allowedRadiusMeters': 250},
  'branches': [
    {'branchName': 'Erode', 'latitude': 11.341, 'longitude': 77.7172, 'allowedRadiusMeters': 250},
  ],
  'shift': {'breakDurationMinutes': 45},
};

/// A panel user with HR attendance access only: no employees, interviews or
/// assets, so no HR overview.
final _staffUser = <String, dynamic>{
  '_id': 'u2',
  'fullName': 'Priya Raman',
  'email': 'priya@rpc.test',
  'roleName': 'Staff',
  'permissions': [
    {
      'module': 'hr-management',
      'actions': {'view': true},
      'submodules': [
        {
          'key': 'hr-attendance',
          'actions': {'view': true, 'create': true},
        },
      ],
    },
  ],
};

/// The same access under the HR designation, which brings the overview.
final _hrUser = <String, dynamic>{..._staffUser, '_id': 'u3', 'designation': 'HR'};

const _superAdmin = <String, dynamic>{
  '_id': 'u1',
  'fullName': 'Super Admin',
  'email': 'superadmin@rpcbuilders.com',
  'roleName': 'SuperAdmin',
};

/// GET /orders → `{success, count, orders}`. Three orders today (the
/// dashboard's default preset) and one from last year.
final _orders = <Json>[
  {
    '_id': '64f0000000000000000a0001',
    'orderNumber': 'ORD-1001',
    'customer': 'Sathish Constructions',
    'totalAmount': 120000,
    'paidAmount': 70000,
    'balanceAmount': 50000,
    'purchaseCost': 80000,
    'paidToSupplier': 30000,
    'vendorId': 'v1',
    'transportCost': 5000,
    'status': 'Confirmed',
    'createdAt': DateTime.now().toIso8601String(),
  },
  {
    '_id': '64f0000000000000000a0002',
    'orderNumber': 'ORD-1002',
    'customer': 'Lakshmi Builders',
    'totalAmount': 45000,
    'paidAmount': 45000,
    'balanceAmount': 0,
    'status': 'Delivered',
    'createdAt': DateTime.now().toIso8601String(),
  },
  {
    '_id': '64f0000000000000000a0003',
    'orderNumber': 'ORD-1003',
    'customer': 'Cancelled Co',
    'totalAmount': 9000,
    'purchaseCost': 4000,
    'status': 'Cancelled',
    'createdAt': DateTime.now().toIso8601String(),
  },
  {
    '_id': '64f0000000000000000a0004',
    'orderNumber': 'ORD-0999',
    'customer': 'Last Year Traders',
    'totalAmount': 70000,
    'paidAmount': 0,
    'status': 'Delivered',
    'createdAt': DateTime(DateTime.now().year - 1, 6, 1).toIso8601String(),
  },
];

/// GET /orders/payment-approvals?status=pending → `{approvals}`.
final _approvals = <Json>[
  {
    'requestId': 'r1',
    'orderId': '64f0000000000000000a0001',
    'orderNumber': 'ORD-1001',
    'customer': 'Sathish Constructions',
    'customerPhone': '9876543210',
    'action': 'add',
    'amount': 25000,
    'paymentMode': 'upi',
    'paymentMethod': 'online',
    'type': 'Order Payment',
    'referenceId': 'UTR998877',
    'requestedByName': 'Ravi',
    'requestedAt': DateTime.now().toIso8601String(),
    'status': 'pending',
    'orderTotal': 120000,
    'orderPaid': 70000,
    'orderBalance': 50000,
  },
  {
    'requestId': 'r2',
    'orderId': '64f0000000000000000a0002',
    'orderNumber': 'ORD-1002',
    'customer': 'Lakshmi Builders',
    'action': 'add',
    'amount': 8000,
    'paymentMode': 'credit',
    'paymentMethod': 'credit',
    'requestedByName': 'Meena',
    'status': 'failed',
    'creditInsufficient': true,
    'availableCreditAtRequest': 1000,
  },
];

// ─── Fakes ─────────────────────────────────────────────────────────────────────

/// The HR lists above; [calls] records which endpoints a screen asked for.
class _FakeHrRepository extends HrRepository {
  _FakeHrRepository() : super(ApiClient());

  final calls = <String>[];

  Future<List<Json>> _rows(String name, List<Json> rows) async {
    calls.add(name);
    return rows;
  }

  @override
  Future<List<Employee>> employees() async {
    calls.add('employees');
    return _employees.map(Employee.new).toList();
  }

  @override
  Future<List<Json>> interviews() => _rows('interviews', _interviews);

  @override
  Future<List<Json>> attendanceList([Map<String, dynamic>? params]) => _rows('attendance', _attendance);

  @override
  Future<List<Json>> leaveRequests([Map<String, dynamic>? params]) => _rows('leaves', _leaves);

  @override
  Future<List<Json>> permissionRequests([Map<String, dynamic>? params]) => _rows('permissions', _permissionRequests);

  @override
  Future<List<Json>> hrAssets([Map<String, dynamic>? params]) => _rows('assets', _assets);

  @override
  Future<List<Json>> hrAssetRequests([Map<String, dynamic>? params]) => _rows('asset-requests', _assetRequests);

  @override
  Future<List<Json>> assetReturns([Map<String, dynamic>? params]) => _rows('asset-returns', _assetReturns);

  @override
  Future<Json> myAttendanceContext() async {
    calls.add('me-context');
    return _meContext;
  }
}

/// The dashboard's figures over the HR lists above (default: Today).
HrDashboardStats _stats({DatePresetValue range = DatePresetValue.today}) => HrDashboardStats(
  employees: _employees,
  interviews: _interviews,
  attendance: _attendance,
  leaves: _leaves,
  permissions: _permissionRequests,
  assets: _assets,
  assetRequests: _assetRequests,
  assetReturns: _assetReturns,
  inRange: range.contains,
);

/// The dashboard's KPI cards as "label value".
List<String> _kpis(WidgetTester tester) => [
  for (final i in tester.widget<StatGrid>(find.byType(StatGrid)).items) '${i.label} ${i.value}',
];

class _FakeAccountsRepository extends AccountsRepository {
  _FakeAccountsRepository() : super(ApiClient());

  @override
  Future<List<AccountOrder>> orders() async => _orders.map(AccountOrder.new).toList();

  @override
  Future<Map<String, String>> vendorNames() async => const {'v1': 'Sri Murugan Cements'};

  @override
  Future<List<PaymentApproval>> paymentApprovals(String status) async =>
      status == 'pending' ? _approvals.map(PaymentApproval.new).toList() : const [];
}

/// An Accounts Management page ledger with a manual purchase and ledger entry
/// next to the web's sample expenses.
AccountsLocalLedger _seededLedger() => AccountsLocalLedger()
  ..savePurchase(
    const PurchaseEntry(
      id: 'manual-po-1',
      poNumber: 'PO-482913',
      vendor: 'Sri Murugan Cements',
      purchaseInvoice: 'PINV-7781',
      amount: 185000,
      paymentStatus: 'Partially Paid',
    ),
  )
  ..saveLedger(
    LedgerEntry(
      id: 'manual-1',
      party: 'Kongu Steel Traders',
      type: 'Payable',
      amount: 64000,
      dueDate: DateTime.now().add(const Duration(days: 2)),
      status: 'Due Soon',
    ),
  );

class _FakeStaffRepository extends StaffRepository {
  _FakeStaffRepository() : super(ApiClient());

  @override
  Future<List<InventoryItem>> inventory() async => const [];

  @override
  Future<int> unreadCount() async => 0;
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  bool dark = false,
  double width = 1080,
  Json user = _superAdmin,
  _FakeHrRepository? hr,
}) async {
  tester.view.physicalSize = Size(width, 9000);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);

  final auth = _FakeAuth();
  await auth.debugSignInForTest(user);
  final staffRepo = _FakeStaffRepository();

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        Provider<StaffRepository>.value(value: staffRepo),
        Provider<HrRepository>.value(value: hr ?? _FakeHrRepository()),
        Provider<AccountsRepository>.value(value: _FakeAccountsRepository()),
        ChangeNotifierProvider(create: (_) => ThemeController()),
        ChangeNotifierProvider(create: (_) => NotificationCenter(auth, staffRepo)),
      ],
      child: MaterialApp(
        theme: AppTheme.panel(dark: dark),
        home: home,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('HR dashboard: the overview KPIs, charts and tables for SuperAdmin', (tester) async {
    final hr = _FakeHrRepository();
    await _pump(tester, const HrDashboardScreen(), hr: hr);

    // HrDashboard.jsx's twelve overview cards, in its order, over Today's rows.
    expect(_kpis(tester), [
      'Total Employees 2',
      'Active Employees 1',
      'Interviews 3',
      'Selected Candidates 1',
      'Present 2',
      'Late 1',
      'Absent 1',
      'Pending Leaves 1',
      'Pending Permissions 1',
      'Total Assets 3',
      'Allocated Assets 1',
      'Pending Asset Requests 1',
    ]);
    for (final title in [
      'Attendance Overview',
      'Asset Status',
      'Interview Pipeline',
      'Employees by Designation',
      'Recent Leave Requests',
      'Asset Requests',
      'Recent Employees',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(find.byType(CartesianChart), findsNWidgets(3));
    expect(find.textContaining('Today ('), findsOneWidget);

    // Tables: Today's leave, asset request and joiners; last year's are left out.
    expect(find.textContaining('Type: Casual Leave'), findsOneWidget);
    expect(find.text('Asset: Laptop'), findsOneWidget);
    expect(find.text('Designation: Sales Manager'), findsOneWidget);
    expect(find.text('Karthik Selvam'), findsNWidgets(2));
    expect(find.text('Priya Raman'), findsNWidgets(2));
    expect(find.text('On Leave'), findsOneWidget);
    expect(find.text('Old Timer'), findsNothing);

    // SuperAdmin has no punch card, so no employee context is asked for.
    expect(find.text('Punch In'), findsNothing);
    expect(find.text('Punch Out'), findsNothing);
    expect(hr.calls, isNot(contains('me-context')));
    expect(
      hr.calls.toSet(),
      containsAll([
        'employees',
        'interviews',
        'attendance',
        'leaves',
        'permissions',
        'assets',
        'asset-requests',
        'asset-returns',
      ]),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('HR dashboard without the overview: attendance KPIs, leaves and the punch card', (tester) async {
    final hr = _FakeHrRepository();
    await _pump(tester, const HrDashboardScreen(), user: _staffUser, hr: hr);

    expect(_kpis(tester), ['Present 2', 'Late 1', 'Absent 1', 'Pending Leaves 1', 'Pending Permissions 1']);
    for (final title in ['Attendance Overview', 'Asset Status', 'Asset Requests', 'Recent Employees']) {
      expect(find.text(title), findsNothing, reason: title);
    }
    expect(find.text('Recent Leave Requests'), findsOneWidget);
    expect(find.byType(CartesianChart), findsNothing);
    // The overview lists are never fetched.
    for (final call in ['employees', 'interviews', 'assets', 'asset-requests', 'asset-returns']) {
      expect(hr.calls, isNot(contains(call)), reason: call);
    }

    // EmployeePunchCard: today's record is punched in, so Punch Out / Start Break.
    expect(hr.calls, contains('me-context'));
    expect(find.text('Priya Raman'), findsOneWidget);
    expect(find.text('EMP-1001'), findsOneWidget);
    expect(find.text('Sales Manager'), findsOneWidget);
    expect(find.text('Erode'), findsOneWidget);
    expect(find.textContaining('Current Time: ', findRichText: true), findsOneWidget);
    expect(find.textContaining('Punch In: 09:12 AM', findRichText: true), findsOneWidget);
    expect(find.textContaining('Punch Out: ', findRichText: true), findsNothing);
    expect(find.textContaining('0 / 45 mins', findRichText: true), findsOneWidget);
    expect(find.textContaining('Brough Road, Erode - 638004, Tamil Nadu, India', findRichText: true), findsOneWidget);
    expect(find.text('Leave Request'), findsOneWidget);
    expect(find.text('Punch Out'), findsOneWidget);
    expect(find.text('Start Break'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HR designation users get the overview and the punch card', (tester) async {
    final hr = _FakeHrRepository();
    await _pump(tester, const HrDashboardScreen(), user: _hrUser, hr: hr);

    expect(_kpis(tester), hasLength(12));
    expect(find.text('Attendance Overview'), findsOneWidget);
    expect(find.text('Punch Out'), findsOneWidget);
    expect(hr.calls, containsAll(['employees', 'me-context']));
    expect(tester.takeException(), isNull);
  });

  test('HR dashboard stats port the web formulas', () {
    // m1 / h1
    expect(m1(null), '—');
    expect(m1(''), '—');
    expect(m1(0), '₹0');
    expect(m1(125000), '₹1,25,000');
    expect(h1(null), '—');
    expect(h1('2026-12-05'), '05 Dec 2026');

    // Today: last year's rows and the undated permission are left out; assets
    // are never filtered.
    final s = _stats();
    expect(
      [
        s.totalEmployees,
        s.activeEmployees,
        s.totalInterviews,
        s.selectedCandidates,
        s.presentCount,
        s.lateCount,
        s.halfDayCount,
        s.absentCount,
        s.leaveAttCount,
        s.pendingLeaves,
        s.pendingPermissions,
        s.totalAssets,
        s.availableAssets,
        s.allocatedAssets,
        s.pendingAssetRequests,
        s.pendingReturns,
      ],
      [2, 1, 3, 1, 2, 1, 1, 1, 1, 1, 1, 3, 1, 1, 1, 1],
    );
    expect(s.attendanceChart.map((r) => (r.$1, r.$2)), [
      ('Present', 2),
      ('Late', 1),
      ('Half Day', 1),
      ('Absent', 1),
      ('Leave', 1),
    ]);
    expect(s.interviewChart, [('Selected', 1), ('Scheduled', 1), ('Unknown', 1)]);
    // A blank asset status counts as Available in the chart, not in the KPI.
    expect(s.assetStatusChart, [
      ('Allocated', 1, hrDashboardChartColors[0]),
      ('Available', 2, hrDashboardChartColors[1]),
    ]);
    expect(s.designationChart, [('Sales Manager', 1), ('Accountant', 1)]);

    // A custom range on last year's day picks only those rows.
    final day = DateTime(DateTime.now().year - 1, 6, 1);
    final past = _stats(
      range: DatePresetValue(DatePreset.custom, DateTimeRange(start: day, end: day)),
    );
    expect(
      [past.totalEmployees, past.selectedCandidates, past.presentCount, past.pendingLeaves, past.pendingPermissions],
      [1, 1, 1, 1, 0],
    );
    expect([past.totalAssets, past.pendingAssetRequests, past.pendingReturns], [3, 0, 0]);

    // Designations: the six biggest, ties in first-seen order, "Unassigned" when blank.
    final staff = [
      for (final d in ['A', 'B', 'B', 'C', '', 'D', 'E', 'F', 'G', 'C', 'C'])
        <String, dynamic>{'designation': d, 'dateOfJoining': _todayKey},
    ];
    final ds = HrDashboardStats(
      employees: staff,
      interviews: const [],
      attendance: const [],
      leaves: const [],
      permissions: const [],
      assets: const [],
      assetRequests: const [],
      assetReturns: const [],
      inRange: (_) => true,
    );
    expect(ds.designationChart, [('C', 3), ('B', 2), ('A', 1), ('Unassigned', 1), ('D', 1), ('E', 1)]);
    expect(ds.interviewChart, isEmpty);
    expect(ds.assetStatusChart, isEmpty);

    // STATUS_TAG_COLOR, the leave dates and the employee label.
    expect(hrStatusTagColor('Pending'), const Color(0xFFD46B08));
    expect(hrStatusTagColor('Approved'), const Color(0xFF389E0D));
    expect(hrStatusTagColor('Resigned'), const Color(0xFFD4380D));
    expect(hrStatusTagColor('Selected'), isNull);
    expect(hrLeaveDates({'fromDate': '2026-12-05', 'toDate': '2026-12-07'}), '05 Dec – 07 Dec');
    expect(hrLeaveDates({'fromDate': '2026-12-05', 'toDate': '2026-12-05'}), '05 Dec');
    expect(hrLeaveDates({}), '—');
    expect(hrLeaveDates({'fromDate': 'soon'}), 'Invalid Date');
    expect(hrEmployeeLabel({'firstName': 'Priya', 'lastName': 'Raman', 'name': 'P'}), 'Priya Raman');
    expect(hrEmployeeLabel({'name': 'Ravi', 'employeeId': 'EMP-9'}), 'Ravi');
    expect(hrEmployeeLabel({'employeeId': 'EMP-9'}), 'EMP-9');
    expect(hrEmployeeLabel({}), '—');

    // canViewHrOverview.
    Permissions perms(Json user) => Permissions.of(AppUser(user, SessionType.staff));
    Json withSub(String key) => {
      ..._staffUser,
      'permissions': [
        {
          'module': 'hr-management',
          'submodules': [
            {
              'key': key,
              'actions': {'view': true},
            },
          ],
        },
      ],
    };
    expect(hrCanViewOverview(perms(_superAdmin)), isTrue);
    expect(hrCanViewOverview(perms(_hrUser)), isTrue);
    expect(hrCanViewOverview(perms(withSub('hr-employees'))), isTrue);
    expect(hrCanViewOverview(perms(withSub('hr-interviews'))), isTrue);
    expect(hrCanViewOverview(perms(withSub('hr-assets'))), isTrue);
    expect(hrCanViewOverview(perms(_staffUser)), isFalse);
  });

  test('punch card helpers port attendanceCalculations.js and locationService.js', () {
    // validateBranchGeofence: the web's messages, the 250 m default radius.
    const branch = {'branchName': 'Erode', 'branchId': 'BR-01', 'latitude': 11.341, 'longitude': 77.7172};
    expect(
      hrValidateBranchGeofence(employee: {'branch': ''}, branches: const [branch], lat: 0, lng: 0).error,
      'No branch is assigned to your employee profile. Please contact HR.',
    );
    expect(
      hrValidateBranchGeofence(employee: {'branch': 'Salem'}, branches: const [branch], lat: 0, lng: 0).error,
      'Assigned branch "Salem" was not found in HR Branch Settings.',
    );
    expect(
      hrValidateBranchGeofence(
        employee: {'branch': 'erode'},
        branches: const [
          {'branchName': 'Erode'},
        ],
        lat: 0,
        lng: 0,
      ).error,
      'Coordinates are not configured for branch "Erode". Please contact HR.',
    );
    final here = hrValidateBranchGeofence(
      employee: {'branch': 'BR-01'},
      branches: const [branch],
      lat: 11.341,
      lng: 77.7172,
    );
    expect((here.valid, here.distanceMeters, here.allowedRadiusMeters, here.error), (true, 0, 250, ''));
    final far = hrValidateBranchGeofence(
      employee: {'branch': 'Erode'},
      branches: const [branch],
      lat: 11.351,
      lng: 77.7172,
    );
    expect(far.valid, isFalse);
    expect(far.error, 'Outside permitted radius: you are 1112m away from Erode (allowed: 250m).');
    final wide = hrValidateBranchGeofence(
      employee: {'branch': 'Erode'},
      branches: const [
        {...branch, 'allowedRadiusMeters': 1500},
      ],
      lat: 11.351,
      lng: 77.7172,
    );
    expect((wide.valid, wide.distanceMeters), (true, 1112));
    // Fallback to workLocation and branch district when branch name isn't set.
    final byDistrict = hrResolveEmployeeBranch(
      {'workLocation': 'Madurai'},
      const [
        {'branchId': 'BRN-003', 'branchName': 'Askeva-Marketing Hub', 'district': 'Madurai'},
      ],
    );
    expect(byDistrict?['branchId'], 'BRN-003');

    // formatAddress / reverseGeocodeCoords.
    expect(
      hrFormatAddress(road: 'Perundurai Road', area: 'Perundurai Road', city: 'Erode', pincode: '638011'),
      'Perundurai Road, Erode - 638011',
    );
    expect(hrFormatAddress(), 'Tamil Nadu');
    expect(hrFormatAddress(state: 'Kerala'), 'Kerala');
    expect(
      hrPunchAddress(11.3, 77.7, {
        'address': {
          'road': 'Brough Road',
          'suburb': 'Veerappanchatram',
          'city': 'Erode',
          'postcode': '638004',
          'state': 'Tamil Nadu',
          'country': 'India',
        },
      }),
      'Brough Road, Veerappanchatram, Erode - 638004, Tamil Nadu, India',
    );
    expect(hrPunchAddress(11.3, 77.7, null), 'Tamil Nadu, India');

    // todaySelfRecord, check-in / check-out and the break timer.
    final today = HrPunchState.find(_attendance, 'EMP-1001', _todayKey);
    expect(today.record?['_id'], 'a1');
    expect((today.checkInTime, today.checkOutTime, today.isBreakActive), ('09:12', '', false));
    expect(HrPunchState.find(_attendance, 'EMP-1001', '2000-01-01').record, isNull);
    final legacy = HrPunchState({'punchIn': '09:40 AM', 'punchOut': '—'});
    expect((legacy.checkInTime, legacy.checkOutTime), ('09:40 AM', ''));
    final start = DateTime(2026, 12, 22, 13);
    final onBreak = HrPunchState({'activeBreakStart': '13:00', 'activeBreakStartAt': start.toIso8601String()});
    expect(onBreak.isBreakActive, isTrue);
    expect(onBreak.breakElapsed(start.add(const Duration(minutes: 2, seconds: 5))), '02:05');
    expect(HrPunchState({'activeBreakStart': '13:00'}).breakElapsed(start), 'Active');
    expect(today.breakElapsed(start), '');

    // The day's breaks: the finished ones, and when the running one began.
    expect(today.breaks, isEmpty);
    expect(today.activeBreakStartTime, '');
    expect(onBreak.activeBreakStartTime, '13:00');
    final breaks = HrPunchState({
      'breaks': [
        {'startTime': '11:00', 'endTime': '11:10', 'durationMinutes': 10},
        {'startTime': '16:00', 'endTime': '16:15', 'durationMinutes': 15},
      ],
    }).breaks;
    expect(breaks.map((b) => (b['startTime'], b['endTime'])), [('11:00', '11:10'), ('16:00', '16:15')]);

    // Hidden for SuperAdmin, Vendor and Agent.
    expect(hrPunchCardVisible(signedIn: true, isSuperAdmin: false, normDesignation: 'HR'), isTrue);
    expect(hrPunchCardVisible(signedIn: true, isSuperAdmin: false, normDesignation: ''), isTrue);
    expect(hrPunchCardVisible(signedIn: true, isSuperAdmin: true, normDesignation: ''), isFalse);
    expect(hrPunchCardVisible(signedIn: true, isSuperAdmin: false, normDesignation: 'Vendor'), isFalse);
    expect(hrPunchCardVisible(signedIn: true, isSuperAdmin: false, normDesignation: 'Agent'), isFalse);
    expect(hrPunchCardVisible(signedIn: false, isSuperAdmin: false, normDesignation: 'HR'), isFalse);
  });

  testWidgets('accounts dashboard derives KPIs and invoices from today\'s orders', (tester) async {
    await _pump(tester, const AccountsDashboardScreen());

    for (final label in [
      'Total Sales Billed',
      'Procurement Spend',
      'Operating Expenses',
      'Net Operating Cash',
      'Financial Summary',
      'Expense Breakdown',
      'Receivables vs Payables',
      'Monthly Revenue & Expenses Trend',
      'Accounts Sales Invoices',
      'Purchase Ledger',
      'Ledger Payments',
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.textContaining('Today ('), findsOneWidget);
    // Sales exclude the cancelled order and last year's: ₹1,20,000 + ₹45,000.
    expect(find.text('₹1,65,000'), findsWidgets);
    // Procurement includes the cancelled order's cost: ₹80,000 + ₹4,000.
    expect(find.text('₹84,000'), findsWidgets);
    expect(find.text('₹76,000'), findsWidgets);
    expect(find.text('1 Categories'), findsOneWidget);
    expect(find.text('Sathish Constructions'), findsOneWidget);
    expect(find.text('Cancelled Co'), findsNothing);
    expect(find.text('Last Year Traders'), findsNothing);
    expect(find.textContaining('waiting for approval'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('accounts charts: expense row tooltip and a ₹ trend tooltip', (tester) async {
    await _pump(tester, const AccountsDashboardScreen());
    await tester.pump(const Duration(seconds: 1));

    // Expense Breakdown: the row shows its value and share; a tap opens the
    // tooltip with the web's series name.
    final row = find.text('Transport & ...');
    await tester.ensureVisible(row);
    await tester.pump();
    expect(find.text('₹5,000 · 100%'), findsOneWidget);
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('Amount (₹)', findRichText: true), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));

    // Monthly trend: a legend for both series, and a tap on this month's
    // slot shows both values in full rupees.
    final chart = find.byType(CartesianChart);
    await tester.ensureVisible(chart);
    await tester.pump(const Duration(seconds: 1));
    expect(find.descendant(of: chart, matching: find.text('Sales Revenue')), findsOneWidget);
    expect(find.descendant(of: chart, matching: find.text('Expenses')), findsOneWidget);
    final tip = find.byType(ChartTipCard);
    expect(tip, findsNothing);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final month = months[DateTime.now().month - 1];
    final box = tester.getRect(chart);
    var found = false;
    // Step across the months (each tap moves the tooltip) until this one opens.
    for (var x = box.left + 2; x < box.right && !found; x += 6) {
      await tester.tapAt(Offset(x, box.top + 60));
      await tester.pump();
      found = find.descendant(of: tip, matching: find.text(month)).evaluate().isNotEmpty;
    }
    expect(found, isTrue, reason: 'tooltip for $month');
    expect(find.descendant(of: tip, matching: find.text('₹1,65,000')), findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('₹89,000')), findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('Sales Revenue')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('accounts dashboard stats port the web formulas', () {
    final orders = _orders.map(AccountOrder.new).toList();
    final today = AccountsDashboardStats.from(orders, DatePresetValue.today);
    expect(today.totalSales, 165000);
    expect(today.totalPurchase, 84000);
    expect(today.totalExpenses, 5000);
    expect(today.netCash, 76000);
    expect(today.receivables, 50000);
    expect(today.payables, 84000);
    expect(today.expenseBars, [('Transport & ...', 5000)]);
    expect(today.latestInvoices.map((o) => o.orderNumber), ['ORD-1001', 'ORD-1002']);
    final m = DateTime.now().month - 1;
    expect(today.monthlySales[m], 165000);
    expect(today.monthlyExpenses[m], 89000);

    final day = DateTime(DateTime.now().year - 1, 6, 1);
    final lastYear = AccountsDashboardStats.from(
      orders,
      DatePresetValue(DatePreset.custom, DateTimeRange(start: day, end: day)),
    );
    expect(lastYear.totalSales, 70000);
    expect(lastYear.receivables, 70000);
    expect(lastYear.monthlySales[5], 70000);
  });

  test('accounts tab totals, ledgers and approvals match the web', () {
    final orders = _orders.map(AccountOrder.new).toList();
    final purchases = PurchaseEntry.fromOrders(orders, const {'v1': 'Sri Murugan Cements'});
    expect(purchases.map((p) => (p.poNumber, p.vendor, p.purchaseInvoice, p.paymentStatus)), [
      ('PO-0A0001', 'Sri Murugan Cements', 'PINV-0A0001', 'Partially Paid'),
      ('PO-0A0003', '—', 'PINV-0A0003', 'Pending'),
    ]);
    final pt = PurchaseTotals(purchases);
    expect((pt.total, pt.paid, pt.pending, pt.count), (84000, 0, 84000, 2));

    final st = SalesTotals(orders.where((o) => !o.isCancelled).toList());
    expect((st.invoiced, st.collected, st.outstanding, st.count), (235000, 115000, 120000, 3));

    final ledger = LedgerEntry.fromOrders(orders);
    expect(ledger.map((e) => (e.party, e.type, e.amount)), [
      ('Sathish Constructions', 'Receivable', 50000),
      ('Last Year Traders', 'Receivable', 70000),
      ('Vendor for ORD-1001', 'Payable', 80000),
      ('Vendor for ORD-1003', 'Payable', 4000),
    ]);
    final lt = LedgerTotals(ledger);
    // Payables are due on their order date, so past orders are Overdue.
    expect((lt.receivable, lt.payable, lt.net, lt.overdue), (120000, 84000, 36000, 2));
    final now = DateTime.now();
    expect(autoLedgerStatus(now.add(const Duration(days: 2)), now: now), 'Due Soon');
    expect(autoLedgerStatus(now.add(const Duration(days: 10)), now: now), 'Open');
    expect(autoLedgerStatus(now.subtract(const Duration(hours: 1)), now: now), 'Overdue');

    final et = ExpenseTotals(webExpenseSeed);
    expect((et.total, et.salary, et.transport, et.others, et.count), (339900, 245000, 57200, 37700, 6));

    final approvals = _approvals.map(PaymentApproval.new).toList();
    expect(approvals.where((r) => r.matches('utr998')).map((r) => r.requestId), ['r1']);
    expect(approvals.where((r) => r.matches('MEENA')).map((r) => r.requestId), ['r2']);
    final summary = ApprovalSummary(approvals);
    expect((summary.waiting, summary.waitingAmount, summary.failed), (1, 25000, 1));
    expect(approvalConfirmText(approvals.first), '₹25,000 will be applied to order ORD-1001.');

    expect(rupees(165000), '₹1,65,000');
    expect(rupees(-2500), '₹-2,500');
    expect(normalizeAccountsTab('expenses'), 'expense');
    expect(normalizeAccountsTab('bogus'), 'purchase');
  });

  testWidgets('accounts manage opens the approvals tab from ?tab=', (tester) async {
    await _pump(tester, const AccountsManageScreen(initialTab: 'approvals'), dark: true);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Payment Approvals'), findsOneWidget);
    expect(find.text('ORD-1001'), findsOneWidget);
    expect(find.text('Online Payment – UPI • Order Payment'), findsOneWidget);
    expect(find.text('1 waiting • ₹25,000'), findsOneWidget);
    expect(find.text('1 failed (needs credit)'), findsOneWidget);
    expect(find.text('FAILED • Not enough credit'), findsOneWidget);

    // The credit-insufficient request cannot be approved.
    final approve = tester.widgetList<FilledButton>(find.widgetWithText(FilledButton, 'Approve')).toList();
    expect(approve, hasLength(2));
    expect(approve.where((b) => b.onPressed == null), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('expense tab starts with the web sample rows and category KPIs', (tester) async {
    await _pump(tester, const AccountsManageScreen(initialTab: 'expenses'));

    expect(find.text('Diesel & toll for 6 transit mixers — Erode to Salem delivery'), findsOneWidget);
    expect(find.text('14 Mar 2026'), findsOneWidget);
    for (final (label, value) in [
      ('Total Expenses', '₹3,39,900'),
      ('Salaries', '₹2,45,000'),
      ('Transport & Vehicle', '₹57,200'),
      ('Other Expenses', '₹37,700'),
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
      expect(find.text(value), findsWidgets, reason: value);
    }
    expect(find.text('Add Expense'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('purchase tab lists manual entries before order purchases', (tester) async {
    final ledger = AccountsLocalLedger(seedExpenses: const [])
      ..savePurchase(
        const PurchaseEntry(
          id: 'manual-po-1',
          poNumber: 'PO-482913',
          vendor: 'Kongu Steel Traders',
          purchaseInvoice: 'PINV-7781',
          amount: 185000,
          paymentStatus: 'Paid',
        ),
      );
    await _pump(tester, AccountsManageScreen(initialTab: 'purchase', ledger: ledger));

    expect(find.text('PO-482913'), findsOneWidget);
    expect(find.text('PO-0A0001'), findsOneWidget);
    expect(find.text('Sri Murugan Cements'), findsOneWidget);
    expect(find.text('PO-0A0003'), findsOneWidget);
    expect(find.text('₹2,69,000'), findsOneWidget); // Total Purchase Value
    expect(find.text('₹1,85,000'), findsWidgets); // Paid to Vendors (the Paid manual row)
    expect(find.text('₹84,000'), findsOneWidget); // Pending Payables
    expect(find.text('1-3 of 3'), findsOneWidget);
    expect(find.text('New Purchase Entry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sales tab lists non-cancelled orders as invoices', (tester) async {
    await _pump(tester, const AccountsManageScreen(initialTab: 'sales'));
    expect(find.text('₹2,35,000'), findsOneWidget); // Total Invoiced
    expect(find.text('Last Year Traders'), findsOneWidget);
    expect(find.text('Cancelled Co'), findsNothing);
    expect(find.text('New Invoice'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payments tab derives receivables and payables from orders', (tester) async {
    await _pump(tester, const AccountsManageScreen(initialTab: 'payments'));
    expect(find.text('+₹50,000'), findsOneWidget);
    expect(find.text('−₹80,000'), findsOneWidget);
    expect(find.text('Vendor for ORD-1003'), findsOneWidget);
    expect(find.text('+₹36,000'), findsOneWidget); // Net Position
    expect(find.text('From Order'), findsNWidgets(4));
    expect(find.text('Add Ledger Entry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // 832 px at 2.6 dpr = 320 dp, the narrowest phones in use.
  for (final (name, screen) in [
    ('HR dashboard', const HrDashboardScreen() as Widget),
    ('accounts dashboard', const AccountsDashboardScreen()),
    ('payment approvals', AccountsManageScreen(initialTab: 'approvals', ledger: _seededLedger())),
    ('sales tab', AccountsManageScreen(initialTab: 'sales', ledger: _seededLedger())),
    ('purchase tab', AccountsManageScreen(initialTab: 'purchase', ledger: _seededLedger())),
    ('expense tab', AccountsManageScreen(initialTab: 'expense', ledger: _seededLedger())),
    ('payments tab', AccountsManageScreen(initialTab: 'payments', ledger: _seededLedger())),
  ]) {
    testWidgets('$name fits a 320 dp phone', (tester) async {
      await _pump(tester, screen, width: 832);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('HR dashboard with the punch card fits a 320 dp phone', (tester) async {
    await _pump(tester, const HrDashboardScreen(), width: 832, user: _staffUser);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Punch Out'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
