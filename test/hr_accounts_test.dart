import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/data/models/staff_models.dart';
import 'package:rpc_builders_supply/data/repositories/staff_repository.dart';
import 'package:rpc_builders_supply/features/staff/accounts/accounts_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/accounts/accounts_manage_screen.dart';
import 'package:rpc_builders_supply/features/staff/accounts/accounts_models.dart';
import 'package:rpc_builders_supply/features/staff/accounts/accounts_repository.dart';
import 'package:rpc_builders_supply/features/staff/accounts/payment_approvals_tab.dart';
import 'package:rpc_builders_supply/features/staff/widgets/date_preset_filter.dart';
import 'package:rpc_builders_supply/features/staff/hr/attendance_screen.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_models.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_repository.dart';
import 'package:rpc_builders_supply/features/staff/hr/incentives_screens.dart';
import 'package:rpc_builders_supply/features/staff/hr/payroll_screens.dart';
import 'package:rpc_builders_supply/features/staff/hr/staff_screens.dart';
import 'package:rpc_builders_supply/features/staff/widgets/chart_kit.dart' show CartesianChart, ChartTipCard;
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/notification_center.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';

// ─── Sample data shaped like the backend responses ─────────────────────────────

final _employees = <Json>[
  {
    '_id': 'e1',
    'employeeId': 'EMP-1001',
    'name': 'Priya Raman',
    'designation': 'Sales Manager',
    'department': 'Sales',
    'mobile': '9876543210',
    'email': 'priya@rpc.test',
    'basicSalary': 42000,
    'bankVerified': true,
    'status': 'Active',
  },
  {
    '_id': 'e2',
    'employeeId': 'EMP-1002',
    'name': 'Karthik Selvam',
    'designation': 'Accountant',
    'department': 'Accounts',
    'mobile': '9123456780',
    'basicSalary': 30000,
    'bankVerified': false,
    'status': 'Active',
  },
];

/// GET /hr/dashboard/stats (services/hrDashboard.service.js).
final _hrStats = <String, dynamic>{
  'totalEmployees': 2,
  'verifiedCount': 1,
  'presentCount': 1,
  'absentCount': 1,
  'attendanceRate': 50,
  'totalPayrollCost': 72000,
  'payrollMonth': 'Dec 2026',
  'departmentData': [
    {'name': 'Sales', 'value': 1},
    {'name': 'Accounts', 'value': 1},
  ],
  'weeklyAttendanceData': [
    for (final d in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']) {'day': d, 'present': 2, 'absent': 0},
  ],
  'deptSalaryData': [
    {'name': 'Sales', 'avgSalary': 42000},
    {'name': 'Accounts', 'avgSalary': 30000},
  ],
  'activeStaffPreview': _employees,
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

class _FakeHrRepository extends HrRepository {
  _FakeHrRepository() : super(ApiClient());

  @override
  Future<HrStats> stats() async => HrStats(_hrStats);

  @override
  Future<List<Employee>> employees({String? department}) async => _employees.map(Employee.new).toList();

  @override
  Future<List<AttendanceEntry>> attendance({String? date, String? month, String? employeeId}) async => [
    AttendanceEntry({
      '_id': 'a1',
      'employee': 'e1',
      'employeeId': 'EMP-1001',
      'employeeName': 'Priya Raman',
      'department': 'Sales',
      'date': date ?? '2026-12-10',
      'punchIn': '09:42 AM',
      'punchOut': '—',
      'status': 'Late',
    }),
  ];

  @override
  Future<Json> attendanceSummary(String date) async => {
    'totalEmployees': 2,
    'present': 0,
    'late': 1,
    'absent': 0,
    'leave': 0,
    'unlogged': 1,
  };

  @override
  Future<List<PayrollEntry>> payroll({String? month, String? search}) async => [
    PayrollEntry({
      '_id': 'p1',
      'employeeId': 'EMP-1001',
      'employeeName': 'Priya Raman',
      'department': 'Sales',
      'month': 'Dec 2026',
      'basic': 42000,
      'allowances': 4000,
      'incentive': 8500,
      'deductions': 1680,
      'netPay': 52820,
      'status': 'Pending Approval',
    }),
  ];

  @override
  Future<List<IncentiveClaim>> incentives({String? month, String? employeeId}) async => [
    IncentiveClaim({
      '_id': 'i1',
      'employeeId': 'EMP-1001',
      'employeeName': 'Priya Raman',
      'department': 'Sales',
      'month': 'Dec 2026',
      'ruleName': 'Lead Conversion + Collection',
      'targetAssigned': 1000000,
      'targetAchieved': 1100000,
      'achievementPercentage': 110,
      'incentiveAmount': 8500,
      'status': 'Pending Approval',
    }),
  ];

  @override
  Future<List<IncentiveRule>> incentiveRules() async => [
    IncentiveRule({
      '_id': 'rule1',
      'name': 'Lead Conversion + Collection',
      'department': 'Sales',
      'applicableRole': 'Sales Manager',
      'metricType': 'Collections',
      'rateType': 'Percentage',
      'rateValue': 1.5,
      'minTarget': 500000,
    }),
  ];
}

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

Future<void> _pump(WidgetTester tester, Widget home, {bool dark = false, double width = 1080}) async {
  tester.view.physicalSize = Size(width, 9000);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);

  final auth = _FakeAuth();
  await auth.debugSignInForTest({
    '_id': 'u1',
    'fullName': 'Super Admin',
    'email': 'superadmin@rpcbuilders.com',
    'roleName': 'SuperAdmin',
  });
  final staffRepo = _FakeStaffRepository();

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        Provider<StaffRepository>.value(value: staffRepo),
        Provider<HrRepository>.value(value: _FakeHrRepository()),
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

  testWidgets('HR dashboard renders KPIs, charts and the staff preview', (tester) async {
    await _pump(tester, const HrDashboardScreen());

    for (final label in [
      'Total Employees',
      'Present Today',
      'Department Distribution',
      'Weekly Attendance Trend',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Priya Raman'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HR charts: weekly attendance tooltip in counts, salary row tooltip', (tester) async {
    await _pump(tester, const HrDashboardScreen());
    await tester.pump(const Duration(seconds: 1));

    // Weekly Attendance Trend: tap the last day; head counts, never rupees.
    final chart = find.byType(CartesianChart);
    await tester.ensureVisible(chart);
    await tester.pump(const Duration(seconds: 1));
    final box = tester.getRect(chart);
    await tester.tapAt(Offset(box.right - 10, box.top + 60));
    await tester.pump();
    final tip = find.byType(ChartTipCard);
    expect(find.descendant(of: tip, matching: find.text('Sat')), findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('2')), findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('0')), findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('Present')), findsOneWidget);

    // Department Salary Overview: a row tap names the web's series.
    final salary = find.text('₹42,000');
    await tester.ensureVisible(salary);
    await tester.pump();
    await tester.tap(salary);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('Avg Salary', findRichText: true), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff directory lists employees with department filters', (tester) async {
    await _pump(tester, const StaffListScreen(), dark: true);

    expect(find.text('Total Staff'), findsOneWidget);
    expect(find.text('Priya Raman'), findsOneWidget);
    expect(find.text('Karthik Selvam'), findsOneWidget);

    final chip = find.widgetWithText(ChoiceChip, 'Accounts');
    await tester.ensureVisible(chip);
    await tester.pump();
    await tester.tap(chip);
    await tester.pump();
    expect(find.text('Priya Raman'), findsNothing);
    expect(find.text('Karthik Selvam'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('HR helpers port the web formatters and page formulas', () {
    // m1 / h1
    expect(m1(null), '—');
    expect(m1(''), '—');
    expect(m1(0), '₹0');
    expect(m1(125000), '₹1,25,000');
    expect(h1(null), '—');
    expect(h1('2026-12-05'), '05 Dec 2026');

    // Staff: KPIs (Sales & Marketing vs the rest), department filter, salary fallback.
    final staff = [
      ..._employees.map(Employee.new),
      Employee({'_id': 'e3', 'name': 'Mala', 'department': 'Marketing', 'salary': 18000, 'bankVerified': true}),
      Employee({'_id': 'e4', 'name': 'Arun', 'department': '', 'basicSalary': 0}),
    ];
    final kpi = StaffKpis(staff);
    expect([kpi.total, kpi.sales, kpi.ops, kpi.verified], [4, 2, 2, 2]);
    expect(staffForDepartment(staff, 'Accounts').map((e) => e.name), ['Karthik Selvam']);
    expect(staffForDepartment(staff, 'All'), hasLength(4));
    expect(staffSalaryText(staff[2]), '₹18,000');
    expect(staffSalaryText(staff[3]), '—');
    final body = staffSaveBody(
      name: ' Ravi ',
      designation: 'Driver',
      department: '',
      mobile: '9000000001',
      email: '',
      joiningDate: '',
      salary: '',
      target: '',
      incentiveRule: '',
      bankVerified: false,
      status: 'Active',
      bankDetails: const {},
    );
    expect(body['name'], 'Ravi');
    expect(body['department'], 'Operations');
    expect(body['basicSalary'], 0);
    expect(body.containsKey('target'), isTrue);
    expect(body['target'], isNull);
    expect(body.containsKey('email'), isFalse);

    // Attendance: status filter and the Total Staff fallback.
    final att = [
      AttendanceEntry({'_id': 'a1', 'status': 'Late'}),
      AttendanceEntry({'_id': 'a2', 'status': 'Present'}),
    ];
    expect(attendanceForStatus(att, 'Late').map((r) => r.id), ['a1']);
    expect(attendanceTotalStaff({'totalEmployees': 0}, 7), 7);
    expect(attendanceTotalStaff({'totalEmployees': 9}, 7), 9);
    expect(findEmployee(staff, {'employee': 'e2'})?.name, 'Karthik Selvam');
    expect(findEmployee(staff, {'employeeId': 'EMP-1001'})?.name, 'Priya Raman');

    // Payroll: filters, KPIs (pending = Pending Approval + Approved), pre-fill and net.
    final pay = [
      PayrollEntry({'month': 'Dec 2026', 'netPay': 50000, 'status': 'Paid'}),
      PayrollEntry({'month': 'Dec 2026', 'netPay': 20000, 'status': 'Approved'}),
      PayrollEntry({'month': 'Dec 2026', 'netPay': 10000, 'status': 'Pending Approval'}),
      PayrollEntry({'month': 'Nov 2026', 'netPay': 5000, 'status': 'Hold'}),
    ];
    final pk = PayrollKpis(payrollFiltered(pay, month: 'Dec 2026', status: 'All'));
    expect([pk.totalOutlay, pk.paidAmount, pk.pendingAmount, pk.count], [80000, 50000, 30000, 3]);
    expect(payrollFiltered(pay, month: 'All', status: 'Hold'), hasLength(1));
    final pre = payrollPrefill(Employee({'basicSalary': 42000, 'allowances': 4000}));
    expect([pre.basic, pre.allowances, pre.deductions, pre.netPay], [42000, 4000, 1680, 44320]);
    expect(payrollPrefill(Employee({'salary': 12000})).deductions, 0);
    expect(payrollNet('30000', '2000', '500', '1500'), 31000);
    expect(webMonthOptions(['Dec 2026', 'Aug 2026', '']), ['All', 'Aug 2026', 'Sep 2026', 'Oct 2026', 'Dec 2026']);

    // Incentives: filters, KPIs over every loaded claim, reward rate text.
    final claims = [
      IncentiveClaim({'month': 'Dec 2026', 'incentiveAmount': 8500, 'status': 'Pending Approval'}),
      IncentiveClaim({'month': 'Dec 2026', 'incentiveAmount': 4000, 'status': 'Approved'}),
      IncentiveClaim({'month': 'Dec 2026', 'incentiveAmount': 1000, 'status': 'Disbursed'}),
      IncentiveClaim({'month': 'Nov 2026', 'incentiveAmount': 700, 'status': 'Rejected'}),
    ];
    final ik = IncentiveKpis(claims, 3);
    expect([ik.totalAmount, ik.approvedAmount, ik.pendingAmount, ik.activeRules], [14200, 5000, 8500, 3]);
    expect(incentiveClaimsFiltered(claims, month: 'Dec 2026', status: 'Approved'), hasLength(1));
    expect(incentiveRateText(IncentiveRule({'rateType': 'Percentage', 'rateValue': 1.5})), '1.5%');
    expect(incentiveRateText(IncentiveRule({'rateType': 'Fixed Amount', 'rateValue': 1500})), '₹1500');

    // Dashboard: attendanceStatusData, or the Present / Absent fallback.
    expect(hrAttendanceStatus(HrStats({'presentCount': 3, 'absentCount': 1})).map((d) => '${d.label} ${d.value}'), [
      'Present 3.0',
      'Absent / Leave 1.0',
    ]);
    expect(hrAttendanceStatus(HrStats({'attendanceStatusData': []})), isEmpty);
  });

  testWidgets('attendance shows the web KPI cards and row fields', (tester) async {
    await _pump(tester, const AttendanceScreen());

    for (final label in ['Total Staff', 'Present', 'Late', 'Absent', 'On Duty', 'Delayed', 'Off / Leave']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.text('Priya Raman'), findsOneWidget);
    expect(find.text('09:42 AM'), findsOneWidget);
    // Mobile-only extras are gone: no search, no "Unlogged" cell, no punch-in card.
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Unlogged'), findsNothing);
    expect(find.text('Punch In'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payroll shows full rupee KPIs and the payslip sheet', (tester) async {
    await _pump(tester, const PayrollScreen());

    expect(find.text('Total Net Outlay'), findsOneWidget);
    expect(find.text('₹52,820'), findsWidgets);
    expect(find.text('+₹8,500'), findsOneWidget);
    expect(find.text('−₹1,680'), findsOneWidget);
    expect(find.text('All Months'), findsOneWidget);

    await tester.tap(find.byTooltip('Actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View Payslip'));
    await tester.pumpAndSettle();
    expect(find.text('NET TAKE HOME PAY'), findsOneWidget);
    expect(find.text('Salary Statement for Dec 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('incentives tabs carry the web titles and counts', (tester) async {
    await _pump(tester, const IncentivesScreen());

    expect(find.text('Staff Incentive Claims & Records (1)'), findsOneWidget);
    expect(find.text('Incentive Scheme Rules (1)'), findsOneWidget);
    expect(find.text('₹8,500'), findsWidgets);
    expect(find.text('110%'), findsOneWidget);
    expect(find.text('Log Incentive Claim'), findsOneWidget);
    expect(tester.takeException(), isNull);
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
    ('staff directory', const StaffListScreen()),
    ('attendance register', const AttendanceScreen()),
    ('payroll', const PayrollScreen()),
    ('incentive claims', const IncentivesScreen()),
    ('incentive schemes', const IncentivesScreen(initialTab: 'rules')),
    ('payroll form', const PayrollFormScreen()),
    ('incentive claim form', const IncentiveClaimFormScreen()),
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
}
