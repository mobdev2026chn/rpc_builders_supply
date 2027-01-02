import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Color, DartPluginRegistrant;

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../../data/models/app_user.dart';
import '../../data/models/staff_models.dart';
import '../../data/repositories/staff_repository.dart';
import '../../features/staff/crm/crm_core_models.dart';
import '../../features/staff/crm/crm_core_repository.dart';
import '../../features/staff/permissions.dart';
import '../../state/auth_controller.dart';
import '../config/app_config.dart';
import '../network/api_client.dart';
import '../storage/session_store.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'push_service.dart';

/// Background check id: the Android WorkManager unique name, and the iOS
/// BGTaskScheduler identifier (AppDelegate.swift, Info.plist).
const notificationCheckTask = 'com.rpcbuilderssupply.notificationCheck';

/// The 9 mobile push notification events defined in
/// `MOBILE APP – PUSH NOTIFICATION REQUIREMENTS`.
enum MobilePushRule {
  leadCreated,
  accountsApproval,
  creditApproval,
  orderStatusUpdate,
  taskReminder,
  leadEscalation,
  quotationMovedToOrder,
  leadStatusChange,
  untouchedLeadAlert,
}

/// Returns the matching [MobilePushRule] if [n] should trigger a phone push
/// notification, or `null` to suppress legacy / noisy notifications from the
/// mobile tray. (Idle Auto-Logout alerts use [LocalAlerts.showDirectAlert]
/// and are preserved separately.)
MobilePushRule? classifyMobilePushNotification(AppNotification n) {
  final category = n.category;
  final action = n.action.toLowerCase().trim();
  final recordType = n.recordType;
  final title = n.title.toLowerCase().trim();
  final approvalType = str(asJson(n.raw['approval']), const ['type']).toLowerCase().trim();

  // Exclude auth logins, idle OTPs, deletions, and unrelated chatter.
  if (category == 'auth' ||
      category == 'security' ||
      action == 'otp' ||
      action == 'deleted' ||
      recordType == 'idlelockotp' ||
      approvalType == 'idle_lock_otp') {
    return null;
  }

  // 6. Lead Escalation (check before generic task/status rules).
  if (approvalType == 'long_followup_escalation' ||
      action.contains('escalat') ||
      (category == 'lead' &&
          (title.contains('escalat') || title.contains('auto-assigned') || title.contains('auto assigned')))) {
    return MobilePushRule.leadEscalation;
  }

  // 5. Task & Reminder.
  if (category == 'reminder' ||
      const {'reminder_due', 'reminder', 'task_reminder', 'task_pre_reminder', 'task_overdue'}.contains(action) ||
      title.startsWith('reminder') ||
      title.contains('⏰') ||
      title.contains('upcoming task') ||
      title.contains('task due') ||
      title.contains('overdue reminder')) {
    return MobilePushRule.taskReminder;
  }

  // 1. Lead Created / Assigned.
  if (category == 'lead' &&
      (action == 'created' ||
          action == 'assigned' ||
          title.contains('new lead') ||
          title.contains('lead created') ||
          title.contains('lead assigned') ||
          title.contains('new indiamart') ||
          title.contains('new whatsapp'))) {
    return MobilePushRule.leadCreated;
  }

  // 9. Untouched Lead Alert.
  if (action == 'untouched_alert' || (category == 'lead' && title.contains('untouched'))) {
    return MobilePushRule.untouchedLeadAlert;
  }

  // 8. Lead Status Change.
  if (category == 'lead' &&
      (action == 'status_changed' || title.contains('lead stage') || title.contains('lead status'))) {
    return MobilePushRule.leadStatusChange;
  }

  // 3. Credit Approval.
  if (action.startsWith('credit_change_') ||
      action.startsWith('rfq_credit_approval') ||
      action == 'credit_attention' ||
      const {'customer_available_credit', 'rfq_credit_approval'}.contains(approvalType) ||
      (title.contains('credit') &&
          (title.contains('approv') ||
              title.contains('declin') ||
              title.contains('reject') ||
              title.contains('further') ||
              title.contains('information') ||
              title.contains('attention') ||
              title.contains('required')))) {
    return MobilePushRule.creditApproval;
  }

  // 2. Accounts Approval.
  if (const {
        'payment_approved',
        'payment_rejected',
        'payment_correction',
        'accounts_approved',
        'accounts_rejected',
        'accounts_correction',
        'verification_completed',
        'verification_rejected',
        'incentive_verified',
        'incentive_rejected',
      }.contains(action) ||
      ((category == 'accounts' || category == 'order' || title.contains('accounts') || title.contains('payment')) &&
          (title.contains('approv') ||
              title.contains('reject') ||
              title.contains('verif') ||
              title.contains('correction') ||
              title.contains('sent back')))) {
    return MobilePushRule.accountsApproval;
  }

  // 7. Quotation Moved to Order.
  if (action == 'quotation_moved_to_order' ||
      ((category == 'rfq' || category == 'quotation') &&
          (action == 'order_created' || title.contains('converted to order') || title.contains('moved to order')))) {
    return MobilePushRule.quotationMovedToOrder;
  }

  // 4. Order Status Update.
  if (category == 'order' && action == 'status_changed') {
    return MobilePushRule.orderStatusUpdate;
  }

  return null;
}

bool _isManagerOrAdminUser(AppUser? user) {
  if (user == null) return false;
  if (Permissions.of(user).isSuperAdmin) return true;
  final role = user.roleName.toLowerCase().replaceAll(RegExp(r'[\s\-_]+'), '');
  final desig = user.designation.toLowerCase();
  return role.contains('admin') || role.contains('manager') || desig.contains('manager') || desig.contains('admin');
}

bool _matchesUserIdentity(AppUser? user, {String? assignedUserId, String? assignedName, String? createdById}) {
  if (user == null) return true;
  if (_isManagerOrAdminUser(user)) return true;
  final uid = user.id.trim();
  if (uid.isNotEmpty && ((assignedUserId ?? '').trim() == uid || (createdById ?? '').trim() == uid)) {
    return true;
  }
  final assigned = (assignedName ?? '').trim().toLowerCase();
  if (assigned.isNotEmpty) {
    final full = user.fullName.trim().toLowerCase();
    final email = user.email.trim().toLowerCase();
    if (assigned == full || (email.isNotEmpty && assigned == email)) return true;
  }
  // If no explicit assignee fields exist on a server-scoped record, trust server scope.
  return (assignedUserId ?? '').isEmpty &&
      ((assignedName ?? '').isEmpty || assigned == 'unassigned') &&
      (createdById ?? '').isEmpty;
}

/// Requirement #5: Pre-task (10-15 min before due) & repeating overdue follow-up
/// reminders until the task is completed or closed.
List<AppNotification> buildTaskReminderAlerts(
  List<CrmActivity> activities, {
  required AppUser? user,
  required DateTime now,
  int preReminderMinutes = 15,
  int repeatIntervalMinutes = 15,
}) {
  final preMins = preReminderMinutes.clamp(10, 15);
  final repeatMins = repeatIntervalMinutes < 5 ? 15 : repeatIntervalMinutes;
  final alerts = <AppNotification>[];

  for (final act in activities) {
    final status = act.status.trim().toLowerCase();
    if (act.isCompleted || status == 'completed' || status == 'closed' || status == 'done') {
      continue;
    }
    final due = act.due;
    if (due == null) continue;
    final target = act.target;
    final visibleToUser = _matchesUserIdentity(
      user,
      assignedUserId: str(target, const ['assignedToUser']),
      assignedName: str(target, const ['assignedTo']),
      createdById: str(act.raw, const ['createdBy']),
    );
    if (!visibleToUser) continue;

    final taskKey = act.id.isNotEmpty ? act.id : '${act.targetDbId}_${act.title}';
    final ref = act.targetCode.isNotEmpty ? '${act.targetName} (${act.targetCode})' : act.targetName;
    final dueLocal = due.isUtc ? due.toLocal() : due;
    final diff = dueLocal.difference(now);

    if (diff > Duration.zero && diff <= Duration(minutes: preMins)) {
      final minsLeft = (diff.inSeconds / 60).ceil().clamp(1, preMins);
      alerts.add(
        AppNotification({
          '_id': 'local:task_pre:$taskKey:${dueLocal.millisecondsSinceEpoch}',
          'title': 'Upcoming Task in ${minsLeft}m: ${act.title}',
          'message': '$ref · Scheduled at ${Fmt.time(dueLocal)}. Priority: ${act.priority}.',
          'type': act.priority == 'High' ? 'warning' : 'info',
          'category': 'reminder',
          'action': 'task_pre_reminder',
          'recordType': act.targetType,
          'recordId': act.targetDbId,
          'tab': 'reminders',
          'timestamp': now.toUtc().toIso8601String(),
          'read': false,
        }),
      );
    } else if (diff <= Duration.zero) {
      // Exact due time or overdue: repeats per configured interval until closed.
      final overdueMins = now.difference(dueLocal).inMinutes;
      final bucket = overdueMins ~/ repeatMins;
      alerts.add(
        AppNotification({
          '_id': 'local:task_due:$taskKey:${dueLocal.millisecondsSinceEpoch}:$bucket',
          'title': bucket == 0 ? 'Task Due Now: ${act.title}' : 'Follow-up Reminder: ${act.title}',
          'message': '$ref · Due ${Fmt.dateTime(dueLocal)}. Still incomplete — complete or close to stop reminders.',
          'type': 'warning',
          'category': 'reminder',
          'action': bucket == 0 ? 'reminder_due' : 'task_overdue',
          'recordType': act.targetType,
          'recordId': act.targetDbId,
          'tab': 'reminders',
          'timestamp': now.toUtc().toIso8601String(),
          'read': false,
        }),
      );
    }
  }
  return alerts;
}

/// Requirement #9: Untouched Lead Alert when a lead stays untouched for one
/// full day (24h) without any follow-up, reminder, note, or activity.
List<AppNotification> buildUntouchedLeadAlerts(
  List<CrmLead> leads, {
  required AppUser? user,
  required DateTime now,
  Duration threshold = const Duration(hours: 24),
}) {
  final dayStamp = DateFormat('yyyy-MM-dd').format(now);
  final alerts = <AppNotification>[];

  for (final lead in leads) {
    if (!lead.isActive || lead.isConverted) continue;
    final st = lead.stage.trim().toLowerCase();
    if (st != 'untouched' && st != 'new' && st != 'new lead') continue;

    final hasActivity =
        lead.followups.isNotEmpty ||
        lead.reminders.isNotEmpty ||
        lead.notes.isNotEmpty ||
        lead.activityLogs.any((l) {
          final a = str(l, const ['action']).toLowerCase();
          return a.isNotEmpty && !a.contains('created') && !a.contains('indiamart') && !a.contains('whatsapp');
        });
    if (hasActivity) continue;

    final created = lead.createdAt ?? lead.leadDate;
    if (created == null || now.difference(created) < threshold) continue;

    final visibleToUser = _matchesUserIdentity(
      user,
      assignedUserId: lead.assignedToUserId,
      assignedName: lead.assignedTo,
    );
    if (!visibleToUser) continue;

    final leadIdCode = lead.leadId.isEmpty ? 'Lead' : lead.leadId;
    final assignedLabel = lead.assignedTo.isEmpty ? 'Unassigned' : lead.assignedTo;
    alerts.add(
      AppNotification({
        '_id': 'local:untouched:${lead.id}:$dayStamp',
        'title': 'Untouched Lead Alert: ${lead.customerName}',
        'message': '${lead.customerName} ($leadIdCode) · Assigned to $assignedLabel has remained untouched for 1+ day with no activity.',
        'type': 'warning',
        'category': 'lead',
        'action': 'untouched_alert',
        'entityName': lead.customerName,
        'recordType': 'lead',
        'recordId': lead.id,
        'timestamp': now.toUtc().toIso8601String(),
        'read': false,
      }),
    );
  }
  return alerts;
}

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
/// check, allowed by the 9 mobile push rules, not shown before, and not
/// caused by `myUserId` (when given).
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
  /// Only notifications matching [classifyMobilePushNotification] are shown.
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
                (myUserId.isEmpty || n.actorId != myUserId) &&
                classifyMobilePushNotification(n) != null;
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

  /// Records a notification shown straight from the live connection or local
  /// scheduler; false when it was handled before or excluded by the allowlist.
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

  static const _migrationKey = 'rpc_push_rules_v2_migrated';
  static const _maxShown = 4;
  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'rpc_alerts', // the push channel (MainActivity.kt)
      'RPC notifications',
      channelDescription: 'Leads, approvals, order statuses, tasks and reminders',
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
    await _clearLegacyNotificationsOnce();
  }

  static Future<void> _clearLegacyNotificationsOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_migrationKey) == true) return;
      await _plugin.cancelAll();
      await prefs.setBool(_migrationKey, true);
    } catch (_) {}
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
      final tab = str(n.raw, const ['tab']);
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
          'action': n.action,
          'recordType': n.recordType,
          'recordId': n.recordId,
          if (tab.isNotEmpty) 'tab': tab,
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

  /// Shows a Firebase push that arrived while the app was open (strictly
  /// filtered to the 9 push rules, plus Idle Auto-Logout alerts).
  static Future<void> showPush(ForegroundPush push) async {
    if (push.data['idleAlert'] == null) {
      final n = AppNotification({...push.data, 'title': push.title, 'message': push.body});
      if (classifyMobilePushNotification(n) == null) return;
    }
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

  /// Shows an immediate local push notification (preserved for Idle Auto-Logout reminders).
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

/// Phone notifications for the 9 Mobile App Push Notification Requirements,
/// plus pre-task/repeating task reminders & 24h untouched lead alerts.
/// Idle Auto-Logout reminders are handled separately by `IdleLogoutController`.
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

  /// Live notification event: show on the phone now when it is surely the
  /// user's ([direct]) AND allowed by [classifyMobilePushNotification].
  void onLiveNotification(AppNotification n, {required bool direct}) {
    if (!_isPanelUser) return;
    final skip = _skipActor;
    if (direct && !n.read && (skip.isEmpty || n.actorId != skip) && classifyMobilePushNotification(n) != null) {
      unawaited(_serial(() => showLive(n)));
    }
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 3), () => unawaited(checkNow()));
  }

  /// Fetches the newest notifications, scheduled reminders, and untouched
  /// leads, and fires push alerts for unseen events.
  Future<void> checkNow() {
    if (!_isPanelUser) return Future.value();
    final skip = _skipActor;
    final user = _auth.user;
    return _serial(() => check(StaffRepository(_api), skip, crmRepo: CrmCoreRepository(_api), user: user));
  }

  /// Shows a notification from the live connection, unless already shown or
  /// excluded by the 9 mobile push rules.
  static Future<void> showLive(AppNotification n, {Future<void> Function(List<AppNotification>)? show}) async {
    if (classifyMobilePushNotification(n) == null) return;
    final ledger = await AlertLedger.load();
    if (!ledger.markSeen(n.id)) return;
    await ledger.save();
    await (show ?? LocalAlerts.showAll)([n]);
  }

  /// Checks server notifications + optional CRM Task Reminders (10-15m pre &
  /// repeating overdue) + 24h Untouched Lead alerts.
  static Future<void> check(
    StaffRepository repo,
    String skipActor, {
    CrmCoreRepository? crmRepo,
    AppUser? user,
    DateTime? now,
    Future<void> Function(List<AppNotification>)? show,
  }) async {
    final currentNow = now ?? DateTime.now();
    final ledger = await AlertLedger.load();
    final isFirstRun = ledger.since == null;
    final fresh = <AppNotification>[];

    try {
      final page = await repo.notifications(limit: 20);
      fresh.addAll(ledger.take(page.items, myUserId: skipActor, now: currentNow));
    } catch (_) {}

    if (!isFirstRun && crmRepo != null) {
      var preMins = 15;
      var repeatMins = 15;
      try {
        final cfg = await crmRepo.crmSettings();
        final b = numOrNull(cfg, const ['taskReminderBeforeMinutes', 'taskReminderLeadMinutes'])?.toInt();
        final r = numOrNull(cfg, const ['taskReminderRepeatMinutes', 'taskReminderIntervalMinutes'])?.toInt();
        if (b != null) preMins = b.clamp(10, 15);
        if (r != null && r >= 5) repeatMins = r;
      } catch (_) {}

      try {
        final acts = await crmRepo.activities();
        final taskAlerts = buildTaskReminderAlerts(
          acts.items,
          user: user,
          now: currentNow,
          preReminderMinutes: preMins,
          repeatIntervalMinutes: repeatMins,
        );
        for (final t in taskAlerts) {
          if (ledger.markSeen(t.id)) fresh.add(t);
        }
      } catch (_) {}

      try {
        final leads = await crmRepo.leads();
        final untouchedAlerts = buildUntouchedLeadAlerts(leads, user: user, now: currentNow);
        for (final u in untouchedAlerts) {
          if (ledger.markSeen(u.id)) fresh.add(u);
        }
      } catch (_) {}
    }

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
    await check(StaffRepository(api), '', crmRepo: CrmCoreRepository(api), user: user);
  }

  void dispose() {
    _debounce?.cancel();
    _poll?.cancel();
    _auth.removeListener(_onAuthChanged);
  }
}
