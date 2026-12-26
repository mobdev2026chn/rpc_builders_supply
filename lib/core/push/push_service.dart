import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../../data/models/staff_models.dart';
import '../../firebase_options.dart';
import '../../state/auth_controller.dart';
import '../network/api_client.dart';

/// A notification the user tapped in the phone's notification tray.
class PushOpen {
  const PushOpen({required this.route, this.notificationId});

  /// The app screen to open (the record, or the Notifications list).
  final String route;
  final String? notificationId;

  /// Reads the `data` the server attaches to every push (see the backend
  /// `push.service.js`): `notificationId`, `category`, `recordType`,
  /// `recordId`.
  factory PushOpen.fromData(Map<String, dynamic> data) {
    if (data['idleAlert'] == 'warning') {
      return const PushOpen(route: '/staff');
    }
    final id = data['notificationId']?.toString();
    final n = AppNotification({...data, 'id': ?id});
    return PushOpen(route: n.appRoute ?? '/staff/notifications', notificationId: id);
  }
}

/// The phone side of Firebase Cloud Messaging, behind an interface so tests
/// can stand in for Firebase.
/// A push that arrived while the app was open.
typedef ForegroundPush = ({String title, String body, Map<String, dynamic> data});

abstract class PushMessaging {
  /// Starts Firebase; false when push is not set up (see firebase_options.dart).
  Future<bool> init();

  /// Asks to show notifications (iOS, and Android 13+); true when allowed.
  Future<bool> requestPermission();

  /// Registers this install for pushes; its id arrives on [onRegistered].
  Future<void> register();

  /// Stops pushes to this install.
  Future<void> unregister();

  /// Joins / leaves a topic: a message sent to it reaches every member.
  Future<void> subscribeToTopic(String topic);
  Future<void> unsubscribeFromTopic(String topic);

  /// The install's Firebase Installation ID (FID): the server sends to it.
  Stream<String> get onRegistered;

  /// `data` of a notification tapped while the app was running.
  Stream<Map<String, dynamic>> get onOpened;

  /// Pushes that arrive while the app is open (the phone does not show
  /// them by itself then).
  Stream<ForegroundPush> get onForeground;

  /// `data` of the notification that launched the app, if any.
  Future<Map<String, dynamic>?> initialMessage();
}

class FirebasePushMessaging implements PushMessaging {
  FirebaseMessaging get _fm => FirebaseMessaging.instance;

  @override
  Future<bool> init() async {
    final FirebaseOptions options;
    try {
      options = DefaultFirebaseOptions.currentPlatform;
    } on UnsupportedError catch (e) {
      debugPrint('[push] off: ${e.message}');
      return false;
    }
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: options);
      // While the app is open the app shows pushes itself (onForeground), on
      // both platforms, so iOS adds no banner of its own.
      await _fm.setForegroundNotificationPresentationOptions(alert: false, badge: false, sound: false);
      return true;
    } catch (e) {
      debugPrint('[push] off: $e');
      return false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    final settings = await _fm.requestPermission();
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  @override
  Future<void> register() => _fm.register();

  @override
  Future<void> unregister() => _fm.unregister();

  @override
  Future<void> subscribeToTopic(String topic) => _fm.subscribeToTopic(topic);

  @override
  Future<void> unsubscribeFromTopic(String topic) => _fm.unsubscribeFromTopic(topic);

  @override
  Stream<String> get onRegistered => _fm.onRegistered;

  @override
  Stream<Map<String, dynamic>> get onOpened => FirebaseMessaging.onMessageOpenedApp.map((m) => m.data);

  @override
  Stream<ForegroundPush> get onForeground => FirebaseMessaging.onMessage
      .where((m) => m.notification != null)
      .map((m) => (title: m.notification!.title ?? 'RPC Builders Supply', body: m.notification!.body ?? '', data: m.data));

  @override
  Future<Map<String, dynamic>?> initialMessage() async => (await _fm.getInitialMessage())?.data;
}

/// Push notifications for RPC staff, agents, vendors and admins: the same
/// notifications as the in-app list, delivered to the phone's tray when the
/// app is closed or in the background.
///
/// - After a panel sign-in it asks permission, registers with Firebase and
///   sends the install's id to the server (`POST /push/devices`), again
///   whenever Firebase reports a new one.
/// - On sign-out it removes the id from the server (`DELETE /push/devices`)
///   and unregisters, so a signed-out phone receives nothing.
/// - A tapped notification becomes [pending]; the app opens its screen once
///   the user is signed in (see `RpcApp`).
///
/// Customers have no notifications on the server yet, so they are not
/// registered.
class PushService {
  PushService(this._api, this._auth, {PushMessaging? messaging})
    : _messaging = messaging ?? FirebasePushMessaging();

  final ApiClient _api;
  final AuthController _auth;
  final PushMessaging _messaging;

  /// Topic every signed-in staff phone joins, for sample pushes:
  /// `node tool/push_test/send_sample_push.cjs` sends to it.
  static const sampleTopic = 'rpc_staff_test';

  bool _enabled = false;

  /// The latest id Firebase gave this install.
  String? _fid;

  /// The id the server has for the signed-in user, and that user.
  String? _sentFid;
  String? _sentFor;

  /// The user permission / registration was last requested for.
  String? _requestedFor;

  /// Registered with Firebase (and joined [sampleTopic]) for that user.
  bool _registered = false;
  final _subs = <StreamSubscription<Object?>>[];

  /// A tapped notification waiting to be opened.
  final pending = ValueNotifier<PushOpen?>(null);

  bool get enabled => _enabled;

  bool get _isPanelUser => _auth.isAuthenticated && !_auth.isCustomer;

  Future<void> start() async {
    _enabled = await _messaging.init();
    if (!_enabled) return;
    _auth.addListener(_onAuthChanged);
    _auth.addSignOutHook(unregister);
    _subs
      ..add(_messaging.onOpened.listen(_opened))
      ..add(_messaging.onForeground.listen((push) => unawaited(onForegroundPush?.call(push))))
      ..add(_messaging.onRegistered.listen(_onRegistered));
    final initial = await _messaging.initialMessage();
    if (initial != null) _opened(initial);
    _onAuthChanged();
  }

  /// Shows a push that arrived while the app was open (set in main.dart).
  Future<void> Function(ForegroundPush push)? onForegroundPush;

  void _opened(Map<String, dynamic> data) => pending.value = PushOpen.fromData(data);

  void _onRegistered(String fid) {
    _fid = fid;
    final userId = _auth.user?.id;
    if (_isPanelUser && _requestedFor == userId && (_sentFid != fid || _sentFor != userId)) _send(fid);
  }

  void _onAuthChanged() {
    final userId = _auth.user?.id;
    if (_isPanelUser) {
      if (_requestedFor != userId) _request(userId);
    } else if (_auth.status == AuthStatus.unauthenticated && _requestedFor != null) {
      // Signed out without the hook (e.g. the session expired): stop pushes
      // of the old user to this phone.
      _requestedFor = null;
      if (_registered || _sentFid != null) unawaited(unregister());
    }
  }

  Future<void> _request(String? userId) async {
    _requestedFor = userId;
    try {
      if (!await _messaging.requestPermission()) return;
      final fid = _fid;
      if (fid != null) await _send(fid);
      // Also (re)registers: confirms the id, or delivers the first one.
      await _messaging.register();
      _registered = true;
      await _messaging.subscribeToTopic(sampleTopic);
    } catch (e) {
      debugPrint('[push] register failed: $e');
    }
  }

  Future<void> _send(String fid) async {
    final userId = _auth.user?.id;
    try {
      await _api.post(
        '/push/devices',
        body: {'fid': fid, 'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android'},
      );
      _sentFid = fid;
      _sentFor = userId;
    } catch (e) {
      debugPrint('[push] register failed: $e');
    }
  }

  /// Stops pushes to this phone; runs just before a sign-out.
  Future<void> unregister() async {
    final fid = _sentFid;
    final registered = _registered; 
    _sentFid = null;
    _sentFor = null;
    _requestedFor = null;
    _registered = false;
    _fid = null;
    if (fid != null) {
      try {
        await _api.delete('/push/devices', body: {'fid': fid});
      } catch (_) {
        // The server also drops ids Firebase reports as gone.
      }
    }
    if (!registered && fid == null) return;
    try {
      await _messaging.unsubscribeFromTopic(sampleTopic);
    } catch (_) {}
    try {
      await _messaging.unregister();
    } catch (_) {}
  }

  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _auth.removeListener(_onAuthChanged);
    pending.dispose();
  }
}
