import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/push/notification_alerts.dart';
import 'package:rpc_builders_supply/data/models/staff_models.dart';
import 'package:rpc_builders_supply/data/repositories/staff_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppNotification note(String id, DateTime at, {bool read = false, String actor = 'u-other'}) => AppNotification({
  '_id': id,
  'title': 'New RFQ $id',
  'message': 'RFQ $id created',
  'category': 'rfq',
  'recordType': 'rfq',
  'recordId': 'rfq-$id',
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

void main() {
  final t0 = DateTime.utc(2026, 12, 11, 10);

  group('AlertLedger.take', () {
    test('the first check only sets the starting point', () {
      final ledger = AlertLedger();
      final shown = ledger.take([note('a', t0), note('b', t0.add(const Duration(minutes: 1)))], myUserId: 'me');
      expect(shown, isEmpty);
      expect(ledger.since!.isAtSameMomentAs(t0.add(const Duration(minutes: 1))), isTrue);
    });

    test('shows new unread notifications, newest first, once', () {
      final ledger = AlertLedger(since: t0);
      final items = [
        note('old', t0),
        note('n1', t0.add(const Duration(minutes: 1))),
        note('n2', t0.add(const Duration(minutes: 2))),
      ];
      expect(ledger.take(items, myUserId: 'me').map((n) => n.id), ['n2', 'n1']);
      expect(ledger.since!.isAtSameMomentAs(t0.add(const Duration(minutes: 2))), isTrue);
      // Checked again: nothing new.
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

    test('shows the user'
        's own actions when no user is skipped', () {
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

  group('NotificationAlerts', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('a new RFQ after the first check shows on the phone', () async {
      final api = _ListApi()..items = [note('a', t0)];
      final repo = StaffRepository(api);
      final shown = <String>[];
      Future<void> show(List<AppNotification> items) async => shown.addAll(items.map((n) => n.id));

      await NotificationAlerts.check(repo, 'me', show: show);
      expect(shown, isEmpty, reason: 'notifications from before sign-in are not shown');

      api.items = [note('rfq1', t0.add(const Duration(minutes: 3))), note('a', t0)];
      await NotificationAlerts.check(repo, 'me', show: show);
      expect(shown, ['rfq1']);

      await NotificationAlerts.check(repo, 'me', show: show);
      expect(shown, ['rfq1'], reason: 'shown only once');
    });

    test('a live notification shows at once and not again from the list', () async {
      final api = _ListApi()..items = [note('a', t0)];
      final repo = StaffRepository(api);
      final shown = <String>[];
      Future<void> show(List<AppNotification> items) async => shown.addAll(items.map((n) => n.id));

      await NotificationAlerts.check(repo, 'me', show: show);
      final live = note('rfq2', t0.add(const Duration(minutes: 1)));
      await NotificationAlerts.showLive(live, show: show);
      await NotificationAlerts.showLive(live, show: show);
      expect(shown, ['rfq2']);

      api.items = [live, note('a', t0)];
      await NotificationAlerts.check(repo, 'me', show: show);
      expect(shown, ['rfq2']);
    });
  });
}
