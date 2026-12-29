import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/hr/employees/employee_detail_screen.dart';
import 'package:rpc_builders_supply/features/staff/hr/employees/employee_extras_sheets.dart';
import 'package:rpc_builders_supply/features/staff/hr/employees/employee_form_screen.dart';
import 'package:rpc_builders_supply/features/staff/hr/employees/employee_models.dart';
import 'package:rpc_builders_supply/features/staff/hr/employees/employees_screen.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_models.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_repository.dart';
import 'package:rpc_builders_supply/features/staff/users/users_models.dart';
import 'package:rpc_builders_supply/features/staff/users/users_repository.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

// GET /employees rows as services/employee.service.js `toEmployee` sends them.
final _rows = <Json>[
  {
    'id': 'e1',
    'employeeId': 'EMP-001',
    'firstName': 'Arun',
    'lastName': 'Kumar',
    'gender': 'Male',
    'mobileNumber': '9876543210',
    'emailAddress': 'arun@example.com',
    'designation': 'Sales and Purchase',
    'role': 'Sales Executive',
    'employeeType': 'Full-Time',
    'workLocation': 'Chennai Main',
    'branch': 'Chennai Main',
    'employmentStatus': 'Active',
    'experienceType': 'Experienced',
    'dateOfJoining': '2026-01-15',
  },
  {
    'id': 'e2',
    'employeeId': 'EMP-002',
    'firstName': 'Divya',
    'lastName': 'R',
    'mobileNumber': '9123456780',
    'emailAddress': 'divya@example.com',
    'designation': 'Accounts',
    'role': 'Accountant',
    'employeeType': 'Contract',
    'workLocation': 'Coimbatore',
    'employmentStatus': 'Probation',
    'experienceType': 'Fresher',
    'dateOfJoining': '2026-03-10T00:00:00.000Z',
  },
  {
    'id': 'e3',
    'employeeId': 'EMP-003',
    'firstName': 'Gokul',
    'lastName': 'S',
    'designation': 'Dispatch',
    'role': 'Driver',
    'employmentStatus': 'On Leave',
  },
];

List<Employee> get _employees => _rows.map(Employee.new).toList();

/// A full employee record (GET /employees/:id).
final _full = <String, dynamic>{
  ..._rows.first,
  'dateOfBirth': '1994-05-12',
  'bloodGroup': 'O+',
  'maritalStatus': 'Single',
  'emergencyContactName': 'Ravi',
  'emergencyContactNumber': '9000000001',
  'addressLine1': '12 Anna Salai',
  'country': 'India',
  'state': 'Tamil Nadu',
  'district': 'Chennai',
  'city': 'Chennai',
  'pincode': '600001',
  'salaryType': 'Monthly',
  'basicSalary': 30000,
  'reportingManager': 'EMP-002',
  'workShift': 'General',
  'probationPeriod': 6,
  'employeeSource': 'Referral',
  'referralPersonName': 'Mani',
  'referralPhoneNumber': '9000000002',
  'totalExperienceYears': 3,
  'totalExperienceMonths': 4,
  'experiences': [
    {
      '_id': 'x1',
      'previousCompanyName': 'ACME',
      'previousDesignation': 'Executive',
      'employmentStartDate': '2020-01-01',
      'employmentEndDate': '2023-05-31',
      'lastDrawnSalary': 25000,
      'experienceCertificate': {'name': 'exp.pdf', 'url': 'https://cdn.test/exp.pdf', 'key': 'k1'},
    },
  ],
  'educations': [
    {
      'qualification': "Bachelor's Degree",
      'courseName': 'B.Com',
      'institutionName': 'Loyola',
      'yearOfPassing': '2016',
      'percentageCgpa': 82.5,
    },
  ],
  'accountNumber': '12345678',
  'personalAccountHolderName': 'Arun Kumar',
  'personalBankName': 'ICICI',
  'personalAccountNumber': '99998888',
  'personalIfscCode': 'icic0000128',
  'personalBranchName': 'T Nagar',
  'personalUpiId': 'arun@upi',
  'aadhaarNumber': '123412341234',
  'panNumber': 'abcde1234f',
  'aadhaarDocument': {
    'uid': 'u1',
    'name': 'aadhaar.pdf',
    'url': 'https://cdn.test/a.pdf',
    'mimeType': 'application/pdf',
    'size': 10,
  },
  'panDocument': [
    {'name': 'pan.png', 'url': 'https://cdn.test/p.png'},
  ],
  'resume': {'name': 'local.pdf', 'url': 'blob:abc'},
  'otherDocuments': [
    {
      'documentName': 'Driving License',
      'documentNumber': 'TN01',
      'documentFile': {'name': 'dl.pdf', 'url': 'https://cdn.test/dl.pdf'},
    },
    {'name': 'legacy.pdf', 'url': 'https://cdn.test/legacy.pdf'},
  ],
};

final _settings = <String, dynamic>{
  'branches': [
    {
      'branchName': 'Chennai Main',
      'district': 'Chennai',
      'fullAddress': 'Anna Salai',
      'allowedRadiusMeters': 300,
      'status': 'Active',
    },
    {'branchName': 'Madurai', 'district': 'Madurai', 'status': 'Inactive'},
  ],
  'shiftTemplates': <Json>[],
  'shiftSettings': [
    {
      'shiftName': 'General',
      'startTime': '09:30 AM',
      'endTime': '06:30 PM',
      'breakDurationMins': 60,
      'status': 'Active',
    },
    {'shiftName': 'Night', 'startTime': '10:00 PM', 'endTime': '06:00 AM', 'status': 'Inactive'},
  ],
};

class _CapturingApi extends ApiClient {
  Object? deleteBody;
  String? deletePath;

  @override
  Future<dynamic> delete(String path, {Object? body}) async {
    deletePath = path;
    deleteBody = body;
    return {'message': 'ok', 'reassignedLeadsCount': 0};
  }
}

class _FakeHrRepository extends HrRepository {
  _FakeHrRepository() : super(ApiClient());

  final created = <Json>[];

  @override
  Future<List<Employee>> employees() async => _employees;

  @override
  Future<Employee> employee(String id) async => Employee(_full);

  @override
  Future<String> nextEmployeeId() async => 'EMP-004';

  @override
  Future<Json> hrSettings() async => _settings;

  @override
  Future<List<Json>> incentives([Map<String, dynamic>? params]) async => [
    {
      'incentiveId': 'INC-001',
      'templateName': 'Sales Tier',
      'incentiveType': 'Target',
      'calculationPeriod': 'Monthly',
    },
  ];

  @override
  Future<List<Json>> assetAllocations([Map<String, dynamic>? params]) async => [
    {'allocationId': 'AL-1', 'assetId': 'AS-1', 'assetName': 'Laptop', 'employeeId': 'EMP-001', 'status': 'Active'},
  ];

  @override
  Future<List<Json>> assetReturns([Map<String, dynamic>? params]) async => const [];

  @override
  Future<List<Json>> assetDamagesFines([Map<String, dynamic>? params]) async => const [];

  @override
  Future<Json> createEmployee(Json body) async {
    created.add(body);
    return {
      'success': true,
      'employee': {...body, 'employeeId': 'EMP-004'},
    };
  }
}

class _FakeUsersRepository extends UsersRepository {
  _FakeUsersRepository() : super(ApiClient());

  @override
  Future<List<RoleRecord>> roles() async => [
    RoleRecord({'name': 'Sales Executive', 'designation': 'Sales and Purchase'}),
    RoleRecord({'name': 'Sales Lead', 'designation': 'Sales and Purchase', 'isActive': false}),
    RoleRecord({'name': 'Accountant', 'designation': 'Accounts'}),
  ];
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<void> _pump(WidgetTester tester, Widget home, {HrRepository? repo, double width = 1080}) async {
  tester.view.physicalSize = Size(width, 40000);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);
  final auth = _FakeAuth();
  await auth.debugSignInForTest({
    '_id': 'u1',
    'fullName': 'Super Admin',
    'email': 'superadmin@rpcbuilders.com',
    'roleName': 'SuperAdmin',
  });
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        Provider<HrRepository>.value(value: repo ?? _FakeHrRepository()),
        Provider<UsersRepository>.value(value: _FakeUsersRepository()),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: home),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('search, joining range and conditions filter like Employees.jsx', () {
    final rows = _employees;
    final fields = employeeFilterFields(rows);
    List<String> ids(List<Employee> r) => r.map((e) => e.id).toList();

    expect(filterEmployees(rows).length, 3);
    // Search: full name, ID, email, mobile, designation, role.
    expect(ids(filterEmployees(rows, search: 'arun kum')), ['e1']);
    expect(ids(filterEmployees(rows, search: 'emp-002')), ['e2']);
    expect(ids(filterEmployees(rows, search: '91234')), ['e2']);
    expect(ids(filterEmployees(rows, search: 'driver')), ['e3']);
    expect(ids(filterEmployees(rows, search: 'dispatch')), ['e3']);
    // The joining range is inclusive by day; rows without a date drop out.
    final range = DateTimeRange(start: DateTime(2026, 1, 15, 18), end: DateTime(2026, 2, 28));
    expect(ids(filterEmployees(rows, range: range)), ['e1']);
    final wide = DateTimeRange(start: DateTime(2026), end: DateTime(2026, 12, 31));
    expect(ids(filterEmployees(rows, range: wide)), ['e1', 'e2']);
    // Status is an exact select; text conditions match contains.
    expect(ids(filterEmployees(rows, conditions: [EmpCondition('employmentStatus', 'probation')], fields: fields)), [
      'e2',
    ]);
    expect(ids(filterEmployees(rows, conditions: [EmpCondition('employmentStatus', 'Prob')], fields: fields)), isEmpty);
    expect(ids(filterEmployees(rows, conditions: [EmpCondition('employeeId', '00')], fields: fields)).length, 3);
    // Employee Name matches first + last name; Designation / Role both.
    expect(ids(filterEmployees(rows, conditions: [EmpCondition('firstName', 'divya r')], fields: fields)), ['e2']);
    expect(ids(filterEmployees(rows, conditions: [EmpCondition('designation', 'accountant')], fields: fields)), ['e2']);
    // Conditions are AND-ed; empty values are ignored.
    expect(
      ids(
        filterEmployees(
          rows,
          conditions: [EmpCondition('workLocation', 'chennai main'), EmpCondition('mobileNumber', '')],
          fields: fields,
        ),
      ),
      ['e1'],
    );
    // Type and location options are the distinct values of the rows.
    expect(fields.firstWhere((f) => f.key == 'employeeType').options, ['Full-Time', 'Contract']);
    expect(fields.firstWhere((f) => f.key == 'workLocation').options, ['Chennai Main', 'Coimbatore']);
    expect(fields.firstWhere((f) => f.key == 'employmentStatus').options, [
      'Active',
      'Probation',
      'On Leave',
      'Inactive',
      'Resigned',
    ]);
  });

  test('KPI cards count the filtered rows', () {
    final k = EmployeeKpis(_employees);
    expect([k.total, k.active, k.probationOrLeave, k.experienced], [3, 1, 2, 1]);
    final f = EmployeeKpis(filterEmployees(_employees, search: 'arun'));
    expect([f.total, f.active, f.probationOrLeave, f.experienced], [1, 1, 0, 1]);
  });

  test('export columns follow handleExport', () {
    final e = _employees.first;
    expect(employeeExportColumns.map((c) => c.$1), [
      'Employee ID',
      'Full Name',
      'Gender',
      'Mobile',
      'Email',
      'Employee Type',
      'Role',
      'Designation',
      'Work Location',
      'Date of Joining',
      'Status',
      'Experience Type',
    ]);
    expect(employeeExportColumns.map((c) => c.$2(e)).toList(), [
      'EMP-001',
      'Arun Kumar',
      'Male',
      '9876543210',
      'arun@example.com',
      'Full-Time',
      'Sales Executive',
      'Sales and Purchase',
      'Chennai Main',
      '2026-01-15',
      'Active',
      'Experienced',
    ]);
  });

  test('import rows map like handleImportFile', () {
    expect(employeeFromImportRow({'Last Name': 'X', 'Mobile Number': '98765'}), isNull);
    final row = employeeFromImportRow({
      'First Name': ' Suresh ',
      'Mobile Number': '+91 98765-43210',
      'Role': '',
    }, now: DateTime.utc(2026, 12, 22, 10))!;
    expect(row['firstName'], 'Suresh');
    expect(row['lastName'], '');
    expect(row['mobileNumber'], '9876543210');
    expect(row['gender'], 'Male');
    expect(row['dateOfBirth'], '1995-01-01');
    expect(row['role'], 'Sales Executive');
    expect(row['designation'], 'Sales Executive');
    expect(row['dateOfJoining'], '2026-12-22');
    expect(row['employmentStatus'], 'Active');
    expect(row['workLocation'], 'Head Office - Chennai');
    expect(row['pincode'], '600001');
    expect(row['experienceType'], 'Fresher');
    expect(row['experiences'], isEmpty);
    final camel = employeeFromImportRow({'emailAddress': 'a@b.co', 'employmentStatus': 'Probation'})!;
    expect(camel['emailAddress'], 'a@b.co');
    expect(camel['employmentStatus'], 'Probation');
    expect(employeeImportTemplateHeaders.length, employeeImportTemplateRow.length);
  });

  test('annualized salary follows calculateAnnualSalaryLpa', () {
    expect(annualizedSalaryText(30000, 'Monthly'), '3.6 LPA');
    expect(annualizedSalaryText(30000, null), '3.6 LPA');
    expect(annualizedSalaryText(10000, 'Weekly'), '5.2 LPA');
    expect(annualizedSalaryText(12345, 'Monthly'), '1.48 LPA');
    expect(annualizedSalaryText(0, 'Monthly'), '0 LPA');
    expect(annualizedSalaryText(null, 'Monthly'), '');
  });

  test('stored files read and save like toUploadFileList / extractFileMeta', () {
    final a = EmpFile.fromStored(_full['aadhaarDocument'])!;
    expect(a.toMeta(), {
      'uid': 'u1',
      'name': 'aadhaar.pdf',
      'url': 'https://cdn.test/a.pdf',
      'mimeType': 'application/pdf',
      'size': 10,
    });
    final pan = EmpFile.fromStored(_full['panDocument'])!;
    expect(pan.uid, 'file-0-pan.png');
    expect(pan.isImage, isTrue);
    // A non-http link is not durable: no meta, so it does not count.
    expect(EmpFile.fromStored(_full['resume'])!.toMeta(), isNull);
    expect(EmpFile.fromStored(null), isNull);
    expect(
      EmpFile.forView([
        {'name': 'a', 'url': 'blob:x'},
        {'name': 'b', 'url': 'https://cdn.test/b'},
      ])!.name,
      'b',
    );
  });

  test('edit values and the save payload follow AddEmployee.jsx', () {
    final values = employeeFormValues(_full);
    expect(values['salaryAmount'], 30000);
    expect(values['confirmAccountNumber'], '12345678');
    expect(values['dateOfBirth'], DateTime(1994, 5, 12));
    expect((values['educations'] as List).first['yearOfPassing'], 2016);
    final others = asJsonList(values['otherDocuments']);
    expect(others[1]['documentName'], 'legacy.pdf');
    expect((others[1]['documentFile'] as EmpFile).url, 'https://cdn.test/legacy.pdf');

    final payload = buildEmployeePayload(
      values,
      employees: _employees,
      existingWorkLocation: 'Old Office',
      photoUrl: 'https://cdn.test/me.png',
      photoKey: 'pk',
    );
    expect(payload['salaryAmount'], 30000);
    expect(payload['basicSalary'], 30000);
    expect(payload['salary'], 30000);
    expect(payload['workLocation'], 'Chennai Main');
    expect(payload['profilePhoto'], 'https://cdn.test/me.png');
    expect(payload['profilePhotoKey'], 'pk');
    expect(payload['dateOfBirth'], '1994-05-12');
    expect(payload['dateOfJoining'], '2026-01-15');
    expect(payload['confirmationDate'], '');
    expect(payload['reportingManagerName'], 'Divya R');
    expect(payload['totalExperienceYears'], 3);
    expect(payload['totalExperienceMonths'], 4);
    final exp = asJsonList(payload['experiences']).single;
    expect(exp['_id'], 'x1');
    expect(exp['employmentStartDate'], '2020-01-01');
    expect(exp['employmentEndDate'], '2023-05-31');
    expect((exp['experienceCertificate'] as Json)['url'], 'https://cdn.test/exp.pdf');
    final edu = asJsonList(payload['educations']).single;
    expect(edu['yearOfPassing'], '2016');
    expect(edu['certificate'], isNull);
    expect(edu.containsKey('certificate'), isTrue);
    expect(payload['personalIfscCode'], 'ICIC0000128');
    expect(payload['panNumber'], 'ABCDE1234F');
    expect(payload['ifscCode'], '');
    expect(payload['resume'], isNull);
    expect(payload.containsKey('resume'), isTrue);
    expect((payload['panDocument'] as Json)['url'], 'https://cdn.test/p.png');
    expect(asJsonList(payload['otherDocuments']).first, {
      'documentName': 'Driving License',
      'documentNumber': 'TN01',
      'documentFile': {'uid': 'file-dl.pdf', 'name': 'dl.pdf', 'url': 'https://cdn.test/dl.pdf'},
    });
    // Unset selects are left out (antd drops undefined).
    expect(buildEmployeePayload({...values, 'gender': null}, employees: const []).containsKey('gender'), isFalse);
    expect(payload['employeeId'], 'EMP-001');

    // A fresher sends no experiences and zero totals; no branch falls back
    // to the stored work location.
    final fresher = buildEmployeePayload(
      {...values, 'experienceType': 'Fresher', 'branch': null},
      employees: _employees,
      existingWorkLocation: 'Old Office',
    );
    expect(fresher['experiences'], isEmpty);
    expect(fresher['totalExperienceYears'], 0);
    expect(fresher['workLocation'], 'Old Office');
    expect(fresher['reportingManagerName'], 'Divya R');
    expect(fresher.containsKey('salaryAmount'), isTrue);
    final noSalary = buildEmployeePayload({...values, 'salaryAmount': null}, employees: const []);
    expect(noSalary.containsKey('basicSalary'), isFalse);
    expect(noSalary['reportingManagerName'], '');
  });

  test('new employee defaults and the interview candidate prefill', () {
    final blank = newEmployeeFormValues(employeeId: 'EMP-004', today: DateTime(2026, 12, 22, 15));
    expect(blank['employmentStatus'], 'Active');
    expect(blank['experienceType'], 'Fresher');
    expect(blank['country'], 'India');
    expect(blank['state'], 'Tamil Nadu');
    expect(blank['salaryType'], 'Monthly');
    expect(blank['dateOfJoining'], DateTime(2026, 12, 22));
    expect(blank['educations'], [<String, dynamic>{}]);
    final prefilled = newEmployeeFormValues(
      candidate: {
        'firstName': 'Arun',
        'appliedFor': 'Accounts',
        'experienceYears': 2,
        'salaryType': 'Weekly',
        'salaryAmount': 9000,
        'resume': {'name': 'cv.pdf', 'url': 'https://cdn.test/cv.pdf'},
      },
    );
    expect(prefilled['employmentStatus'], 'Active');
    expect(prefilled['providentFundMode'], 'Percentage');
    expect(prefilled['providentFund'], 0);
    expect(prefilled['employeeStateInsuranceMode'], 'Percentage');
    expect(prefilled['employeeStateInsurance'], 0);
    expect(prefilled['experienceType'], 'Experienced');
    expect(prefilled['totalExperienceYears'], 2);
    expect(prefilled['designation'], 'Accounts');
    expect(prefilled['role'], 'Accounts');
    expect(prefilled['salaryType'], 'Weekly');
    expect(prefilled['salaryAmount'], 9000);
    expect((prefilled['resume'] as EmpFile).name, 'cv.pdf');
    expect(newEmployeeFormValues(candidate: {'experienceYears': 0})['experienceType'], 'Fresher');
  });

  test('required documents need an uploaded http file (matching AddEmployee & validator)', () {
    final base = employeeFormValues(_full);
    final durableDoc = EmpFile(uid: 'u', name: 'doc.pdf', url: 'https://cdn.test/doc.pdf');
    final complete = {
      ...base,
      'resume': durableDoc,
      'offerLetter': durableDoc,
      'educations': [
        {...asJsonList(base['educations']).first, 'certificate': durableDoc},
      ],
    };
    expect(hasRequiredEmployeeDocuments(complete), isTrue);
    expect(hasRequiredEmployeeDocuments({...complete, 'panDocument': null}), isFalse);
    expect(hasRequiredEmployeeDocuments({...complete, 'resume': null}), isFalse);
    expect(hasRequiredEmployeeDocuments({...complete, 'offerLetter': null}), isFalse);
    expect(
      hasRequiredEmployeeDocuments({
        ...complete,
        'educations': [
          {...asJsonList(complete['educations']).first, 'certificate': null},
        ],
      }),
      isFalse,
    );
    expect(
      hasRequiredEmployeeDocuments({
        ...complete,
        'experiences': [
          {...asJsonList(complete['experiences']).first, 'experienceCertificate': null},
        ],
      }),
      isFalse,
    );
  });

  test('computeEmployeeCompletionPercent and incentiveTemplateOptions match AddEmployee.jsx', () {
    final blank = newEmployeeFormValues(employeeId: 'EMP-009');
    final pct = computeEmployeeCompletionPercent(blank);
    expect(pct, inInclusiveRange(10, 25));
    expect(
      incentiveTemplateOptions([
        {
          'incentiveId': 'INC-001',
          'templateName': 'Sales Tier',
          'incentiveType': 'Target',
          'calculationPeriod': 'Monthly',
        },
      ], null),
      [('INC-001 — Sales Tier (Target · Monthly)', 'INC-001')],
    );
  });

  test('validation patterns of the form rules', () {
    expect(mobilePattern.hasMatch('9876543210'), isTrue);
    expect(mobilePattern.hasMatch('5876543210'), isFalse);
    expect(ifscPattern.hasMatch('HDFC0000128'), isTrue);
    expect(ifscPattern.hasMatch('HDFC1000128'), isFalse);
    expect(panPattern.hasMatch('ABCDE1234F'), isTrue);
    expect(panPattern.hasMatch('ABCD12345F'), isFalse);
    expect(aadhaarPattern.hasMatch('123412341234'), isTrue);
    expect(aadhaarPattern.hasMatch('12341234123'), isFalse);
    expect(pincodePattern.hasMatch('600001'), isTrue);
    expect(isValidEmail('a@b.co'), isTrue);
    expect(isValidEmail('a@b'), isFalse);
    expect(accountNumbersMatch('', ''), isTrue);
    expect(accountNumbersMatch('12345678', '12345678'), isTrue);
    expect(accountNumbersMatch('12345678', ''), isFalse);
    expect(employeeDesignations, [
      'Sales and Purchase',
      'Dispatch',
      'Accounts',
      'Lab',
      'Website',
      'Reports',
      'Planning',
      'HR',
      'Custom',
    ]);
  });

  test('form option lists', () {
    final roles = [
      {'name': 'Sales Executive', 'designation': 'Sales and Purchase'},
      {'name': 'Sales Lead', 'designation': 'sales and purchase', 'isActive': false},
      {'name': 'SuperAdmin', 'designation': 'Sales and Purchase'},
      {'name': 'Accountant', 'designation': 'Accounts'},
    ];
    expect(roleOptionsFor(roles, 'Sales and Purchase', null), ['Sales Executive']);
    expect(roleOptionsFor(roles, null, 'Legacy'), ['Legacy']);
    expect(roleOptionsFor(roles, 'Accounts', 'Accountant'), ['Accountant']);
    expect(branchOptions(asJsonList(_settings['branches']), 'Salem'), [
      ('Chennai Main (Chennai)', 'Chennai Main'),
      ('Salem', 'Salem'),
    ]);
    expect(branchOptions(asJsonList(_settings['branches']), 'chennai main').length, 1);
    final shifts = formShifts(_settings);
    expect(shifts.length, 2);
    expect(shiftOptions(shifts, null), [('General (09:30 AM - 06:30 PM)', 'General')]);
    expect(
      formShifts({
        ..._settings,
        'shiftTemplates': [
          {'shiftName': 'T'},
        ],
      }).single['shiftName'],
      'T',
    );
    expect(reportingManagerOptions(_employees, 'e1').map((o) => o.$2), ['EMP-002', 'EMP-003']);
    expect(reportingManagerOptions(_employees, null).first.$1, 'Arun Kumar (EMP-001)');
  });

  test('delete confirm texts follow employeeReassign.jsx', () async {
    expect(deleteRequiresReassign(const {}), isFalse);
    expect(deleteRequiresReassign(const {'assignedLeadsCount': 2}), isTrue);
    expect(deleteRequiresReassign(const {'requiresReassign': true}), isTrue);
    expect(
      reassignCountsText(const {'assignedLeadsCount': 1, 'reportingCount': 2}),
      '1 assigned lead and 2 reporting subordinates',
    );
    expect(reassignCountsText(const {'reportingCount': 1}), '1 reporting subordinate');
    final target = _employees[1];
    expect(reassignOptionLabel(target), 'EMP-002 — Divya R (Accounts)');
    expect(employeeDeletedMessage('EMP-001', null, const {}), 'Employee EMP-001 deleted.');
    expect(
      employeeDeletedMessage('EMP-001', target, const {'reassignedLeadsCount': 3}),
      'Employee EMP-001 deleted and data merged into Divya R (EMP-002) (3 leads reassigned).',
    );
    expect(
      employeeDeletedMessage('EMP-001', target, const {'reassignedLeadsCount': 0}),
      'Employee EMP-001 deleted and data merged into Divya R (EMP-002).',
    );

    // DELETE leaves targetEmployeeId out when there is no target.
    final api = _CapturingApi();
    final repo = HrRepository(api);
    await repo.deleteEmployeeMerging('e1', null);
    expect(api.deletePath, '/employees/e1');
    expect(api.deleteBody, <String, dynamic>{});
    await repo.deleteEmployeeMerging('e1', 'EMP-002');
    expect(api.deleteBody, {'targetEmployeeId': 'EMP-002'});
  });

  test('asset clearance of the detail page', () {
    final c = AssetClearance(
      'EMP-001',
      [
        {'allocationId': 'A1', 'employeeId': 'EMP-001', 'status': 'Active'},
        {'allocationId': 'A2', 'employeeId': 'EMP-001', 'status': 'Returned'},
        {'allocationId': 'A3', 'employeeId': 'EMP-001', 'status': 'Return Pending'},
        {'allocationId': 'A9', 'employeeId': 'EMP-009', 'status': 'Active'},
      ],
      [
        {'returnId': 'R1', 'allocationId': 'A2', 'employeeId': 'EMP-001', 'verificationStatus': 'Verified'},
        {'returnId': 'R2', 'allocationId': 'A3', 'employeeId': 'EMP-001', 'verificationStatus': 'Pending Verification'},
      ],
      [
        {
          'damageId': 'D1',
          'employeeId': 'EMP-001',
          'approvalStatus': 'Approved',
          'recoveryStatus': 'Partially Recovered',
          'remainingBalance': 1500,
          'amountRecovered': 500,
        },
        {'damageId': 'D2', 'employeeId': 'EMP-001', 'approvalStatus': 'Pending', 'remainingBalance': 900},
        {
          'damageId': 'D3',
          'employeeId': 'EMP-001',
          'approvalStatus': 'Approved',
          'recoveryStatus': 'Waived',
          'remainingBalance': 700,
        },
      ],
    );
    expect(c.current.length, 1);
    expect(c.previous.length, 2);
    expect(c.pendingReturns.length, 1);
    expect(c.returned.length, 1);
    expect(c.damaged.length, 3);
    expect(c.fines.length, 2);
    expect(c.pendingRecovery, 1500);
    expect(c.completedRecoveries, 1);
    expect(c.isCleared, isFalse);
    // Verified returns first, then allocations without one.
    expect(c.previousRows.map((r) => str(r, const ['returnId', 'allocationId'])), ['R1', 'A3']);
    expect(c.fineOf({'damageId': 'D2'}), isNull);
    expect(AssetClearance('EMP-002', const [], const [], const []).isCleared, isTrue);
  });

  testWidgets('the list shows the KPI cards and one card per employee', (tester) async {
    await _pump(tester, const EmployeesScreen());
    expect(find.text('Total Employees'), findsOneWidget);
    expect(find.text('Probation / On Leave'), findsOneWidget);
    expect(find.text('Arun Kumar'), findsOneWidget);
    expect(find.text('EMP-003'), findsOneWidget);
    expect(find.text('Add Employee'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'divya');
    await tester.pump();
    expect(find.text('Arun Kumar'), findsNothing);
    expect(find.text('Divya R'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the add form shows Web sections, PF/ESI/Incentives, Completion %, and Copy from Personal', (
    tester,
  ) async {
    final repo = _FakeHrRepository();
    await _pump(
      tester,
      const EmployeeFormScreen(
        interviewPrefill: {
          'fromInterview': true,
          'interviewId': 'i1',
          'candidate': {'firstName': 'Kavin', 'lastName': 'M', 'appliedFor': 'Accounts', 'experienceYears': 1},
        },
      ),
      repo: repo,
    );
    expect(find.text('Add Employee'), findsWidgets);
    expect(find.text('Form Completion'), findsOneWidget);
    expect(find.text('EMP-004'), findsOneWidget);
    expect(find.text('Kavin'), findsOneWidget);
    expect(find.text('Profile Photo *'), findsOneWidget);
    expect(find.text('Last Name'), findsOneWidget);
    expect(find.text('Blood Group *'), findsOneWidget);
    expect(find.text('Marital Status *'), findsOneWidget);
    expect(find.text('Employee Source *'), findsOneWidget);
    expect(find.text('3. Salary Information'), findsOneWidget);
    expect(find.text('Provident Fund (PF) *'), findsOneWidget);
    expect(find.text('Employee State Insurance (ESI) *'), findsOneWidget);
    expect(find.text('Incentives *'), findsOneWidget);
    expect(find.text('Attendance Shift *'), findsOneWidget);
    expect(find.text('Reporting Manager'), findsNothing);
    expect(find.text('Add Previous Employment'), findsOneWidget);
    expect(find.text('Copy from Personal Account'), findsOneWidget);
    expect(find.text('8. Other Documents'), findsOneWidget);

    await tester.tap(find.text('Save Employee'));
    await tester.pump();
    expect(find.text('Please complete all required highlighted fields.'), findsOneWidget);
    expect(find.text('Please upload a profile photo.'), findsOneWidget);
    expect(find.text('Select gender'), findsWidgets);
    expect(find.text('Please select blood group'), findsOneWidget);
    expect(find.text('Please enter alternate mobile number'), findsOneWidget);
    expect(find.text('Please select marital status'), findsOneWidget);
    expect(find.text('Please select employee source'), findsOneWidget);
    expect(find.text('Please select incentive template'), findsOneWidget);
    expect(find.text('Please upload resume'), findsOneWidget);
    expect(find.text('Please upload offer letter'), findsOneWidget);
    expect(repo.created, isEmpty);

    // Copy from Personal Account warns when empty, then copies when entered.
    await tester.tap(find.text('Copy from Personal Account'));
    await tester.pump();
    expect(find.text('Please enter Personal Account details first.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Account Holder Name *').first, 'Kavin M');
    await tester.tap(find.text('Copy from Personal Account'));
    await tester.pump();
    expect(find.text('Copied Personal Account details to Salary Account.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the edit form loads the stored employee', (tester) async {
    await _pump(tester, const EmployeeFormScreen(employeeId: 'e1'));
    expect(find.text('Edit Employee — Arun Kumar'), findsOneWidget);
    expect(find.text('Update Employee'), findsOneWidget);
    expect(find.text('3.6 LPA'), findsOneWidget);
    expect(find.text('ACME'), findsOneWidget);
    expect(find.text('Person Name *'), findsOneWidget);
    expect(find.text('aadhaar.pdf'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the detail page shows the tabs and personal information', (tester) async {
    await _pump(tester, const EmployeeDetailScreen(employeeId: 'e1'));
    expect(find.text('Personal & Address'), findsOneWidget);
    expect(find.text('Personal Information'), findsOneWidget);
    expect(find.text('12 May 1994'), findsOneWidget);
    expect(find.text('India — 600001'), findsOneWidget);
    await tester.ensureVisible(find.text('Employment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Employment'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chennai • Anna Salai (300m radius)'), findsOneWidget);
    expect(find.textContaining('09:30 AM – 06:30 PM • Break 60 mins'), findsOneWidget);
    await tester.ensureVisible(find.text('Assets'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Assets'));
    await tester.pumpAndSettle();
    expect(find.text('Asset Clearance: Pending Clearance'), findsOneWidget);
    await tester.ensureVisible(find.text('Salary & Incentives'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salary & Incentives'));
    await tester.pumpAndSettle();
    expect(find.text('Salary Details'), findsOneWidget);
    expect(find.text('Incentive Collection & Targets'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Employees list opens Salary Bank Details Reminder and Period Target', (tester) async {
    await _pump(tester, const EmployeesScreen());
    expect(missingSalaryBankFields(Employee(_rows.first)), [
      'Account holder name',
      'Bank name',
      'Account number',
      'IFSC code',
    ]);

    await tester.tap(find.byTooltip('Salary Bank Details Reminder'));
    await tester.pumpAndSettle();
    expect(find.text('Salary Bank Details Reminder'), findsOneWidget);
    expect(find.text('Disable Reminder'), findsOneWidget);
    expect(find.textContaining('3 current employee(s) need salary bank details'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Actions for Arun Kumar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Period Target'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Period Target — Arun Kumar (EMP-001)'), findsOneWidget);
    expect(find.text("No incentive template linked to this employee's salary structure"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('dueSalaryBankEmployees evaluates daysAfterJoining, time and notified keys', () {
    final now = DateTime(2026, 2, 1, 10, 0);
    const scheduleEnabled = SalaryBankReminderSchedule(enabled: true, daysAfterJoining: 7, time: '09:00');
    final due = dueSalaryBankEmployees(_employees, scheduleEnabled, now);
    // e1 joined 2026-01-15 -> 17 days ago (>= 7) and missing salary bank fields.
    expect(due.map((d) => d.employee.employeeId), contains('EMP-001'));

    // Before scheduled time -> empty.
    expect(dueSalaryBankEmployees(_employees, scheduleEnabled, DateTime(2026, 2, 1, 8, 30)), isEmpty);

    // Already notified key -> excluded.
    final already = SalaryBankReminderSchedule(
      enabled: true,
      daysAfterJoining: 7,
      time: '09:00',
      notifiedEmployeeKeys: [due.first.notificationKey],
    );
    expect(dueSalaryBankEmployees(_employees, already, now), isEmpty);
  });

  testWidgets('Employees Reminder button saves schedule and shows due Salary Account Completion Reminder', (
    tester,
  ) async {
    await _pump(tester, const EmployeesScreen());
    await const SalaryBankReminderSchedule(enabled: false, daysAfterJoining: 1, time: '00:00').save();
    expect(find.text('Reminder'), findsOneWidget);

    await tester.tap(find.text('Reminder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save Reminder'));
    await tester.pumpAndSettle();

    expect(find.text('Salary Account Completion Reminder'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final (name, screen) in [
    ('employees list', const EmployeesScreen() as Widget),
    ('add form', const EmployeeFormScreen()),
    ('edit form', const EmployeeFormScreen(employeeId: 'e1')),
    ('detail page', const EmployeeDetailScreen(employeeId: 'e1')),
  ]) {
    testWidgets('$name fits a 320 dp phone', (tester) async {
      await _pump(tester, screen, width: 320 * 2.6);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Every detail tab lays out too.
      if (screen is EmployeeDetailScreen) {
        final controller = DefaultTabController.of(tester.element(find.byType(TabBarView)));
        for (var i = 1; i < controller.length; i++) {
          controller.animateTo(i);
          // Image placeholders spin while the test HTTP client fails, so no settle.
          await tester.pump(const Duration(milliseconds: 600));
          expect(tester.takeException(), isNull);
        }
      }
    });
  }
}
