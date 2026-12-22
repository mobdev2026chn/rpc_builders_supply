import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/features/staff/hr/face/face_api.dart';
import 'package:rpc_builders_supply/features/staff/hr/face/face_attendance_screen.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_repository.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

// Face Attendance screens: My Face for every employee; Selfie Log and
// Registered Faces (with reset) for HR, on the face API's responses.

/// Answers the face API's GETs and records every call.
class _FaceApi extends ApiClient {
  _FaceApi({required this.status});

  final Map<String, dynamic> status;
  final gets = <String, Map<String, dynamic>?>{};
  final deletes = <String>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    gets[path] = query;
    return switch (path) {
      '/attendance/face/status' => {'success': true, ...status},
      '/attendance/face/logs' => {
        'success': true,
        'data': [
          {
            '_id': 'l1',
            'employeeId': 'EMP-002',
            'employeeName': 'Divya Raman',
            'action': 'punch-in',
            'date': '2026-12-22',
            'selfieUrl': '',
            'distance': 0.38,
            'usedAt': '2026-12-22T03:45:00.000Z',
          },
          {
            '_id': 'l2',
            'employeeId': 'EMP-003',
            'employeeName': 'Karthik S',
            'action': 'break-start',
            'date': '2026-12-22',
            'selfieUrl': '',
            'distance': 0.41,
            'usedAt': '2026-12-22T07:10:00.000Z',
          },
        ],
      },
      '/attendance/face/enrollments' => {
        'success': true,
        'data': [
          {
            'employee': '665f00000000000000000002',
            'employeeId': 'EMP-002',
            'employeeName': 'Divya Raman',
            'enrollImageUrl': '',
            'enrolledAt': '2026-12-20T04:00:00.000Z',
            'samples': 1,
          },
        ],
      },
      _ => throw ApiException('Not found', statusCode: 404),
    };
  }

  @override
  Future<dynamic> delete(String path, {Object? body}) async {
    deletes.add(path);
    return {'success': true, 'message': 'Face registration cleared'};
  }
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<void> _pump(WidgetTester tester, _FaceApi api) async {
  tester.view.physicalSize = const Size(1080, 4000);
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
        Provider<HrRepository>.value(value: HrRepository(api)),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: const FaceAttendanceScreen()),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('face API models', () {
    test('status carries the registration and whether HR tools show', () {
      final s = FaceStatus({
        'enrolled': true,
        'samples': 2,
        'enrolledAt': '2026-12-20T04:00:00.000Z',
        'enrollImageUrl': 'https://x/face.jpg',
        'allowSelfie': true,
        'allowGeolocation': false,
        'canManageFaces': true,
      });
      expect(s.enrolled, isTrue);
      expect(s.samples, 2);
      expect(s.enrolledAt, DateTime.utc(2026, 12, 20, 4).toLocal());
      expect(s.enrollImageUrl, 'https://x/face.jpg');
      expect(s.canManageFaces, isTrue);
      expect(FaceStatus(const {}).canManageFaces, isFalse);
      expect(FaceStatus(const {}).samples, 0);
    });

    test('selfie log rows: labels, search and match score', () {
      final log = FaceLog({
        'employeeId': 'EMP-002',
        'employeeName': 'Divya Raman',
        'action': 'break-end',
        'distance': 0.38,
        'usedAt': '2026-12-22T03:45:00.000Z',
      });
      expect(faceActionLabel(log.action), 'Break End');
      expect(faceActionLabel(FaceAction.punchIn), 'Punch In');
      expect(faceActionLabel(FaceAction.punchOut), 'Punch Out');
      expect(faceActionLabel(FaceAction.breakStart), 'Break Start');
      expect(log.distance, 0.38);
      expect(log.at, DateTime.utc(2026, 12, 22, 3, 45).toLocal());
      expect(log.matches(''), isTrue);
      expect(log.matches('divya'), isTrue);
      expect(log.matches('emp-002'), isTrue);
      expect(log.matches('break end'), isTrue);
      expect(log.matches('punch'), isFalse);
      // Distance 0 is 100 %, the 0.50 match limit 50 %.
      expect(faceMatchPercent(0), 100);
      expect(faceMatchPercent(0.38), 62);
      expect(faceMatchPercent(0.5), 50);
      expect(faceMatchPercent(1.4), 0);
    });

    test('registered faces reset by employee code, else the record id', () {
      expect(FaceEnrollment({'employeeId': 'EMP-002', 'employee': 'abc'}).resetKey, 'EMP-002');
      expect(FaceEnrollment({'employee': 'abc'}).resetKey, 'abc');
      final row = FaceEnrollment({'employeeId': 'EMP-002', 'employeeName': 'Divya Raman', 'samples': 1});
      expect(row.matches('raman'), isTrue);
      expect(row.matches('EMP-0'), isTrue);
      expect(row.matches('karthik'), isFalse);
    });

    test('calls: log dates, encoded reset path', () async {
      final api = _FaceApi(status: const {});
      final repo = HrRepository(api);
      await repo.faceLogs(from: '2026-12-01', to: '2026-12-22');
      expect(api.gets['/attendance/face/logs'], {'fromDate': '2026-12-01', 'toDate': '2026-12-22'});
      await repo.resetFace('EMP 7/A');
      expect(api.deletes, ['/attendance/face/enroll/EMP%207%2FA']);
    });
  });

  testWidgets('an employee sees only My Face, with Register Face before registering', (tester) async {
    final api = _FaceApi(status: {'enrolled': false, 'allowSelfie': false, 'allowGeolocation': true});
    await _pump(tester, api);

    expect(find.text('Face Attendance'), findsOneWidget);
    expect(find.byType(TabBar), findsNothing);
    expect(find.text('Not registered'), findsOneWidget);
    expect(find.text('Register Face'), findsOneWidget);
    // The shift's switch is off; the selfie is still asked while it is forced on.
    expect(find.text(forceSelfieTemporarily ? 'Required for punches and breaks' : 'Not required'), findsOneWidget);
    expect(find.text('On (branch geofence)'), findsOneWidget);
    expect(
      find.textContaining("Your shift doesn't ask for a selfie"),
      forceSelfieTemporarily ? findsNothing : findsOneWidget,
    );
    // HR lists are not fetched.
    expect(api.gets.keys, ['/attendance/face/status']);
  });

  testWidgets('a registered employee has no Register button', (tester) async {
    final api = _FaceApi(
      status: {
        'enrolled': true,
        'samples': 1,
        'enrolledAt': '2026-12-20T04:00:00.000Z',
        'allowSelfie': true,
        'allowGeolocation': false,
      },
    );
    await _pump(tester, api);

    expect(find.text('Registered'), findsOneWidget);
    expect(find.text('Register Face'), findsNothing);
    expect(find.text('Required for punches and breaks'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
    expect(find.textContaining('ask HR to reset'), findsOneWidget);
  });

  testWidgets('HR gets the Selfie Log and Registered Faces, and can reset a face', (tester) async {
    final api = _FaceApi(status: {'enrolled': true, 'allowSelfie': true, 'canManageFaces': true});
    await _pump(tester, api);

    expect(find.text('My Face'), findsOneWidget);
    expect(find.text('Selfie Log'), findsOneWidget);
    expect(find.text('Registered Faces'), findsOneWidget);

    await tester.tap(find.text('Selfie Log'));
    await tester.pumpAndSettle();
    expect(find.text('Divya Raman'), findsOneWidget);
    expect(find.text('Karthik S'), findsOneWidget);
    expect(find.text('Punch In'), findsOneWidget);
    expect(find.text('Break Start'), findsOneWidget);
    expect(find.text('Face match 62%'), findsOneWidget);
    // Today's selfies by default.
    final today = DateTime.now();
    final key = '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    expect(api.gets['/attendance/face/logs'], {'fromDate': key, 'toDate': key});

    await tester.enterText(find.byType(TextField).first, 'karthik');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Divya Raman'), findsNothing);
    expect(find.text('Karthik S'), findsOneWidget);

    // The tab bar scrolls at phone width.
    await tester.ensureVisible(find.text('Registered Faces'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Registered Faces'));
    await tester.pumpAndSettle();
    expect(find.text('Divya Raman'), findsOneWidget);
    await tester.tap(find.byTooltip('Reset face'));
    await tester.pumpAndSettle();
    expect(find.text('Reset Face Registration'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Reset'));
    await tester.pumpAndSettle();
    expect(api.deletes, ['/attendance/face/enroll/EMP-002']);
    expect(find.textContaining('Face registration cleared for Divya Raman (EMP-002)'), findsOneWidget);
  });
}
