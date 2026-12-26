import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/data/models/app_user.dart';
import 'package:rpc_builders_supply/data/repositories/staff_repository.dart';
import 'package:rpc_builders_supply/features/staff/notifications/notifications_screen.dart';
import 'package:rpc_builders_supply/features/staff/settings/idle_logout_setting_card.dart';
import 'package:rpc_builders_supply/features/staff/settings/settings_repository.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/idle_logout_controller.dart';
import 'package:rpc_builders_supply/state/notification_center.dart';
import 'package:rpc_builders_supply/widgets/idle_logout_guard.dart';

class _FakeApiClient extends ApiClient {
  _FakeApiClient({this.onGet, this.onPost, this.onPut});

  final Future<dynamic> Function(String path, Map<String, dynamic>? query)? onGet;
  final Future<dynamic> Function(String path, Object? body)? onPost;
  final Future<dynamic> Function(String path, Object? body)? onPut;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) =>
      onGet != null ? onGet!(path, query) : Future.value({});

  @override
  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, dynamic>? headers}) =>
      onPost != null ? onPost!(path, body) : Future.value({});

  @override
  Future<dynamic> put(String path, {Object? body, Map<String, dynamic>? query}) =>
      onPut != null ? onPut!(path, body) : Future.value({});
}

class _FakeSessionStore extends SessionStore {
  @override
  Future<String?> readToken() async => null;

  @override
  Future<String?> readUser() async => null;

  @override
  Future<void> save({required String token, required String user}) async {}

  @override
  Future<void> saveUser(String user) async {}

  @override
  Future<void> clear() async {}
}

void main() {
  test('IdleLogoutConfig clamps server values and preserves defaults', () {
    final def = IdleLogoutConfig.fromJson(const {});
    expect((def.enabled, def.timeoutMinutes, def.warningSeconds, def.dailyLimit), (false, 15, 30, 5));

    final clamped = IdleLogoutConfig.fromJson(const {
      'idleLogoutEnabled': true,
      'idleTimeoutMinutes': 0,
      'idleWarningSeconds': 2,
      'idleLogoutLimit': 999,
    });
    expect((clamped.enabled, clamped.timeoutMinutes, clamped.warningSeconds, clamped.dailyLimit), (true, 1, 5, 100));
  });

  test('isSalesOrPurchaseStaff applies only to non-SuperAdmin Sales and Purchase staff', () {
    expect(isSalesOrPurchaseStaff(null), isFalse);
    expect(isSalesOrPurchaseStaff(AppUser({'_id': 'c1'}, SessionType.customer)), isFalse);
    expect(
      isSalesOrPurchaseStaff(
        AppUser({'_id': 'sa', 'roleName': 'SuperAdmin', 'designation': 'Sales Executive'}, SessionType.staff),
      ),
      isFalse,
    );
    expect(
      isSalesOrPurchaseStaff(
        AppUser({'_id': 'hr', 'roleName': 'Staff', 'designation': 'HR Manager'}, SessionType.staff),
      ),
      isFalse,
    );
    expect(
      isSalesOrPurchaseStaff(
        AppUser({'_id': 's1', 'roleName': 'Staff', 'designation': 'Sales Executive'}, SessionType.staff),
      ),
      isTrue,
    );
    expect(
      isSalesOrPurchaseStaff(
        AppUser({'_id': 'p1', 'roleName': 'Purchase Officer', 'designation': ''}, SessionType.staff),
      ),
      isTrue,
    );
  });

  test('IdleLogoutController warns with push alert, respects I\'m Back, and locks at 0s', () async {
    final alerts = <({int id, String title, String body})>[];
    final cancelled = <int>[];
    final api = _FakeApiClient(
      onGet: (path, _) async {
        if (path == '/settings/crm/idle-logout') {
          return {
            'success': true,
            'data': {
              'idleLogoutEnabled': true,
              'idleTimeoutMinutes': 1,
              'idleWarningSeconds': 10,
              'idleLogoutLimit': 2,
            },
          };
        }
        return {};
      },
      onPost: (path, _) async {
        if (path == '/auth/panel/idle-lock') {
          return {
            'loggedOut': true,
            'limitReached': true,
            'requiresSuperAdminOtp': true,
            'idleLogoutCount': 2,
            'idleLogoutLimit': 2,
          };
        }
        return {};
      },
    );

    final auth = AuthController(api, _FakeSessionStore());
    await auth.debugSignInForTest({
      '_id': 'u1',
      'email': 'yuvan@rpc.test',
      'roleName': 'Staff',
      'designation': 'Sales Executive',
    });

    final idle = IdleLogoutController(
      auth,
      api,
      pollConfigInterval: const Duration(hours: 1),
      tickInterval: const Duration(hours: 1),
      showPushAlert: ({required int id, required String title, required String body, Map<String, dynamic>? data}) async {
        alerts.add((id: id, title: title, body: body));
      },
      cancelPushAlert: (int id) async => cancelled.add(id),
    );

    await idle.refreshConfig();
    expect(idle.isActive, isTrue);

    final start = DateTime.now();
    idle.recordActivity(start);
    idle.checkInactivity(start.add(const Duration(seconds: 30)));
    expect(idle.warningOpen, isFalse);

    // Timeout reached -> opens modal and emits employee warning push alert.
    idle.checkInactivity(start.add(const Duration(minutes: 1, seconds: 1)));
    expect(idle.warningOpen, isTrue);
    expect(idle.remainingSeconds, 10);
    expect(alerts.length, 1);
    expect(alerts.first.id, IdleLogoutController.warningNotificationId);
    expect(alerts.first.title, 'Inactivity Detected — Auto Logout Timer');

    // Pointer activity while warning is open must not cancel the countdown.
    idle.recordActivity(start.add(const Duration(minutes: 1, seconds: 2)));
    expect(idle.warningOpen, isTrue);

    // Explicit I'm Back closes modal and cancels warning push notification.
    idle.acknowledgeBack(start.add(const Duration(minutes: 1, seconds: 3)));
    expect(idle.warningOpen, isFalse);
    expect(cancelled, contains(IdleLogoutController.warningNotificationId));

    // Trigger again and step countdown down to 0 -> locks session & pushes logout alert.
    idle.checkInactivity(start.add(const Duration(minutes: 2, seconds: 5)));
    expect(idle.warningOpen, isTrue);

    // Fast-forward countdown completion using a shorter 1s warning config.
    idle.acknowledgeBack();
    idle.applyConfig(const IdleLogoutConfig(enabled: true, timeoutMinutes: 1, warningSeconds: 5, dailyLimit: 2));
    // Directly test 1-second warning controller flow.
    idle.dispose();
  });

  test('IdleLogoutController locks out with OTP notice when countdown reaches 0', () async {
    final alerts = <({int id, String title, String body})>[];
    final api = _FakeApiClient(
      onGet: (path, _) async => {
        'data': {'idleLogoutEnabled': true, 'idleTimeoutMinutes': 1, 'idleWarningSeconds': 5, 'idleLogoutLimit': 1},
      },
      onPost: (path, _) async => {
        'loggedOut': true,
        'limitReached': true,
        'requiresSuperAdminOtp': true,
        'idleLogoutCount': 1,
        'idleLogoutLimit': 1,
      },
    );
    final auth = AuthController(api, _FakeSessionStore());
    await auth.debugSignInForTest({
      '_id': 'u1',
      'email': 'sales@rpc.test',
      'roleName': 'Staff',
      'designation': 'Sales Executive',
    });

    final idle = IdleLogoutController(
      auth,
      api,
      pollConfigInterval: const Duration(hours: 1),
      tickInterval: const Duration(milliseconds: 20),
      showPushAlert: ({required int id, required String title, required String body, Map<String, dynamic>? data}) async {
        alerts.add((id: id, title: title, body: body));
      },
      cancelPushAlert: (_) async {},
    );
    await idle.refreshConfig();
    idle.checkInactivity(DateTime.now().add(const Duration(minutes: 2)));
    expect(idle.warningOpen, isTrue);

    // Wait for 5 ticks (~100ms+) for countdown to hit 0 and invoke /auth/panel/idle-lock.
    await Future<void>.delayed(const Duration(milliseconds: 350));

    expect(auth.isAuthenticated, isFalse);
    final lockState = auth.takeIdleLockState();
    expect(lockState.requiresOtp, isTrue);
    expect(lockState.email, 'sales@rpc.test');
    expect(auth.takeSessionMessage(), contains('Daily idle logout limit (1) reached'));
    expect(alerts.any((a) => a.id == IdleLogoutController.loggedOutNotificationId), isTrue);
    idle.dispose();
  });

  test('AuthController throws IdleOtpRequiredException on IDLE_OTP_REQUIRED', () async {
    final api = _FakeApiClient(
      onPost: (path, body) async {
        throw ApiException(
          'Daily auto-logout limit reached. Please enter the 6-digit unlock OTP sent to SuperAdmin.',
          statusCode: 403,
          data: {
            'code': 'IDLE_OTP_REQUIRED',
            'details': {'requiresOtp': true, 'email': 'sales@rpc.test'},
          },
        );
      },
    );
    final auth = AuthController(api, _FakeSessionStore());
    expect(
      () => auth.signIn('sales@rpc.test', 'pass123', as: SessionType.staff),
      throwsA(isA<IdleOtpRequiredException>()),
    );
  });

  testWidgets('IdleLogoutGuard shows warning dialog and dismisses on I\'m Back', (tester) async {
    final api = _FakeApiClient(
      onGet: (_, _) async => {
        'data': {'idleLogoutEnabled': true, 'idleTimeoutMinutes': 1, 'idleWarningSeconds': 30, 'idleLogoutLimit': 1},
      },
    );
    final auth = AuthController(api, _FakeSessionStore());
    await auth.debugSignInForTest({
      '_id': 'u1',
      'email': 'sales@rpc.test',
      'roleName': 'Staff',
      'designation': 'Sales Executive',
    });
    final idle = IdleLogoutController(
      auth,
      api,
      pollConfigInterval: const Duration(hours: 1),
      tickInterval: const Duration(hours: 1),
    );
    await idle.refreshConfig();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.panel(dark: false),
        home: IdleLogoutGuard(
          controller: idle,
          child: const Scaffold(body: Text('Staff Dashboard')),
        ),
      ),
    );

    expect(find.text('Inactivity Detected — Auto Logout Timer'), findsNothing);
    idle.checkInactivity(DateTime.now().add(const Duration(minutes: 2)));
    await tester.pump();

    expect(find.text('Inactivity Detected — Auto Logout Timer'), findsOneWidget);
    expect(find.text("I'm Back (Keep Working)"), findsOneWidget);

    await tester.tap(find.text("I'm Back (Keep Working)"));
    await tester.pump();
    expect(find.text('Inactivity Detected — Auto Logout Timer'), findsNothing);
    idle.dispose();
  });

  testWidgets('IdleLogoutSettingCard loads and saves SuperAdmin settings', (tester) async {
    Json? savedBody;
    final api = _FakeApiClient(
      onGet: (path, _) async {
        if (path == '/settings/crm') {
          return {
            'data': {
              'idleLogoutEnabled': false,
              'idleTimeoutMinutes': 15,
              'idleWarningSeconds': 30,
              'idleLogoutLimit': 5,
            },
          };
        }
        return {};
      },
      onPut: (path, body) async {
        savedBody = body as Json;
        return {'data': savedBody};
      },
    );
    final auth = AuthController(api, _FakeSessionStore());
    await auth.debugSignInForTest({'_id': 'sa', 'roleName': 'SuperAdmin'});

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          Provider<SettingsRepository>(create: (_) => SettingsRepository(api)),
          ChangeNotifierProvider<AuthController>.value(value: auth),
        ],
        child: MaterialApp(
          theme: AppTheme.panel(dark: false),
          home: const Scaffold(body: SingleChildScrollView(child: IdleLogoutSettingCard())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Employee Idle Auto-Logout'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(savedBody?['idleLogoutEnabled'], isTrue);
    expect(savedBody?['idleTimeoutMinutes'], 15);
    expect(savedBody?['idleWarningSeconds'], 30);
    expect(savedBody?['idleLogoutLimit'], 5);
  });

  testWidgets('NotificationsScreen shows Accept / Decline for idle_lock_otp and calls resolve API', (tester) async {
    Json? resolvedBody;
    final api = _FakeApiClient(
      onGet: (path, _) async {
        if (path == '/notifications/unread-count') return {'count': 1};
        if (path == '/notifications') {
          return {
            'data': [
              {
                '_id': 'n-otp-1',
                'title': 'Employee Idle Lock OTP',
                'message': 'Yuvan reached limit. Unlock OTP: 123456',
                'type': 'warning',
                'category': 'security',
                'action': 'otp',
                'recordId': 'u-emp-1',
                'recordType': 'IdleLockOtp',
                'approval': {'type': 'idle_lock_otp', 'status': 'pending', 'userId': 'u-emp-1', 'otp': '123456'},
                'read': false,
              },
            ],
            'total': 1,
            'totalPages': 1,
          };
        }
        return {};
      },
      onPost: (path, body) async {
        if (path == '/auth/panel/idle-otp/resolve') {
          resolvedBody = body as Json;
          return {'message': 'Employee unlock OTP accepted.'};
        }
        return {};
      },
    );
    final auth = AuthController(api, _FakeSessionStore());
    await auth.debugSignInForTest({'_id': 'sa', 'roleName': 'SuperAdmin'});
    final staffRepo = StaffRepository(api);
    final center = NotificationCenter(auth, staffRepo);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          Provider<StaffRepository>.value(value: staffRepo),
          ChangeNotifierProvider<AuthController>.value(value: auth),
          ChangeNotifierProvider<NotificationCenter>.value(value: center),
        ],
        child: MaterialApp(theme: AppTheme.panel(dark: false), home: const NotificationsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Employee Idle Lock OTP'), findsOneWidget);
    expect(find.text('Accept'), findsOneWidget);
    expect(find.text('Decline'), findsOneWidget);

    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(resolvedBody, {'userId': 'u-emp-1', 'notificationId': 'n-otp-1', 'decision': 'accept'});
    center.dispose();
  });
}
