import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image/image.dart' as img;
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/data/models/app_user.dart';
import 'package:rpc_builders_supply/features/staff/hr/assets/assets_models.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_models.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_repository.dart';
import 'package:rpc_builders_supply/features/staff/hr/salary/salary_models.dart';
import 'package:rpc_builders_supply/features/staff/hr/salary/salary_screen.dart';
import 'package:rpc_builders_supply/features/staff/hr/settings/hr_settings_models.dart';
import 'package:rpc_builders_supply/features/staff/permissions.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

class _FakeSalaryHrRepository extends HrRepository {
  _FakeSalaryHrRepository() : super(ApiClient());

  Json? lastBonusBody;
  Json? lastDeductionBody;
  Json? lastPayrollBody;
  String? lastPaidId;

  @override
  Future<List<Employee>> employees() async => [
    Employee({'_id': 'e1', 'employeeId': 'EMP-001', 'name': 'Ravi Kumar', 'designation': 'Sales Executive'}),
    Employee({
      '_id': 'e2',
      'employeeId': 'EMP-006',
      'name': 'vijay ram',
      'role': 'Sales and Purchase',
      'designation': 'Sales and Purchase',
      'branch': 'Geniebox',
      'dateOfJoining': '2026-12-24',
    }),
  ];

  @override
  Future<Json> hrSettings() async => const {'payslipTemplate': <String, dynamic>{}};

  @override
  Future<List<Json>> bonusAdvances([Map<String, dynamic>? params]) async => [
    {
      '_id': 'ba1',
      'recordId': 'ADV-001',
      'recordType': 'Advance',
      'employeeId': 'EMP-001',
      'employeeName': 'Ravi Kumar',
      'payrollMonth': '2026-12',
      'amount': 5000,
      'recoveredAmount': 1000,
      'remainingBalance': 4000,
      'status': 'Approved',
    },
  ];

  @override
  Future<Json> createBonusAdvance(Json body) async {
    lastBonusBody = body;
    return {'_id': 'ba2', ...body};
  }

  @override
  Future<List<Json>> salaryDeductions([Map<String, dynamic>? params]) async => [
    {
      '_id': 'ded1',
      'deductionId': 'DED-001',
      'employeeId': 'EMP-001',
      'employeeName': 'Ravi Kumar',
      'deductionType': 'TDS',
      'deductionMonth': '2026-12',
      'deductionAmount': 1200,
      'approvalStatus': 'Approved',
    },
  ];

  @override
  Future<Json> createSalaryDeduction(Json body) async {
    lastDeductionBody = body;
    return {'_id': 'ded2', ...body};
  }

  @override
  Future<List<Json>> assetDamagesFines([Map<String, dynamic>? params]) async => const [];

  @override
  Future<List<Json>> payrolls([Map<String, dynamic>? params]) async => [
    {
      '_id': 'pay1',
      'payrollId': 'PAY-001',
      'employeeId': 'EMP-001',
      'employeeName': 'Ravi Kumar',
      'designation': 'Sales Executive',
      'payrollMonth': '2026-12',
      'totalWorkingDays': 26,
      'presentDays': 25,
      'grossSalary': 30000,
      'totalIncentives': 2500,
      'totalDeductions': 1200,
      'netSalary': 31300,
      'payrollStatus': 'Pending Approval',
    },
  ];

  @override
  Future<Json> computePayrollInputs({required String employeeId, required String payrollMonth}) async => {
    'totalWorkingDays': 26,
    'presentDays': 24,
    'paidLeaveDays': 1,
    'unpaidLeaveDays': 0,
    'absentDays': 1,
    'basicSalary': 20000,
    'totalAllowances': 10000,
    'grossSalary': 30000,
    'totalIncentives': 2000,
    'totalDeductions': 1200,
  };

  @override
  Future<Json> createPayroll(Json body) async {
    lastPayrollBody = body;
    return {'_id': 'pay2', ...body};
  }

  @override
  Future<Json> markPayrollPaid(String id, Json body) async {
    lastPaidId = id;
    return {'_id': id, 'payrollStatus': 'Paid'};
  }

  @override
  Future<List<Json>> payslips([Map<String, dynamic>? params]) async => const [];

  @override
  Future<List<Json>> incentives([Map<String, dynamic>? params]) async => [
    {'incentiveAmount': 2500, 'status': 'Approved'},
  ];
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Salary permissions accept hr-payroll and hr-salary aliases', () {
    final p = Permissions.of(
      AppUser({
        '_id': 'u2',
        'fullName': 'HR Lead',
        'designation': 'HR',
        'role': {
          'name': 'HR',
          'permissions': [
            {
              'module': 'hr-management',
              'submodules': [
                {'key': 'hr-salary', 'actions': {'view': true, 'create': true}},
              ],
            },
          ],
        },
      }, SessionType.staff),
    );
    expect(p.hasAccess('hr-management', 'hr-payroll'), isTrue);
    expect(p.canCreate('hr-management', 'hr-payroll'), isTrue);
  });

  test('SalaryModels KPIs, payslip derivation, filtering, and payloads work', () {
    final bonus = [
      BonusAdvanceRow({'recordId': 'ADV-001', 'recordType': 'Advance', 'employeeName': 'Ravi', 'payrollMonth': '2026-12', 'amount': 5000, 'remainingBalance': 3000, 'status': 'Approved'}),
    ];
    expect(filterBonusAdvances(bonus, search: 'ravi', monthKeyStr: '2026-12').length, 1);
    expect(filterBonusAdvances(bonus, monthKeyStr: '2026-11'), isEmpty);

    final deductions = [
      SalaryDeductionRow({'deductionId': 'DED-001', 'employeeName': 'Ravi', 'deductionMonth': '2026-12', 'deductionAmount': 1200, 'approvalStatus': 'Approved'}),
    ];
    final payrolls = [
      MonthlyPayrollRow({'payrollId': 'PAY-001', 'employeeId': 'EMP-001', 'employeeName': 'Ravi', 'payrollMonth': '2026-12', 'grossSalary': 30000, 'totalDeductions': 1200, 'netSalary': 31300, 'payrollStatus': 'Paid'}),
    ];

    final slips = mergePayslips(const [], payrolls);
    expect(slips.single.payslipId, 'PS-001');
    expect(slips.single.netSalary, 31300);

    final kpis = SalaryKpis.of(
      incentives: const [{'incentiveAmount': 2500, 'status': 'Approved'}],
      deductions: deductions,
      payrolls: payrolls,
    );
    expect(kpis.totalIncentives, 2500);
    expect(kpis.totalDeductions, 1200);
    expect(kpis.totalNetPayroll, 31300);

    expect(
      bonusAdvancePayload(
        recordType: 'Advance',
        employeeId: 'EMP-001',
        payrollMonth: '2026-12',
        amount: 5000,
        recoveryMode: 'Installment',
        monthlyInstallment: 1000,
      )['monthlyInstallment'],
      1000,
    );
    expect(
      payrollSavePayload(
        payrollId: 'PAY-002',
        employeeId: 'EMP-001',
        payrollMonth: '2026-12',
        payrollStatus: 'Draft',
        paymentMode: 'Bank Transfer',
        overtimeAmount: 500,
      )['overtimeAmount'],
      500,
    );
  });

  testWidgets('SalaryScreen renders all 4 tabs, KPIs, and Payroll/Payslip flow', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    final auth = _FakeAuth();
    await auth.debugSignInForTest({'_id': 'u1', 'fullName': 'Super Admin', 'roleName': 'SuperAdmin'});
    final repo = _FakeSalaryHrRepository();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthController>.value(value: auth),
          Provider<HrRepository>.value(value: repo),
        ],
        child: MaterialApp(theme: AppTheme.panel(dark: false), home: const SalaryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Salary Management'), findsOneWidget);
    expect(find.text('ADV-001'), findsOneWidget);
    expect(find.text('Approved Incentives'), findsOneWidget);
    expect(find.text('Approved Deductions'), findsOneWidget);
    expect(find.text('Net Monthly Payroll'), findsOneWidget);

    for (final tabText in ['Deductions (1)', 'Monthly Payroll (1)', 'Payslips (0)']) {
      final tab = find.textContaining(tabText);
      await tester.ensureVisible(tab);
      await tester.pumpAndSettle();
      await tester.tap(tab);
      await tester.pumpAndSettle();
      if (tabText.startsWith('Deductions')) expect(find.text('DED-001'), findsOneWidget);
      if (tabText.startsWith('Monthly Payroll')) expect(find.text('PAY-001'), findsOneWidget);
      if (tabText.startsWith('Payslips')) expect(find.text('No payslips generated yet'), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  test('Salary date range, FilterDataBar conditions, and PayslipDocumentData formatting work', () {
    expect(formatPdfCurrency(8550), 'Rs. 8,550.00');
    expect(numberToWordsINR(8550), 'Eight Thousand Five Hundred and Fifty Rupees Only');
    expect(numberToWordsINR(0), 'Zero Rupees Only');
    expect(numberToWordsINR(125000), 'One Lakh Twenty Five Thousand Rupees Only');
    expect(maskAccountNumber('1234567890'), 'XXXXXX7890');
    expect(maskAccountNumber(''), '—');

    final decRange = DateTimeRange(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 31));
    final novRange = DateTimeRange(start: DateTime(2026, 11, 1), end: DateTime(2026, 11, 30));

    final payrolls = [
      MonthlyPayrollRow({
        'payrollId': 'PAY-006',
        'employeeId': 'EMP-006',
        'employeeName': 'vijay ram',
        'role': 'Sales and Purchase',
        'designation': 'Sales and Purchase',
        'payrollMonth': '2026-12',
        'totalWorkingDays': 27,
        'presentDays': 0,
        'paidLeaveDays': 0,
        'unpaidLeaveDays': 0,
        'absentDays': 0,
        'basicSalary': 9000,
        'totalAllowances': 0,
        'grossSalary': 9000,
        'totalIncentives': 0,
        'overtimeAmount': 0,
        'bonusAmount': 0,
        'totalDeductions': 450,
        'netSalary': 8550,
        'paymentDate': '2026-12-25',
        'paymentMode': 'Bank Transfer',
        'payrollStatus': 'Paid',
      }),
    ];

    expect(filterPayrolls(payrolls, dateRange: decRange).length, 1);
    expect(filterPayrolls(payrolls, dateRange: novRange), isEmpty);

    final fields = salaryFilterFields(
      employeeOptions: const [('EMP-006 — vijay ram', 'EMP-006')],
      statusOptions: payrollStatuses,
    );
    expect(
      filterPayrolls(
        payrolls,
        conditions: const [FilterCondition('employeeId', 'EMP-006'), FilterCondition('status', 'Paid')],
        fields: fields,
      ).length,
      1,
    );
    expect(
      filterPayrolls(
        payrolls,
        conditions: const [FilterCondition('employeeName', 'someoneelse')],
        fields: fields,
      ),
      isEmpty,
    );

    final emp = Employee({
      'employeeId': 'EMP-006',
      'firstName': 'vijay',
      'lastName': 'ram',
      'role': 'Sales and Purchase',
      'designation': 'Sales and Purchase',
      'branch': 'Geniebox',
      'dateOfJoining': '2026-12-24',
    });
    final slip = mergePayslips(const [], payrolls).single;
    final doc = PayslipDocumentData.from(
      slip: slip,
      payroll: payrolls.single,
      employee: emp,
      template: PayslipTemplateConfig.defaults,
    );
    expect(doc.payslipId, 'PS-006');
    expect(doc.payrollId, 'PAY-006');
    expect(doc.payrollMonth, 'December 2026');
    expect(doc.totalWorkingDays, 27);
    expect(doc.statutoryAndManualDeductions, 450);
    expect(doc.netSalary, 8550);
    expect(doc.amountInWords, 'Eight Thousand Five Hundred and Fifty Rupees Only');
    expect(doc.locationBranch, 'Geniebox');
    expect(doc.dateOfJoining, '24 Dec 2026');
  });

  testWidgets('SalaryScreen Filter Data modal and PDF Payslip view render cleanly at 320dp+', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final auth = _FakeAuth();
    await auth.debugSignInForTest({'_id': 'u1', 'fullName': 'Super Admin', 'roleName': 'SuperAdmin'});
    final repo = _PayslipRepo();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthController>.value(value: auth),
          Provider<HrRepository>.value(value: repo),
        ],
        child: MaterialApp(theme: AppTheme.panel(dark: false), home: const SalaryScreen(initialTab: 'payslips')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('From Date  →  To Date'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);

    // Open Filter Data modal
    await tester.tap(find.byTooltip('Filter Data'));
    await tester.pumpAndSettle();
    expect(find.text('Filter Data'), findsOneWidget);
    expect(find.text('No filters added yet'), findsOneWidget);
    expect(find.text('Add a condition below to filter salary records'), findsOneWidget);
    expect(find.text('Add Filter Condition'), findsOneWidget);
    expect(find.text('Clear Filters'), findsOneWidget);
    expect(find.text('Apply'), findsOneWidget);

    await tester.tap(find.text('Clear Filters'));
    await tester.pumpAndSettle();

    // Open Payslip PDF sheet
    await tester.tap(find.text('PDF'));
    await tester.pumpAndSettle();

    expect(find.text('SALARY PAYSLIP'), findsOneWidget);
    expect(find.text('EMPLOYEE DETAILS'), findsOneWidget);
    expect(find.text('EMPLOYER & PAYMENT DETAILS'), findsOneWidget);
    expect(find.text('WORKING DAYS'), findsOneWidget);
    expect(find.text('EARNINGS'), findsOneWidget);
    expect(find.text('DEDUCTIONS'), findsOneWidget);
    expect(find.text('NET SALARY PAYABLE'), findsOneWidget);
    expect(find.text('Eight Thousand Five Hundred and Fifty Rupees Only'), findsOneWidget);
    expect(find.text('Notes & Declaration'), findsOneWidget);
    expect(find.text('Authorized Signatory'), findsOneWidget);
    expect(find.text('Download PDF'), findsOneWidget);

    await tester.ensureVisible(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // Switch Payslips tab from Card view to Table view and verify Web columns.
    await tester.ensureVisible(find.byTooltip('Table view'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Table view'));
    await tester.pumpAndSettle();

    expect(find.text('PAYSLIP ID'), findsOneWidget);
    expect(find.text('BASIC'), findsOneWidget);
    expect(find.text('ALLOWANCES'), findsOneWidget);
    expect(find.text('INCENTIVES'), findsOneWidget);
    expect(find.text('GROSS'), findsOneWidget);
    expect(find.text('NET SALARY'), findsOneWidget);
    expect(find.text('GENERATED'), findsOneWidget);
    expect(find.text('PAYSLIP PDF'), findsOneWidget);
    expect(find.text('10 / page'), findsOneWidget);
    expect(find.text('PS-006'), findsOneWidget);

    // Check Bonus & Advance Web table columns (including RECOVERED & REMAINING BALANCE).
    final bonusTab = find.textContaining('Bonus & Advance');
    await tester.ensureVisible(bonusTab);
    await tester.pumpAndSettle();
    await tester.tap(bonusTab);
    await tester.pumpAndSettle();
    expect(find.text('RECOVERED'), findsOneWidget);
    expect(find.text('REMAINING BALANCE'), findsOneWidget);
    expect(find.text('ACTIONS'), findsOneWidget);

    // Switch back to Card view cleanly.
    await tester.ensureVisible(find.byTooltip('Card view'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Card view'));
    await tester.pumpAndSettle();
    expect(find.text('ADV-001'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  test('buildSinglePageA4PdfFromPng emits valid %PDF-1.4 document with JPEG XObject and xref', () {
    final sample = img.Image(width: 24, height: 32);
    img.fill(sample, color: img.ColorRgb8(11, 59, 96));
    final png = Uint8List.fromList(img.encodePng(sample));

    final pdfBytes = buildSinglePageA4PdfFromPng(png);
    expect(pdfBytes, isNotNull);
    final ascii = latin1.decode(pdfBytes!);
    expect(ascii.startsWith('%PDF-1.4\n'), isTrue);
    expect(ascii, contains('/MediaBox [0 0 595.28 841.89]'));
    expect(ascii, contains('/Filter /DCTDecode'));
    expect(ascii, contains('xref\n0 6\n'));
    expect(ascii.trimRight().endsWith('%%EOF'), isTrue);
  });
}

class _PayslipRepo extends _FakeSalaryHrRepository {
  @override
  Future<List<Json>> payrolls([Map<String, dynamic>? params]) async => [
    {
      '_id': 'p6',
      'payrollId': 'PAY-006',
      'employeeId': 'EMP-006',
      'employeeName': 'vijay ram',
      'role': 'Sales and Purchase',
      'designation': 'Sales and Purchase',
      'payrollMonth': '2026-12',
      'totalWorkingDays': 27,
      'presentDays': 0,
      'paidLeaveDays': 0,
      'unpaidLeaveDays': 0,
      'absentDays': 0,
      'basicSalary': 9000,
      'totalAllowances': 0,
      'grossSalary': 9000,
      'totalIncentives': 0,
      'overtimeAmount': 0,
      'bonusAmount': 0,
      'totalDeductions': 450,
      'netSalary': 8550,
      'paymentDate': '2026-12-25',
      'paymentMode': 'Bank Transfer',
      'payrollStatus': 'Paid',
    },
  ];
}
