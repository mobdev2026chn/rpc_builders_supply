import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/push/push_service.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/data/models/app_user.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

/// Stands in for Firebase: [register] answers with [fid] on [onRegistered].
class _FakeMessaging implements PushMessaging {
  _FakeMessaging({this.configured = true, this.allowed = true});

  final bool configured;
  final bool allowed;
  String fid = 'fid-1';
  int permissionAsks = 0;
  int registers = 0;
  int unregisters = 0;
  Map<String, dynamic>? launchedBy;
  final registered = StreamController<String>.broadcast();
  final opened = StreamController<Map<String, dynamic>>.broadcast();
  final foreground = StreamController<ForegroundPush>.broadcast();

  @override
  Future<bool> init() async => configured;

  @override
  Future<bool> requestPermission() async {
    permissionAsks++;
    return allowed;
  }

  @override
  Future<void> register() async {
    registers++;
    scheduleMicrotask(() => registered.add(fid));
  }

  @override
  Future<void> unregister() async => unregisters++;

  final topics = <String>{};

  @override
  Future<void> subscribeToTopic(String topic) async => topics.add(topic);

  @override
  Future<void> unsubscribeFromTopic(String topic) async => topics.remove(topic);

  @override
  Stream<String> get onRegistered => registered.stream;

  @override
  Stream<Map<String, dynamic>> get onOpened => opened.stream;

  @override
  Stream<ForegroundPush> get onForeground => foreground.stream;

  @override
  Future<Map<String, dynamic>?> initialMessage() async => launchedBy;
}

/// Records the calls the push service makes to the server.
class _RecordingApi extends ApiClient {
  _RecordingApi({this.noPushEndpoint = false});

  /// Answers 404 for /push/devices, like a server without push support.
  final bool noPushEndpoint;
  final calls = <String>[];
  final bodies = <Object?>[];

  @override
  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, dynamic>? headers}) async {
    calls.add('POST $path');
    bodies.add(body);
    if (noPushEndpoint && path == '/push/devices') throw ApiException('Not found', statusCode: 404);
    return <String, dynamic>{'success': true};
  }

  @override
  Future<dynamic> delete(String path, {Object? body}) async {
    calls.add('DELETE $path');
    bodies.add(body);
    return <String, dynamic>{'success': true};
  }
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  ({_RecordingApi api, AuthController auth, _FakeMessaging fm, PushService push}) make({
    bool configured = true,
    bool allowed = true,
    bool noPushEndpoint = false,
  }) {
    final api = _RecordingApi(noPushEndpoint: noPushEndpoint);
    final auth = AuthController(api, SessionStore());
    final fm = _FakeMessaging(configured: configured, allowed: allowed);
    return (api: api, auth: auth, fm: fm, push: PushService(api, auth, messaging: fm));
  }

  test('a staff sign-in registers the phone; sign-out removes it first', () async {
    final s = make();
    await s.push.start();
    await s.auth.debugSignInForTest({'_id': 'u1', 'fullName': 'Priya', 'roleName': 'Sales Executive'});
    await _flush();
    await _flush();

    expect(s.fm.permissionAsks, 1);
    expect(s.fm.topics, {PushService.sampleTopic});
    expect(s.api.calls, ['POST /push/devices']);
    expect(s.api.bodies.single, {'fid': 'fid-1', 'platform': 'android'});

    // Later auth updates (e.g. a profile refresh) do not register again.
    await s.auth.debugSignInForTest({'_id': 'u1', 'fullName': 'Priya S', 'roleName': 'Sales Executive'});
    await _flush();
    expect(s.api.calls, ['POST /push/devices']);

    await s.auth.signOut();
    // Unregistered while still signed in, before the logout call.
    expect(s.api.calls, ['POST /push/devices', 'DELETE /push/devices', 'POST /auth/logout']);
    expect(s.api.bodies[1], {'fid': 'fid-1'});
    expect(s.fm.unregisters, 1);
    expect(s.fm.topics, isEmpty);
  });

  test('without the server endpoint it still joins the sample topic, and leaves on sign-out', () async {
    final s = make(noPushEndpoint: true);
    await s.push.start();
    await s.auth.debugSignInForTest({'_id': 'u1', 'roleName': 'Admin'});
    await _flush();
    await _flush();
    expect(s.fm.topics, {PushService.sampleTopic});

    await s.auth.signOut();
    expect(s.fm.topics, isEmpty);
    expect(s.fm.unregisters, 1);
    expect(s.api.calls.where((c) => c.startsWith('DELETE')), isEmpty);
  });

  test('a new id from Firebase is sent again', () async {
    final s = make();
    await s.push.start();
    await s.auth.debugSignInForTest({'_id': 'u1', 'roleName': 'Admin'});
    await _flush();
    s.fm.registered.add('fid-2');
    await _flush();
    expect(s.api.calls, ['POST /push/devices', 'POST /push/devices']);
    expect(s.api.bodies.last, {'fid': 'fid-2', 'platform': 'android'});
  });

  test('customers, refused permission and an unconfigured Firebase register nothing', () async {
    final customer = make();
    await customer.push.start();
    await customer.auth.debugSignInForTest({'_id': 'c1', 'fullName': 'Ravi'}, type: SessionType.customer);
    await _flush();
    expect(customer.api.calls, isEmpty);
    expect(customer.fm.permissionAsks, 0);

    final refused = make(allowed: false);
    await refused.push.start();
    await refused.auth.debugSignInForTest({'_id': 'u1', 'roleName': 'Admin'});
    await _flush();
    expect(refused.api.calls, isEmpty);
    expect(refused.fm.registers, 0);
    expect(refused.fm.topics, isEmpty);

    final off = make(configured: false);
    await off.push.start();
    await off.auth.debugSignInForTest({'_id': 'u1', 'roleName': 'Admin'});
    await _flush();
    expect(off.push.enabled, isFalse);
    expect(off.fm.permissionAsks, 0);
    expect(off.api.calls, isEmpty);
  });

  test('a tapped notification opens its record, or the notification list', () async {
    final s = make();
    s.fm.launchedBy = {'notificationId': 'n1', 'category': 'lead', 'recordType': 'lead', 'recordId': 'L1'};
    await s.push.start();
    expect(s.push.pending.value?.route, '/staff/leads/L1');
    expect(s.push.pending.value?.notificationId, 'n1');

    s.fm.opened.add({'notificationId': 'n2', 'category': 'order', 'recordId': 'O9'});
    await _flush();
    expect(s.push.pending.value?.route, '/staff/orders/O9');

    s.fm.opened.add({'notificationId': 'n3', 'category': 'system'});
    await _flush();
    expect(s.push.pending.value?.route, '/staff/notifications');
  });

  test('PushOpen reads the server data', () {
    final open = PushOpen.fromData({'notificationId': 'n7', 'recordType': 'rfq', 'recordId': 'R2', 'category': 'rfq'});
    expect(open.route, '/staff/rfqs/R2');
    expect(open.notificationId, 'n7');
    expect(PushOpen.fromData({}).route, '/staff/notifications');
  });
}
