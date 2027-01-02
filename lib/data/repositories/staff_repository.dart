import '../../core/network/api_client.dart';
import '../../core/utils/json.dart';
import '../models/order.dart';
import '../models/staff_models.dart';

/// Panel (staff) endpoints. Every call is authorised server-side with the same
/// `requirePermission(module, action, submodule)` checks the web panel uses.
class StaffRepository {
  StaffRepository(this._api);
  final ApiClient _api;

  // ─── Dashboard ──────────────────────────────────────────────────────────────

  /// GET /dashboard/overview → KPI sections for the dashboard. [startDate] and
  /// [endDate] (ISO-8601) narrow the figures to the web's date filter; without
  /// them the server answers with all-time figures.
  Future<Json> dashboardOverview({String? startDate, String? endDate}) async {
    final res = asJson(
      await _api.get('/dashboard/overview', query: {'startDate': ?startDate, 'endDate': ?endDate}),
    );
    final data = res['data'];
    return data is Map ? asJson(data) : res;
  }

  // ─── Leads ──────────────────────────────────────────────────────────────────

  Future<LeadPage> leads({String? search, String? stage, int page = 1, int limit = 20}) async {
    final res = asJson(await _api.get('/leads', query: {
      'search': search,
      'stage': stage,
      'page': page,
      'limit': limit,
    }));
    final leads = listFrom(res, const ['leads', 'data']).map(Lead.new).toList();
    final pg = asJson(res['pagination']);
    final total = numOr(pg, const ['total'], numOr(res, const ['count'], leads.length)).toInt();
    final totalPages = numOr(pg, const ['totalPages'], 1).toInt();
    return LeadPage(leads, total, numOr(pg, const ['page'], page).toInt(), totalPages < 1 ? 1 : totalPages);
  }

  Future<Lead> lead(String id) async => Lead(objectFrom(await _api.get('/leads/$id'), const ['lead', 'data']));

  Future<Lead> createLead(Json body) async =>
      Lead(objectFrom(await _api.post('/leads', body: body), const ['lead', 'data']));

  Future<void> updateLeadStage(String id, String stage) =>
      _api.patch('/leads/$id/stage', body: {'stage': stage});

  Future<void> addLeadNote(String id, String content) =>
      _api.post('/leads/$id/notes', body: {'content': content});

  Future<void> addLeadFollowup(String id, {required String note, required String date, required String type, String? by}) =>
      _api.post('/leads/$id/followups', body: {'note': note, 'date': date, 'type': type, 'by': ?by});

  // ─── Customers ──────────────────────────────────────────────────────────────

  Future<List<CrmCustomer>> customers() async =>
      listFrom(await _api.get('/customers'), const ['customers', 'data']).map(CrmCustomer.new).toList();

  Future<CrmCustomer> customer(String id) async =>
      CrmCustomer(objectFrom(await _api.get('/customers/$id'), const ['customer', 'data']));

  // ─── RFQs ───────────────────────────────────────────────────────────────────

  Future<List<Rfq>> rfqs() async {
    final list = listFrom(await _api.get('/rfqs'), const ['rfqs', 'data']).map(Rfq.new).toList();
    list.sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
    return list;
  }

  Future<Rfq> rfq(String id) async => Rfq(objectFrom(await _api.get('/rfqs/$id'), const ['rfq', 'data']));

  // ─── Orders ─────────────────────────────────────────────────────────────────

  Future<List<Order>> orders() async {
    final list = listFrom(await _api.get('/orders'), const ['orders', 'data']).map(Order.new).toList();
    list.sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
    return list;
  }

  Future<Order> order(String id) async => Order(objectFrom(await _api.get('/orders/$id'), const ['order', 'data']));

  /// Forward-only progression; the backend rejects skipped or backward steps.
  Future<void> updateOrderStatusWith(String id, String status, Map<String, dynamic> extra) =>
      _api.patch('/orders/$id/status', body: {...extra, 'status': status});

  // ─── Vendors / inventory / attendance ───────────────────────────────────────

  Future<List<Vendor>> vendors() async =>
      listFrom(await _api.get('/vendors'), const ['vendors', 'data']).map(Vendor.new).toList();

  Future<List<InventoryItem>> inventory() async =>
      listFrom(await _api.get('/inventory'), const ['items', 'inventory', 'data']).map(InventoryItem.new).toList();

  Future<List<AttendanceRecord>> attendance(String date) async =>
      listFrom(await _api.get('/hr/attendance', query: {'date': date}), const ['data', 'attendance', 'records'])
          .map(AttendanceRecord.new)
          .toList();

  Future<Json> attendanceSummaryToday() async =>
      objectFrom(await _api.get('/hr/attendance/summary-today'), const ['data', 'summary']);

  // ─── Notifications ──────────────────────────────────────────────────────────

  /// GET /notifications → `{notifications, total, page, totalPages}`.
  /// [search] / [category] / [read] are the web page's filters.
  Future<NotificationPage> notifications({
    int page = 1,
    int limit = 20,
    bool? read,
    String? search,
    String? category,
  }) async {
    final res = asJson(await _api.get('/notifications', query: {
      'page': page,
      'limit': limit,
      if (search != null && search.isNotEmpty) 'search': search,
      if (category != null && category.isNotEmpty) 'category': category,
      if (read != null) 'read': read.toString(),
    }));
    final items = listFrom(res, const ['notifications', 'data']).map(AppNotification.new).toList();
    return NotificationPage(
      items,
      numOr(res, const ['total'], items.length).toInt(),
      numOr(res, const ['page'], page).toInt(),
      numOr(res, const ['totalPages'], 1).toInt(),
    );
  }

  Future<int> unreadCount() async =>
      numOr(asJson(await _api.get('/notifications/unread-count')), const ['unreadCount', 'count', 'data.unreadCount']).toInt();

  Future<void> markNotificationRead(String id) => _api.patch('/notifications/$id/read');

  /// PATCH /notifications/mark-all-read for the panel rooms; returns how many
  /// were marked.
  Future<int> markAllNotificationsRead() async => numOr(
        asJson(await _api.patch('/notifications/mark-all-read', body: {
          'rooms': ['role:superadmin', 'role:admin', 'role:panel'],
        })),
        const ['modifiedCount', 'data.modifiedCount'],
      ).toInt();

  Future<void> deleteNotification(String id) => _api.delete('/notifications/$id');

  /// DELETE /notifications/clear-all for the admin rooms; returns how many
  /// were cleared.
  Future<int> clearAllNotifications() async => numOr(
        asJson(await _api.delete('/notifications/clear-all', body: {
          'rooms': ['role:superadmin', 'role:admin'],
        })),
        const ['deletedCount', 'data.deletedCount'],
      ).toInt();

  /// PATCH /notifications/:id/customer-credit — admins accept or decline a
  /// credit change request ([decision] 'accept' | 'decline').
  Future<String> resolveNotificationCredit(String id, String decision) async => str(
        asJson(await _api.patch('/notifications/$id/customer-credit', body: {'decision': decision})),
        const ['message'],
      );

  /// POST /auth/panel/idle-otp/resolve — SuperAdmin accepts or declines an
  /// employee's idle-lock unlock OTP request ([decision] 'accept' | 'decline').
  Future<String> resolveIdleLockOtp({
    required String userId,
    required String notificationId,
    required String decision,
  }) async {
    final res = asJson(
      await _api.post(
        '/auth/panel/idle-otp/resolve',
        body: {'userId': userId, 'notificationId': notificationId, 'decision': decision},
      ),
    );
    return str(res, const ['message']);
  }

  /// PATCH /notifications/:id/lead-reactivation — SuperAdmin approves or
  /// declines a lead reactivation request ([decision] 'accept' | 'decline').
  Future<String> resolveLeadReactivation(String id, String decision) async => str(
        asJson(await _api.patch('/notifications/$id/lead-reactivation', body: {'decision': decision})),
        const ['message'],
      );

  /// POST /leads/:leadId/conversion-escalation/resolve — Manager / SuperAdmin
  /// accepts lead re-allocation ([decision] = 'accept') or grants extra
  /// conversion time ([decision] = 'make_more_time').
  Future<String> resolveLeadConversionEscalation({
    required String leadId,
    required String decision,
    int? extraDays,
    String? extraTime,
    String? notificationId,
  }) async {
    final res = asJson(
      await _api.post(
        '/leads/$leadId/conversion-escalation/resolve',
        body: {
          'decision': decision,
          'extraDays': ?extraDays,
          if (extraTime != null && extraTime.isNotEmpty) 'extraTime': extraTime,
          if (notificationId != null && notificationId.isNotEmpty) 'notificationId': notificationId,
        },
      ),
    );
    return str(res, const ['message']);
  }
}
