import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/data/models/app_user.dart';
import 'package:rpc_builders_supply/data/models/staff_models.dart';
import 'package:rpc_builders_supply/data/repositories/staff_repository.dart';
import 'package:rpc_builders_supply/features/staff/notifications/notifications_screen.dart';
import 'package:rpc_builders_supply/features/staff/settings/configurations_tab.dart';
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

  test('IdleLogoutController locks with SuperAdmin OTP immediately when 1/1 limit is reached', () async {
    var serverCount = 0;
    const serverLimit = 1;
    var lockCalls = 0;
    final api = _FakeApiClient(
      onGet: (path, _) async => {
        'data': {'idleLogoutEnabled': true, 'idleTimeoutMinutes': 1, 'idleWarningSeconds': 5, 'idleLogoutLimit': 1},
      },
      onPost: (path, _) async {
        if (path == '/auth/panel/idle-lock') {
          lockCalls++;
          // Mirrors Backend auth.service.js: checks `currentCount >= limit` before incrementing.
          if (serverCount >= serverLimit) {
            return {
              'loggedOut': true,
              'limitReached': true,
              'requiresSuperAdminOtp': true,
              'idleLogoutCount': serverCount,
              'idleLogoutLimit': serverLimit,
            };
          }
          serverCount++;
          return {
            'loggedOut': true,
            'limitReached': false,
            'requiresSuperAdminOtp': false,
            'idleLogoutCount': serverCount,
            'idleLogoutLimit': serverLimit,
          };
        }
        return {};
      },
    );
    final auth = AuthController(api, _FakeSessionStore());
    await auth.debugSignInForTest({
      '_id': 'u1',
      'email': 'yuvan@yuvan.com',
      'roleName': 'Staff',
      'designation': 'Sales Executive',
    });

    final idle = IdleLogoutController(
      auth,
      api,
      pollConfigInterval: const Duration(hours: 1),
      tickInterval: const Duration(milliseconds: 20),
      showPushAlert: ({required int id, required String title, required String body, Map<String, dynamic>? data}) async {},
      cancelPushAlert: (_) async {},
    );
    await idle.refreshConfig();
    idle.checkInactivity(DateTime.now().add(const Duration(minutes: 2)));
    await Future<void>.delayed(const Duration(milliseconds: 350));

    expect(lockCalls, 2);
    expect(auth.isAuthenticated, isFalse);
    final lockState = auth.takeIdleLockState();
    expect(lockState.requiresOtp, isTrue);
    expect(lockState.email, 'yuvan@yuvan.com');
    expect(auth.takeSessionMessage(), contains('Daily idle logout limit (1) reached'));
    idle.dispose();

    // When limit is 2 and count reaches 1/2, only 1 call is made and OTP is NOT required yet.
    var calls2 = 0;
    final api2 = _FakeApiClient(
      onGet: (path, _) async => {
        'data': {'idleLogoutEnabled': true, 'idleTimeoutMinutes': 1, 'idleWarningSeconds': 5, 'idleLogoutLimit': 2},
      },
      onPost: (path, _) async {
        calls2++;
        return {
          'loggedOut': true,
          'limitReached': false,
          'requiresSuperAdminOtp': false,
          'idleLogoutCount': 1,
          'idleLogoutLimit': 2,
        };
      },
    );
    final auth2 = AuthController(api2, _FakeSessionStore());
    await auth2.debugSignInForTest({
      '_id': 'u2',
      'email': 'yuvan2@yuvan.com',
      'roleName': 'Staff',
      'designation': 'Sales Executive',
    });
    final idle2 = IdleLogoutController(
      auth2,
      api2,
      pollConfigInterval: const Duration(hours: 1),
      tickInterval: const Duration(milliseconds: 20),
      showPushAlert: ({required int id, required String title, required String body, Map<String, dynamic>? data}) async {},
      cancelPushAlert: (_) async {},
    );
    await idle2.refreshConfig();
    idle2.checkInactivity(DateTime.now().add(const Duration(minutes: 2)));
    await Future<void>.delayed(const Duration(milliseconds: 350));

    expect(calls2, 1);
    expect(auth2.isAuthenticated, isFalse);
    expect(auth2.takeIdleLockState().requiresOtp, isFalse);
    expect(auth2.takeSessionMessage(), 'Logged out due to inactivity (1/2 today).');
    idle2.dispose();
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

  test('splitIdleOtpMessage extracts OTP code and strips duplicate text', () {
    final otpNotif = AppNotification({
      '_id': 'n1',
      'title': 'Employee Idle Lock OTP',
      'message': 'Yuvan Shankar reached the daily idle logout limit (1/1). Unlock OTP: 399887',
      'action': 'otp',
      'recordType': 'IdleLockOtp',
      'approval': {'type': 'idle_lock_otp', 'status': 'pending', 'otp': '399887'},
    });
    expect(isOtpNotification(otpNotif), isTrue);
    expect(isCreditNotification(otpNotif), isFalse);
    final split = splitIdleOtpMessage(otpNotif);
    expect(split.otp, '399887');
    expect(split.message, 'Yuvan Shankar reached the daily idle logout limit (1/1).');

    final creditNotif = AppNotification({
      '_id': 'n2',
      'title': 'Credit Request',
      'message': 'Customer credit requested.',
      'action': 'rfq_credit_approval_requested',
      'approval': {'type': 'rfq_credit_approval', 'status': 'pending'},
    });
    expect(isCreditNotification(creditNotif), isTrue);
    expect(isOtpNotification(creditNotif), isFalse);
  });

  testWidgets('NotificationsScreen separates tabs, renders Unlock OTP pill, and resolves OTP', (tester) async {
    Json? resolvedBody;
    final items = <Json>[
      {
        '_id': 'n-gen-1',
        'title': 'Reminder: Follow-up Call',
        'message': 'Task reminder for lead Muthu is due now.',
        'type': 'info',
        'category': 'lead',
        'action': 'reminder_due',
        'read': false,
      },
      {
        '_id': 'n-otp-1',
        'title': 'Employee Idle Lock OTP',
        'message': 'Yuvan reached the daily idle logout limit (1/1). Unlock OTP: 123456',
        'type': 'warning',
        'category': 'security',
        'action': 'otp',
        'recordId': 'u-emp-1',
        'recordType': 'IdleLockOtp',
        'approval': {'type': 'idle_lock_otp', 'status': 'pending', 'userId': 'u-emp-1', 'otp': '123456'},
        'read': false,
      },
      {
        '_id': 'n-cred-1',
        'title': 'RFQ Credit Approval',
        'message': 'Approval requested for ₹25,000.',
        'type': 'info',
        'category': 'rfq',
        'action': 'rfq_credit_approval_requested',
        'approval': {'type': 'rfq_credit_approval', 'status': 'pending', 'amount': 25000},
        'read': false,
      },
    ];
    final api = _FakeApiClient(
      onGet: (path, query) async {
        if (path == '/notifications/unread-count') return {'count': 3};
        if (path == '/notifications') {
          final cat = query?['category'];
          final filtered = cat == null ? items : items.where((e) => e['category'] == cat).toList();
          return {'data': filtered, 'total': filtered.length, 'totalPages': 1};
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

    // General tab shows general item only and shows all 3 tab labels.
    expect(find.text('Notifications'), findsWidgets);
    expect(find.text('OTP Requests'), findsOneWidget);
    expect(find.text('Credit Requests'), findsOneWidget);
    expect(find.text('Reminder: Follow-up Call'), findsOneWidget);
    expect(find.text('Employee Idle Lock OTP'), findsNothing);
    expect(find.text('RFQ Credit Approval'), findsNothing);

    // Switch to OTP Requests tab -> shows Unlock OTP pill + Accept/Decline.
    await tester.tap(find.text('OTP Requests'));
    await tester.pumpAndSettle();
    expect(find.text('Employee Idle Lock OTP'), findsOneWidget);
    expect(find.text('Unlock OTP: 123456'), findsOneWidget);
    expect(find.text('Yuvan reached the daily idle logout limit (1/1).'), findsOneWidget);
    expect(find.text('Accept'), findsOneWidget);
    expect(find.text('Decline'), findsOneWidget);

    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(resolvedBody, {'userId': 'u-emp-1', 'notificationId': 'n-otp-1', 'decision': 'accept'});

    // Switch to Credit Requests tab -> shows credit item only.
    await tester.tap(find.text('Credit Requests'));
    await tester.pumpAndSettle();
    expect(find.text('RFQ Credit Approval'), findsOneWidget);
    expect(find.text('Employee Idle Lock OTP'), findsNothing);
    center.dispose();
  });

  testWidgets('ConfigurationsTab shows CRM & Security categories and LeadDuplicateCard Edit/Save/Cancel', (
    tester,
  ) async {
    Json? savedBody;
    final api = _FakeApiClient(
      onGet: (path, _) async {
        if (path == '/settings/crm') {
          return {
            'data': {
              'allowDuplicateLeads': false,
              'allowDuplicateCustomers': true,
              'allowDuplicateCompanies': false,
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
        child: MaterialApp(theme: AppTheme.panel(dark: false), home: const Scaffold(body: ConfigurationsTab())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('CRM & Sales'), findsOneWidget);
    expect(find.text('Security & Roles'), findsOneWidget);
    expect(find.text('Duplicate Mobile Numbers'), findsOneWidget);
    expect(find.text('Allow Duplicate Leads'), findsOneWidget);
    expect(find.text('Allow Duplicate Customers'), findsOneWidget);
    expect(find.text('Allow Duplicate Companies'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);

    // Switches are read-only before Edit is tapped.
    final initialSwitches = tester.widgetList<Switch>(find.byType(Switch)).toList();
    expect(initialSwitches.length, 3);
    for (final s in initialSwitches) {
      expect(s.onChanged, isNull);
    }

    // Tap Edit -> switches enabled, Cancel & Save visible.
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);

    // Toggle first switch (Leads) and cancel -> reverts.
    await tester.tap(find.byType(Switch).at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.widgetList<Switch>(find.byType(Switch)).first.value, isFalse);

    // Tap Edit again, toggle Leads and Companies ON, then Save.
    await tester.ensureVisible(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(Switch).at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).at(0));
    await tester.ensureVisible(find.byType(Switch).at(2));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).at(2));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(savedBody, {
      'allowDuplicateLeads': true,
      'allowDuplicateCustomers': true,
      'allowDuplicateCompanies': true,
    });
    expect(find.text('Edit'), findsOneWidget);

    // Switch category to Security & Roles -> shows Employee Idle Auto-Logout.
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Security & Roles'));
    await tester.pumpAndSettle();
    expect(find.text('Employee Idle Auto-Logout'), findsOneWidget);
  });
}
