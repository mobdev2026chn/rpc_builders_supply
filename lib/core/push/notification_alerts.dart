import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Color, DartPluginRegistrant;

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../../data/models/app_user.dart';
import '../../data/models/staff_models.dart';
import '../../data/repositories/staff_repository.dart';
import '../../state/auth_controller.dart';
import '../config/app_config.dart';
import '../network/api_client.dart';
import '../storage/session_store.dart';
import 'push_service.dart';

/// Background check id: the Android WorkManager unique name, and the iOS
/// BGTaskScheduler identifier (AppDelegate.swift, Info.plist).
const notificationCheckTask = 'com.rpcbuilderssupply.notificationCheck';

/// Runs the background check in its own isolate (Android WorkManager, about
/// every 15 minutes; iOS background refresh, when the system allows).
@pragma('vm:entry-point')
void notificationCheckDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      DartPluginRegistrant.ensureInitialized();
      await NotificationAlerts.checkStoredSession();
    } catch (e) {
      debugPrint('[alerts] background check failed: $e');
    }
    return true;
  });
}

/// Which notifications to show on the phone: unread, newer than the last
/// check, not shown before and not caused by `myUserId` (when given). Kept in
/// SharedPreferences so the app and the background check share it.
class AlertLedger {
  AlertLedger({this.since, Set<String>? seen}) : seen = seen ?? <String>{};

  static const _sinceKey = 'rpc_alerts_since';
  static const _seenKey = 'rpc_alerts_seen';
  static const _maxSeen = 300;

  /// Newest notification time already handled (server clock).
  DateTime? since;
  final Set<String> seen;

  static Future<AlertLedger> load() async {
    final prefs = await SharedPreferences.getInstance();
    // The other isolate (app / background check) may have written since.
    await prefs.reload();
    final since = prefs.getString(_sinceKey);
    return AlertLedger(
      since: since == null ? null : DateTime.tryParse(since),
      seen: (prefs.getStringList(_seenKey) ?? const <String>[]).toSet(),
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    final s = since;
    if (s != null) await prefs.setString(_sinceKey, s.toIso8601String());
    await prefs.setStringList(_seenKey, seen.toList());
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sinceKey);
    await prefs.remove(_seenKey);
  }

  /// The notifications to show now, newest first; records them as handled.
  /// The first check after sign-in only sets the starting point.
  List<AppNotification> take(List<AppNotification> items, {required String myUserId, DateTime? now}) {
    DateTime? newest;
    for (final n in items) {
      final at = n.createdAt;
      if (at != null && (newest == null || at.isAfter(newest))) newest = at;
    }
    final start = since;
    final fresh = start == null
        ? <AppNotification>[]
        : items.where((n) {
            final at = n.createdAt;
            return !n.read &&
                n.id.isNotEmpty &&
                !seen.contains(n.id) &&
                at != null &&
                at.isAfter(start) &&
                (myUserId.isEmpty || n.actorId != myUserId);
          }).toList();
    fresh.sort((a, b) => b.createdAt!.compareTo(a.createdAt!));

    seen.addAll(items.map((n) => n.id).where((id) => id.isNotEmpty));
    _trim();
    if (start == null) {
      // Server time when there are notifications; else a little before now.
      since = newest ?? (now ?? DateTime.now()).subtract(const Duration(minutes: 5));
    } else if (newest != null && newest.isAfter(start)) {
      since = newest;
    }
    return fresh;
  }

  /// Records a notification shown straight from the live connection; false
  /// when it was handled before.
  bool markSeen(String id) {
    if (id.isEmpty || !seen.add(id)) return false;
    _trim();
    return true;
  }

  void _trim() {
    while (seen.length > _maxSeen) {
      seen.remove(seen.first);
    }
  }
}

/// Shows notifications in the phone's tray (flutter_local_notifications).
class LocalAlerts {
  LocalAlerts._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static void Function(Map<String, dynamic> data)? _onTap;

  static const _maxShown = 4;
  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'rpc_alerts', // the push channel (MainActivity.kt)
      'RPC notifications',
      channelDescription: 'Leads, RFQs, orders, dispatches and reminders',
      importance: Importance.high,
      priority: Priority.high,
      icon: 'ic_stat_rpc',
      color: Color(0xFFEA580C),
    ),
    iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true, presentBanner: true, presentList: true),
  );

  static Future<void> init({void Function(Map<String, dynamic> data)? onTap}) async {
    if (onTap != null) _onTap = onTap;
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_rpc'),
        // Permission is asked after a staff sign-in, not at start-up.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final data = _decode(response.payload);
        if (data != null) _onTap?.call(data);
      },
    );
    _ready = true;
  }

  /// `data` of the notification that launched the app, if any.
  static Future<Map<String, dynamic>?> launchData() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details?.didNotificationLaunchApp != true) return null;
    return _decode(details!.notificationResponse?.payload);
  }

  static Future<void> requestPermission() async {
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    await _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(
      alert: true,
      badge: true,
      sound: true,
    );
  }

  /// Shows [items] (newest first): up to four, then one "N more" line.
  static Future<void> showAll(List<AppNotification> items) async {
    for (final n in items.take(_maxShown)) {
      await _plugin.show(
        // The same notification always gets the same id: shown twice, it
        // replaces itself instead of appearing twice.
        id: n.id.hashCode & 0x7fffffff,
        title: n.title,
        body: n.message,
        notificationDetails: _details,
        payload: jsonEncode({
          'notificationId': n.id,
          'category': n.category,
          'recordType': n.recordType,
          'recordId': n.recordId,
        }),
      );
    }
    final more = items.length - _maxShown;
    if (more > 0) {
      await _plugin.show(
        id: 7700,
        title: '$more more RPC notification${more == 1 ? '' : 's'}',
        body: 'Tap to see all your notifications.',
        notificationDetails: _details,
        payload: jsonEncode({'category': 'system'}),
      );
    }
  }

  /// Shows a Firebase push that arrived while the app was open.
  static Future<void> showPush(ForegroundPush push) async {
    if (!_ready) await init();
    final key = push.data['notificationId']?.toString() ?? '${push.title}\n${push.body}';
    await _plugin.show(
      id: key.hashCode & 0x7fffffff,
      title: push.title,
      body: push.body,
      notificationDetails: _details,
      payload: jsonEncode(push.data),
    );
  }

  /// Shows an immediate local push notification (e.g. idle auto-logout alerts).
  static Future<void> showDirectAlert({
    required int id,
    required String title,
    required String body,
    Map<String, dynamic>? data,
  }) async {
    try {
      if (!_ready) await init();
      await _plugin.show(
        id: id & 0x7fffffff,
        title: title,
        body: body,
        notificationDetails: _details,
        payload: data == null ? null : jsonEncode(data),
      );
    } catch (e) {
      debugPrint('[alerts] direct alert skipped: $e');
    }
  }

  /// Cancels an active local push notification by [id].
  static Future<void> cancel(int id) async {
    try {
      if (!_ready) return;
      await _plugin.cancel(id: id & 0x7fffffff);
    } catch (_) {}
  }

  static Map<String, dynamic>? _decode(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final value = jsonDecode(payload);
      return value is Map<String, dynamic> ? value : null;
    } catch (_) {
      return null;
    }
  }
}

/// Phone notifications for new RPC notifications, without server push.
///
/// The RPC server has no push sending, so the app looks for new
/// notifications itself (the same list as the Notifications screen), and
/// shows each one on the phone, whether the app is open or not:
/// - while the app is running (open or in the background), as soon as the
///   live connection reports one ([onLiveNotification]), plus a check of the
///   list every 2 minutes in case the connection missed one;
/// - when the app is closed, in a background check (Android about every 15
///   minutes; iOS when the system allows, so less often).
///
/// Only for staff, agents, vendors and admins. The background check needs a
/// remembered sign-in. The user's own actions are skipped only while the app
/// is on screen (they were just done here); done on the website or another
/// phone, they show. Tapping a notification opens its record, like a push
/// (PushOpen).
class NotificationAlerts {
  NotificationAlerts(this._api, this._auth, this._pending);

  final ApiClient _api;
  final AuthController _auth;
  final ValueNotifier<PushOpen?> _pending;

  String? _activeFor;
  bool _scheduler = false;
  Timer? _debounce;
  Timer? _poll;

  /// Runs checks one at a time: the app and live events share the ledger.
  Future<void> _queue = Future.value();

  bool get _isPanelUser => _auth.isAuthenticated && !_auth.isCustomer;

  /// Whose actions to skip: the user's while the app is on screen, else none.
  String get _skipActor {
    final onScreen = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    return onScreen ? (_auth.user?.id ?? '') : '';
  }

  Future<void> start() async {
    try {
      await LocalAlerts.init(onTap: _opened);
      final launch = await LocalAlerts.launchData();
      if (launch != null) _opened(launch);
    } catch (e) {
      debugPrint('[alerts] off: $e');
      return;
    }
    try {
      await Workmanager().initialize(notificationCheckDispatcher);
      _scheduler = true;
    } catch (e) {
      debugPrint('[alerts] background checks off: $e');
    }
    _auth.addListener(_onAuthChanged);
    _auth.addSignOutHook(_stop);
    _onAuthChanged();
  }

  void _opened(Map<String, dynamic> data) => _pending.value = PushOpen.fromData(data);

  void _onAuthChanged() {
    final userId = _auth.user?.id;
    if (_isPanelUser) {
      if (_activeFor != userId) {
        _activeFor = userId;
        unawaited(_begin());
      }
    } else if (_auth.status == AuthStatus.unauthenticated && _activeFor != null) {
      unawaited(_stop());
    }
  }

  Future<void> _begin() async {
    try {
      await LocalAlerts.requestPermission();
      if (_scheduler) {
        await Workmanager().registerPeriodicTask(
          notificationCheckTask,
          notificationCheckTask,
          frequency: const Duration(minutes: 15),
          constraints: Constraints(networkType: NetworkType.connected),
          existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
        );
      }
    } catch (e) {
      debugPrint('[alerts] could not schedule checks: $e');
    }
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(minutes: 2), (_) => unawaited(checkNow()));
    // Sets the starting point, so older notifications are not shown.
    await checkNow();
  }

  Future<void> _stop() async {
    _activeFor = null;
    _debounce?.cancel();
    _poll?.cancel();
    _poll = null;
    try {
      if (_scheduler) await Workmanager().cancelByUniqueName(notificationCheckTask);
    } catch (_) {}
    await _serial(AlertLedger.clear);
  }

  Future<void> _serial(Future<void> Function() job) => _queue = _queue.then((_) async {
    try {
      await job();
    } catch (e) {
      debugPrint('[alerts] check failed: $e');
    }
  });

  /// The live connection reported a notification: show it on the phone now
  /// when it is surely the user's ([direct]); either way the list is checked
  /// shortly after, once the server has saved it, which also covers
  /// notifications sent to the user's role.
  void onLiveNotification(AppNotification n, {required bool direct}) {
    if (!_isPanelUser) return;
    final skip = _skipActor;
    if (direct && !n.read && (skip.isEmpty || n.actorId != skip)) {
      unawaited(_serial(() => showLive(n)));
    }
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 3), () => unawaited(checkNow()));
  }

  /// Fetches the newest notifications and shows those not seen before.
  Future<void> checkNow() {
    if (!_isPanelUser) return Future.value();
    final skip = _skipActor;
    return _serial(() => check(StaffRepository(_api), skip));
  }

  /// Shows a notification from the live connection, unless already shown.
  static Future<void> showLive(AppNotification n, {Future<void> Function(List<AppNotification>)? show}) async {
    final ledger = await AlertLedger.load();
    if (!ledger.markSeen(n.id)) return;
    await ledger.save();
    await (show ?? LocalAlerts.showAll)([n]);
  }

  /// [skipActor]: a user whose own actions are not shown (empty: none).
  static Future<void> check(
    StaffRepository repo,
    String skipActor, {
    Future<void> Function(List<AppNotification>)? show,
  }) async {
    final page = await repo.notifications(limit: 20);
    final ledger = await AlertLedger.load();
    final fresh = ledger.take(page.items, myUserId: skipActor);
    await ledger.save();
    if (fresh.isNotEmpty) await (show ?? LocalAlerts.showAll)(fresh);
  }

  /// The background check: uses the session saved on the phone. The app was
  /// not on screen, so the user's own actions came from elsewhere: shown.
  static Future<void> checkStoredSession() async {
    final store = SessionStore();
    final token = await store.readToken();
    final user = AppUser.decode(await store.readUser());
    if (token == null || token.isEmpty || user == null || !user.isStaff) return;
    await AppConfig.load();
    final api = ApiClient()..token = token;
    await LocalAlerts.init();
    await check(StaffRepository(api), '');
  }

  void dispose() {
    _debounce?.cancel();
    _poll?.cancel();
    _auth.removeListener(_onAuthChanged);
  }
}
