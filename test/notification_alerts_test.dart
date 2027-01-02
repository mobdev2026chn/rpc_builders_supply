import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/push/notification_alerts.dart';
import 'package:rpc_builders_supply/core/push/push_service.dart';
import 'package:rpc_builders_supply/data/models/app_user.dart';
import 'package:rpc_builders_supply/data/models/staff_models.dart';
import 'package:rpc_builders_supply/data/repositories/staff_repository.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_core_models.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_core_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppNotification note(
  String id,
  DateTime at, {
  bool read = false,
  String actor = 'u-other',
  String title = 'Order Status Updated',
  String message = 'Order #ORD-001 status updated to Dispatched',
  String category = 'order',
  String action = 'status_changed',
  String recordType = 'order',
  String recordId = 'ord-1',
  Map<String, dynamic>? approval,
}) => AppNotification({
  '_id': id,
  'title': title,
  'message': message,
  'category': category,
  'action': action,
  'recordType': recordType,
  'recordId': recordId,
  'approval': ?approval,
  'timestamp': at.toIso8601String(),
  'read': read,
  'performedBy': {'userId': actor},
});

/// Serves `/notifications` from [items], like the server list.
class _ListApi extends ApiClient {
  List<AppNotification> items = [];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    expect(path, '/notifications');
    return {'notifications': items.map((n) => n.raw).toList(), 'total': items.length};
  }
}

class _FakeCrmRepo extends CrmCoreRepository {
  _FakeCrmRepo(super.api, {this.activitiesList = const [], this.leadsList = const []});
  List<CrmActivity> activitiesList;
  List<CrmLead> leadsList;

  @override
  Future<Map<String, dynamic>> crmSettings() async => const {};

  @override
  Future<ActivitiesResult> activities({String? scope, bool withCompanies = true}) async =>
      ActivitiesResult(activitiesList);

  @override
  Future<List<CrmLead>> leads() async => leadsList;
}

void main() {
  final t0 = DateTime.utc(2026, 12, 11, 10);

  group('classifyMobilePushNotification (9 required rules vs suppressed notifications)', () {
    test('allows all 9 required CRM/ERP push notification categories', () {
      expect(
        classifyMobilePushNotification(AppNotification({'category': 'lead', 'action': 'created', 'title': 'New Lead Created'})),
        MobilePushRule.leadCreated,
      );
      expect(
        classifyMobilePushNotification(AppNotification({'category': 'order', 'action': 'payment_approved', 'title': 'Payment Approved'})),
        MobilePushRule.accountsApproval,
      );
      expect(
        classifyMobilePushNotification(AppNotification({'category': 'rfq', 'action': 'rfq_credit_approval_accepted', 'title': 'RFQ Credit Request Approved', 'approval': {'type': 'rfq_credit_approval'}})),
        MobilePushRule.creditApproval,
      );
      expect(
        classifyMobilePushNotification(AppNotification({'category': 'order', 'action': 'status_changed', 'title': 'Order Out for Delivery'})),
        MobilePushRule.orderStatusUpdate,
      );
      expect(
        classifyMobilePushNotification(AppNotification({'category': 'lead', 'action': 'reminder_due', 'title': 'Reminder: Call Customer'})),
        MobilePushRule.taskReminder,
      );
      expect(
        classifyMobilePushNotification(AppNotification({'category': 'lead', 'action': 'status_changed', 'title': 'Lead Conversion Escalation', 'approval': {'type': 'long_followup_escalation'}})),
        MobilePushRule.leadEscalation,
      );
      expect(
        classifyMobilePushNotification(AppNotification({'category': 'rfq', 'action': 'order_created', 'title': 'Quotation Converted to Order'})),
        MobilePushRule.quotationMovedToOrder,
      );
      expect(
        classifyMobilePushNotification(AppNotification({'category': 'lead', 'action': 'status_changed', 'title': 'Lead Stage Updated'})),
        MobilePushRule.leadStatusChange,
      );
      expect(
        classifyMobilePushNotification(AppNotification({'category': 'lead', 'action': 'untouched_alert', 'title': 'Untouched Lead Alert'})),
        MobilePushRule.untouchedLeadAlert,
      );
    });

    test('removes legacy/unrelated notifications from mobile tray', () {
      expect(classifyMobilePushNotification(AppNotification({'category': 'auth', 'action': 'login', 'title': 'Staff Logged In'})), isNull);
      expect(classifyMobilePushNotification(AppNotification({'category': 'security', 'action': 'otp', 'recordType': 'idlelockotp', 'title': 'Unlock OTP'})), isNull);
      expect(classifyMobilePushNotification(AppNotification({'category': 'lead', 'action': 'deleted', 'title': 'Lead Deleted'})), isNull);
      expect(classifyMobilePushNotification(AppNotification({'category': 'rfq', 'action': 'created', 'title': 'New RFQ Submitted'})), isNull);
      expect(classifyMobilePushNotification(AppNotification({'category': 'inventory', 'action': 'updated', 'title': 'Stock Updated'})), isNull);
      expect(classifyMobilePushNotification(AppNotification({'category': 'vendor', 'action': 'updated', 'title': 'Vendor Updated'})), isNull);
      expect(classifyMobilePushNotification(AppNotification({'category': 'salary', 'action': 'created', 'title': 'Payroll Generated'})), isNull);
    });

    test('deep links open exact related records and preserve auto-logout alerts', () {
      expect(AppNotification({'recordType': 'Lead', 'recordId': 'l1'}).appRoute, '/staff/leads/l1');
      expect(AppNotification({'recordType': 'Order', 'recordId': 'o1'}).appRoute, '/staff/orders/o1');
      expect(AppNotification({'recordType': 'RFQ', 'recordId': 'r1'}).appRoute, '/staff/rfqs/r1');
      expect(
        AppNotification({'recordType': 'Customer', 'recordId': 'c1', 'approval': {'type': 'customer_available_credit'}}).appRoute,
        '/staff/customers/c1',
      );
      expect(
        AppNotification({'recordType': 'lead', 'recordId': 'l2', 'tab': 'reminders'}).appRoute,
        '/staff/leads/l2?tab=reminders',
      );
      expect(PushOpen.fromData({'category': 'auth', 'idleAlert': 'warning'}).route, '/staff');
      expect(PushOpen.fromData({'category': 'auth', 'idleAlert': 'otp_required'}).route, '/staff');
    });
  });

  group('AlertLedger.take', () {
    test('the first check only sets the starting point', () {
      final ledger = AlertLedger();
      final shown = ledger.take([note('a', t0), note('b', t0.add(const Duration(minutes: 1)))], myUserId: 'me');
      expect(shown, isEmpty);
      expect(ledger.since!.isAtSameMomentAs(t0.add(const Duration(minutes: 1))), isTrue);
    });

    test('shows allowed unread notifications newest first, skipping noisy ones', () {
      final ledger = AlertLedger(since: t0);
      final items = [
        note('old', t0),
        note('noisy-login', t0.add(const Duration(minutes: 1)), category: 'auth', action: 'login', title: 'Login'),
        note('n1', t0.add(const Duration(minutes: 1))),
        note('n2', t0.add(const Duration(minutes: 2))),
      ];
      expect(ledger.take(items, myUserId: 'me').map((n) => n.id), ['n2', 'n1']);
      expect(ledger.take(items, myUserId: 'me'), isEmpty);
    });

    test('skips read notifications, the user\'s own actions and ones already shown', () {
      final ledger = AlertLedger(since: t0, seen: {'live'});
      final later = t0.add(const Duration(minutes: 1));
      final shown = ledger.take([
        note('read', later, read: true),
        note('mine', later, actor: 'me'),
        note('live', later),
        note('new', later),
      ], myUserId: 'me');
      expect(shown.map((n) => n.id), ['new']);
    });

    test('shows the user\'s own actions when no user is skipped', () {
      final ledger = AlertLedger(since: t0);
      final shown = ledger.take([note('mine', t0.add(const Duration(minutes: 1)), actor: 'me')], myUserId: '');
      expect(shown.map((n) => n.id), ['mine']);
    });

    test('markSeen records a live notification once', () {
      final ledger = AlertLedger(since: t0);
      expect(ledger.markSeen('x'), isTrue);
      expect(ledger.markSeen('x'), isFalse);
      expect(ledger.markSeen(''), isFalse);
      expect(ledger.take([note('x', t0.add(const Duration(minutes: 1)))], myUserId: 'me'), isEmpty);
    });
  });

  group('Task Reminder & Untouched Lead schedulers', () {
    final user = AppUser({'_id': 'u1', 'fullName': 'Ravi Sales', 'roleName': 'Sales'}, SessionType.staff);

    test('fires 10-15m pre-reminder once and repeats overdue interval until completed/closed', () {
      final base = DateTime(2026, 12, 31, 14, 0);
      final pendingTask = CrmActivity({
        '_id': 't1',
        'title': 'Follow-up Call',
        'status': 'Pending',
        'dueDateTime': DateTime(2026, 12, 31, 14, 12).toIso8601String(),
        'lead': {'_id': 'l1', 'leadId': 'LD-101', 'customerName': 'Kovai Traders', 'assignedToUser': 'u1'},
      });

      // 12 minutes before scheduled time -> pre-task reminder
      final pre = buildTaskReminderAlerts([pendingTask], user: user, now: base, preReminderMinutes: 15, repeatIntervalMinutes: 15);
      expect(pre.single.id, startsWith('local:task_pre:t1:'));
      expect(pre.single.title, contains('Upcoming Task in 12m'));
      expect(pre.single.appRoute, '/staff/leads/l1?tab=reminders');

      // At due time (bucket 0) and 16m overdue (bucket 1) get distinct repeatable IDs
      final atDue = buildTaskReminderAlerts([pendingTask], user: user, now: DateTime(2026, 12, 31, 14, 12), repeatIntervalMinutes: 15);
      final repeat1 = buildTaskReminderAlerts([pendingTask], user: user, now: DateTime(2026, 12, 31, 14, 28), repeatIntervalMinutes: 15);
      expect(atDue.single.id, endsWith(':0'));
      expect(repeat1.single.id, endsWith(':1'));

      // Once completed/closed -> stops completely
      final closedTask = CrmActivity({...pendingTask.raw, 'status': 'Completed'});
      expect(buildTaskReminderAlerts([closedTask], user: user, now: DateTime(2026, 12, 31, 14, 45)), isEmpty);
    });

    test('fires Untouched Lead alert after 24h without activity and ignores touched leads', () {
      final now = DateTime.utc(2026, 12, 31, 12, 0);
      final untouchedOld = CrmLead({
        '_id': 'l10',
        'leadId': 'LD-1010',
        'customerName': 'Siva',
        'stage': 'Untouched',
        'assignedTo': 'Ravi Sales',
        'assignedToUser': 'u1',
        'createdAt': now.subtract(const Duration(hours: 25)).toIso8601String(),
      });
      final touchedLead = CrmLead({
        ...untouchedOld.raw,
        '_id': 'l11',
        'notes': [{'content': 'Called once'}],
      });
      final freshLead = CrmLead({
        ...untouchedOld.raw,
        '_id': 'l12',
        'createdAt': now.subtract(const Duration(hours: 10)).toIso8601String(),
      });

      final alerts = buildUntouchedLeadAlerts([untouchedOld, touchedLead, freshLead], user: user, now: now);
      expect(alerts.length, 1);
      expect(alerts.single.title, 'Untouched Lead Alert: Siva');
      expect(alerts.single.message, contains('Ravi Sales'));
      expect(alerts.single.appRoute, '/staff/leads/l10');
    });
  });

  group('NotificationAlerts', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('shows allowed events after sign-in check, suppresses disallowed events, and triggers task/untouched alerts', () async {
      final api = _ListApi()..items = [note('a', t0)];
      final repo = StaffRepository(api);
      final crm = _FakeCrmRepo(
        api,
        activitiesList: [
          CrmActivity({
            '_id': 't1',
            'title': 'Call client',
            'status': 'Pending',
            'dueDateTime': t0.toLocal().add(const Duration(minutes: 10)).toIso8601String(),
            'lead': {'_id': 'l1', 'leadId': 'LD-1', 'customerName': 'Siva', 'assignedToUser': 'u1'},
          }),
        ],
        leadsList: [
          CrmLead({
            '_id': 'l9',
            'leadId': 'LD-9',
            'customerName': 'Stale Lead',
            'stage': 'Untouched',
            'assignedTo': 'Ravi',
            'assignedToUser': 'u1',
            'createdAt': t0.subtract(const Duration(hours: 26)).toIso8601String(),
          }),
        ],
      );
      final user = AppUser({'_id': 'u1', 'fullName': 'Ravi', 'roleName': 'Sales'}, SessionType.staff);
      final shown = <String>[];
      Future<void> show(List<AppNotification> items) async => shown.addAll(items.map((n) => n.id));

      // First check only sets cursor.
      await NotificationAlerts.check(repo, 'me', crmRepo: crm, user: user, now: t0, show: show);
      expect(shown, isEmpty);

      // Next check adds disallowed 'auth' + allowed 'order' + local task & untouched alerts.
      api.items = [
        note('ord1', t0.add(const Duration(minutes: 3))),
        note('login1', t0.add(const Duration(minutes: 3)), category: 'auth', action: 'login', title: 'Login'),
        note('a', t0),
      ];
      await NotificationAlerts.check(repo, 'me', crmRepo: crm, user: user, now: t0.add(const Duration(minutes: 3)), show: show);
      expect(shown, contains('ord1'));
      expect(shown, isNot(contains('login1')));
      expect(shown.any((id) => id.startsWith('local:task_pre:t1:')), isTrue);
      expect(shown.any((id) => id.startsWith('local:untouched:l9:')), isTrue);
    });

    test('a live notification shows only if allowed, and never repeats from list', () async {
      final api = _ListApi()..items = [note('a', t0)];
      final repo = StaffRepository(api);
      final shown = <String>[];
      Future<void> show(List<AppNotification> items) async => shown.addAll(items.map((n) => n.id));

      await NotificationAlerts.check(repo, 'me', show: show);
      await NotificationAlerts.showLive(note('noisy', t0.add(const Duration(minutes: 1)), category: 'auth', action: 'login'), show: show);
      final live = note('ord2', t0.add(const Duration(minutes: 1)));
      await NotificationAlerts.showLive(live, show: show);
      await NotificationAlerts.showLive(live, show: show);
      expect(shown, ['ord2']);

      api.items = [live, note('a', t0)];
      await NotificationAlerts.check(repo, 'me', show: show);
      expect(shown, ['ord2']);
    });
  });
}
