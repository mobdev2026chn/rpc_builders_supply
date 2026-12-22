import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_repository.dart';
import 'package:rpc_builders_supply/features/staff/hr/interviews/interview_form_screen.dart';
import 'package:rpc_builders_supply/features/staff/hr/interviews/interview_models.dart';
import 'package:rpc_builders_supply/features/staff/hr/interviews/interviews_screen.dart';
import 'package:rpc_builders_supply/features/staff/users/users_models.dart';
import 'package:rpc_builders_supply/features/staff/users/users_repository.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

// GET /interviews rows as services/interview.service.js `toInterview` sends them.
final _rows = <Json>[
  {
    'id': 'a1',
    'candidateId': 'INT-001',
    'firstName': 'Arun',
    'lastName': 'Prakash',
    'mobileNumber': '9876543210',
    'emailAddress': 'arun.p@example.com',
    'appliedFor': 'Sales and Purchase',
    'role': 'Sales Executive',
    'experienceYears': 2,
    'interviewDate': '2026-12-10',
    'interviewMode': 'In-Person',
    'interviewer': 'Meenakshi Sundaram',
    'status': 'Selected',
    'resume': {'name': 'arun-prakash-resume-final.pdf', 'url': 'https://cdn.test/r.pdf'},
    'convertedToStaff': false,
  },
  {
    'id': 'a2',
    'candidateId': 'INT-002',
    'firstName': 'Divya',
    'lastName': 'K',
    'mobileNumber': '9123456780',
    'emailAddress': 'divya@example.com',
    'appliedFor': 'Accounts',
    'role': 'Accountant',
    'interviewDate': '2026-12-18',
    'interviewMode': 'Online',
    'interviewer': 'Ravi',
    'status': 'Interview Started',
  },
  {
    'id': 'a3',
    'candidateId': 'INT-003',
    'firstName': 'Gokul',
    'lastName': 'R',
    'appliedFor': 'Dispatch',
    'interviewDate': '',
    'status': 'Rejected',
    'convertedToStaff': true,
    'convertedEmployeeId': 'EMP-1009',
  },
];

List<Interview> get _interviews => _rows.map(Interview.new).toList();

class _FakeHrRepository extends HrRepository {
  _FakeHrRepository() : super(ApiClient());

  final created = <Json>[];

  @override
  Future<List<Json>> interviews() async => _rows;

  @override
  Future<String> nextCandidateId() async => 'INT-004';

  @override
  Future<Json> createInterview(Json body) async {
    created.add(body);
    return {
      'success': true,
      'interview': {...body, 'id': 'new'},
    };
  }
}

class _FakeUsersRepository extends UsersRepository {
  _FakeUsersRepository() : super(ApiClient());

  @override
  Future<List<RoleRecord>> roles() async => [
    RoleRecord({'name': 'Sales Executive', 'designation': 'Sales and Purchase'}),
  ];
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<void> _pump(WidgetTester tester, Widget home, {HrRepository? repo, double width = 1080}) async {
  tester.view.physicalSize = Size(width, 6000);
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

  test('search, date range and conditions filter like Interviews.jsx', () {
    final rows = _interviews;
    expect(filterInterviews(rows).length, 3);
    // Search covers name, ID, email, mobile, applied for, role, interviewer.
    expect(filterInterviews(rows, search: 'arun pra').map((r) => r.id), ['a1']);
    expect(filterInterviews(rows, search: 'int-002').map((r) => r.id), ['a2']);
    expect(filterInterviews(rows, search: 'accountant').map((r) => r.id), ['a2']);
    expect(filterInterviews(rows, search: 'meenakshi').map((r) => r.id), ['a1']);
    // A date range drops rows without an interview date; whole days, inclusive.
    final range = DateTimeRange(start: DateTime(2026, 12, 10, 15), end: DateTime(2026, 12, 17));
    expect(filterInterviews(rows, range: range).map((r) => r.id), ['a1']);
    // Status is an exact (case-insensitive) select; text fields match contains.
    expect(filterInterviews(rows, conditions: [FilterCondition('status', 'selected')]).map((r) => r.id), ['a1']);
    expect(filterInterviews(rows, conditions: [FilterCondition('appliedFor', 'acc')]).map((r) => r.id), ['a2']);
    expect(filterInterviews(rows, conditions: [FilterCondition('firstName', 'divya k')]).map((r) => r.id), ['a2']);
    expect(filterInterviews(rows, conditions: [FilterCondition('interviewDate', '2026-12-18')]).map((r) => r.id), [
      'a2',
    ]);
    // Conditions are AND-ed; empty values are ignored.
    expect(
      filterInterviews(
        rows,
        conditions: [FilterCondition('status', 'Selected'), FilterCondition('interviewer', 'ravi')],
      ),
      isEmpty,
    );
    expect(filterInterviews(rows, conditions: [FilterCondition('status', '  ')]).length, 3);
    expect(validConditions([FilterCondition('status', ''), FilterCondition('mobileNumber', '98')]).length, 1);
  });

  test('KPIs count the filtered rows by status', () {
    final k = InterviewKpis(_interviews);
    expect([k.total, k.started, k.selected, k.rejected], [3, 1, 1, 1]);
  });

  test('designation and role options follow AddInterview.jsx', () {
    expect(interviewDesignationOptions(), [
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
    expect(interviewDesignationOptions('Trainee').last, 'Trainee');
    expect(interviewDesignationOptions('Agent').contains('Agent'), isFalse);

    final roles = <Json>[
      {'name': 'Sales Executive', 'designation': 'sales & purchase'},
      {'name': 'Inside Sales', 'designation': 'Sales and Purchase', 'isActive': false},
      {'name': 'SuperAdmin', 'designation': 'Sales and Purchase'},
      {'name': 'Accountant', 'designation': 'Accounts'},
    ];
    expect(interviewRoleOptions(roles, 'Sales and Purchase'), ['Sales Executive']);
    expect(interviewRoleOptions(roles, 'Accounts', 'Old Role'), ['Accountant', 'Old Role']);
    expect(interviewRoleOptions(roles, '', 'Old Role'), ['Old Role']);
  });

  test('annualised salary and number inputs match the web', () {
    expect(annualSalaryText(25000, 'Monthly'), '3 LPA');
    expect(annualSalaryText(30000, 'Monthly'), '3.6 LPA');
    expect(annualSalaryText(5000, 'Weekly'), '2.6 LPA');
    expect(annualSalaryText(null, 'Monthly'), '');
    expect(annualSalaryText(1000, ''), '0.12 LPA');
    expect(parseExperienceYears(''), 0);
    expect(parseExperienceYears('55'), 40);
    expect(parseExperienceYears('2.5'), 2.5);
    expect(parseSalaryAmount(''), isNull);
    expect(parseSalaryAmount('25000.456'), 25000.46);
    expect(parseSalaryAmount('18000'), 18000);
  });

  test('validation messages are the web form rules', () {
    expect(validateFirstName(' '), 'First name is required');
    expect(validateLastName(''), 'Last name is required');
    expect(validateMobile(''), 'Mobile number is required');
    expect(validateMobile('98765'), 'Enter a valid 10-digit mobile');
    expect(validateMobile('9876543210'), isNull);
    expect(validateEmail(''), 'Email is required');
    expect(validateEmail('nope'), 'Enter a valid email');
    expect(validateEmail('a@b.co'), isNull);
  });

  test('the save payload formats the date, numbers and resume meta', () {
    final body = buildInterviewPayload(
      candidateId: 'INT-004',
      firstName: 'Arun',
      lastName: 'P',
      mobileNumber: '9876543210',
      emailAddress: 'a@b.co',
      appliedFor: 'HR',
      role: 'Recruiter',
      experienceYears: '3',
      salaryType: 'Monthly',
      salaryAmount: '',
      interviewDate: DateTime(2026, 12, 5),
      interviewMode: 'Online',
      interviewer: 'Ravi',
      notes: '',
      status: 'Interview Started',
      resume: {
        'uid': 'u',
        'name': 'cv.pdf',
        'url': 'https://cdn.test/cv.pdf',
        'key': 'k',
        'mimeType': 'application/pdf',
        'size': 10,
      },
    );
    expect(body['interviewDate'], '2026-12-05');
    expect(body['experienceYears'], 3);
    expect(body.containsKey('salaryAmount'), isFalse);
    expect(body['resume'], {
      'uid': 'u',
      'name': 'cv.pdf',
      'url': 'https://cdn.test/cv.pdf',
      'key': 'k',
      'mimeType': 'application/pdf',
      'size': 10,
    });
    // A resume without an http(s) link is not kept.
    expect(resumeMeta({'name': 'cv.pdf', 'url': 'blob:local'}), isNull);
    expect(resumeTagLabel('arun-prakash-resume-final.pdf'), 'arun-prakash-res…');
    expect(resumeTagLabel('cv.pdf'), 'cv.pdf');
  });

  test('convert to staff passes the interview id only before conversion', () {
    final rows = _interviews;
    final fresh = convertToStaffExtra(rows[0]);
    expect(fresh['fromInterview'], isTrue);
    expect(fresh['interviewId'], 'a1');
    expect(fresh['candidate'], same(rows[0].raw));
    expect(convertToStaffExtra(rows[2]).containsKey('interviewId'), isFalse);
  });

  test('import maps sheet rows like handleImportFile', () {
    final mapped = mapInterviewImportRows([
      {
        'First Name': ' Arun ',
        'Last Name': 'Prakash',
        'Mobile Number': '+91 98765-43210',
        'Email Address': 'arun@x.com',
        'Designation': '',
        'Role': 'Sales Executive',
        'Experience (Yrs)': '',
        'Interview Date': '',
        'Mode': '',
        'Interviewer': '',
        'Status': 'Selected',
      },
      {'First Name': '', 'Email Address': ''},
      {'Email Address': 'only@mail.com', 'Status': 'Hired'},
    ], today: DateTime(2026, 12, 22));
    expect(mapped.length, 2);
    expect(mapped[0], {
      'firstName': 'Arun',
      'lastName': 'Prakash',
      'mobileNumber': '9876543210',
      'emailAddress': 'arun@x.com',
      'appliedFor': 'Sales and Purchase',
      'role': 'Sales Executive',
      'experienceYears': 0,
      'interviewDate': '2026-12-22',
      'interviewMode': 'In-Person',
      'interviewer': '',
      'status': 'Selected',
    });
    expect(mapped[1]['status'], 'Interview Started');
    expect(interviewTemplateRow(DateTime(2026, 1, 2))[7], '2026-01-02');
  });

  testWidgets('the list shows KPI cards and one card per candidate', (tester) async {
    await _pump(tester, const InterviewsScreen());
    await tester.pumpAndSettle();
    expect(find.text('Total Candidates'), findsOneWidget);
    expect(find.text('Arun Prakash'), findsOneWidget);
    expect(find.text('INT-002'), findsOneWidget);
    expect(find.text('Not attached'), findsNWidgets(2));
    expect(find.text('arun-prakash-res…'), findsOneWidget);
    expect(find.text('Converted'), findsOneWidget);
    expect(find.text('Ready'), findsOneWidget);
    expect(find.text('Add Candidate'), findsOneWidget);
  });

  testWidgets('the form shows the next candidate ID and the web required messages', (tester) async {
    await _pump(tester, const InterviewFormScreen());
    await tester.pumpAndSettle();
    expect(find.text('Add Candidate'), findsOneWidget);
    expect(find.text('INT-004'), findsOneWidget);
    await tester.tap(find.text('Save Candidate'));
    await tester.pumpAndSettle();
    expect(find.text('Please complete all required highlighted fields.'), findsOneWidget);
    expect(find.text('First name is required'), findsOneWidget);
    expect(find.text('Mobile number is required'), findsOneWidget);
    expect(find.text('Applied designation is required'), findsOneWidget);
    expect(find.text('Role is required'), findsOneWidget);
    expect(find.text('3 LPA'), findsNothing);
  });

  for (final (name, screen) in [
    ('interviews list', const InterviewsScreen() as Widget),
    ('candidate form', const InterviewFormScreen()),
  ]) {
    testWidgets('$name fits a 320 dp phone', (tester) async {
      await _pump(tester, screen, width: 320 * 2.6);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
